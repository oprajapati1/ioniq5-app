import Foundation
import Observation
import BetterBlueKit

/// Everything the screens read and every action they take.
///
/// 12V rule: the app only ever reads Hyundai's server-cached status.
/// Exceptions: `refreshFromCar()`, which the user has to ask for and which is
/// limited to once every 15 minutes (pull-to-refresh skips it when the 12V is
/// low), and the left-open reminder's single confirming read per parking stop
/// (see `UnlockReminder`), also skipped when the 12V is low.
@MainActor
@Observable
final class VehicleStore {
    // Session
    private(set) var isSignedIn = false
    /// True while a saved login is being restored at launch, so the app shows a splash, not the login form.
    private(set) var isRestoring = Keychain.load() != nil || UserDefaults.standard.bool(forKey: "demoMode")
    /// Set while waiting for the car's fresh reading to reach Hyundai after "Refresh from car".
    private(set) var awaitingCarReport = false
    /// A short, quiet note for the status line (e.g. the car didn't answer). Clears itself.
    private(set) var statusNote: String?
    private(set) var isDemo = false
    private(set) var vehicle: Vehicle?
    private var service: VehicleService?

    // Data
    private(set) var status: VehicleStatus? {
        didSet {
            CarSync.publish(status, model: vehicle?.model, isDemo: isDemo,
                            reminderMinutes: settings.unlockReminderMinutes)
        }
    }
    private(set) var trips: [EVTripSummary] = []
    private(set) var lastLiveRefresh: Date?

    // UI state
    private(set) var isLoading = false
    /// The command currently on its way to the car, for "Sending…" states.
    private(set) var pending: PendingCommand?
    var errorMessage: String?
    /// Hyundai rejected the saved PIN; ask for it again instead of showing an error.
    var showPinSheet = false

    let settings = AppSettings()

    static let liveRefreshCooldown: TimeInterval = 15 * 60
    private static let demoKey = "demoMode"

    enum PendingCommand: Equatable {
        case lock, unlock, climateStart, climateStop, chargeStart, chargeStop, limits, schedule
    }

    // MARK: Session

    func restoreSession() async {
        defer { isRestoring = false }
        guard !isSignedIn else { return }
        if UserDefaults.standard.bool(forKey: Self.demoKey) {
            await startDemo()
        } else if let creds = Keychain.load() {
            await connect(with: creds, saveOnSuccess: false)
        }
    }

    func signIn(email: String, password: String, pin: String) async {
        await connect(with: Credentials(email: email, password: password, pin: pin), saveOnSuccess: true)
    }

    func startDemo() async {
        UserDefaults.standard.set(true, forKey: Self.demoKey)
        isDemo = true
        service = DemoVehicleService()
        vehicle = try? await service?.signIn()
        isSignedIn = true
        await refreshCached()
    }

    func signOut() {
        CarSync.signedOut()
        Keychain.delete()
        UserDefaults.standard.set(false, forKey: Self.demoKey)
        (isSignedIn, isDemo, vehicle, service, status, trips) = (false, false, nil, nil, nil, [])
    }

    private func connect(with creds: Credentials, saveOnSuccess: Bool) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let live = try LiveVehicleService(credentials: creds) { token in
                // Keep the rotated token next to the saved login so we don't re-enter the password.
                guard var saved = Keychain.load() else { return }
                saved.refreshToken = token
                Keychain.save(saved)
            }
            vehicle = try await live.signIn()
            service = live
            if saveOnSuccess { Keychain.save(creds) }
            isSignedIn = true
            await refreshCached()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Reading status

    /// Reads Hyundai's cached snapshot. Safe to call any time: never wakes the car.
    func refreshCached() async {
        guard let service else { return }
        do {
            status = try await service.status(cached: true)
        } catch {
            errorMessage = error.localizedDescription
        }
        if trips.isEmpty { await loadTrips() }
    }

    var canRefreshFromCar: Bool { nextLiveRefreshAllowed <= .now }

    var nextLiveRefreshAllowed: Date {
        (lastLiveRefresh ?? .distantPast).addingTimeInterval(Self.liveRefreshCooldown)
    }

    /// When the status shown was last reported by the car.
    var statusDate: Date? { status.map { $0.syncDate ?? $0.lastUpdated } }

    /// Wakes the car for a fresh reading. Only from an explicit tap, and rate-limited.
    ///
    /// Hyundai USA often answers the wake-up request with its *old* snapshot while
    /// the car reports in a few seconds later. So if the answer isn't newer, keep
    /// re-reading the cached snapshot (which doesn't touch the car) for up to ~90 s.
    func refreshFromCar() async {
        guard let service, canRefreshFromCar else { return }
        let before = statusDate ?? .distantPast
        lastLiveRefresh = .now
        isLoading = true
        defer { isLoading = false; awaitingCarReport = false }
        do {
            let live = try await service.status(cached: false)
            status = live
            if (live.syncDate ?? live.lastUpdated) > before { return }
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        awaitingCarReport = true
        for delay in [8, 12, 15, 20, 35] {
            try? await Task.sleep(for: .seconds(isDemo ? 1 : delay))
            if let fresh = try? await service.status(cached: true),
               (fresh.syncDate ?? fresh.lastUpdated) > before {
                status = fresh
                return
            }
        }
        // Not an error worth an alert: a parked car that's been off for hours often
        // ignores remote wake-ups to protect its 12V battery.
        showNote("No reply from car")
    }

    private func showNote(_ text: String) {
        statusNote = text
        Task {
            try? await Task.sleep(for: .seconds(10))
            if statusNote == text { statusNote = nil }
        }
    }

    /// Pull-to-refresh: a live reading if the 15-minute limit allows, else the saved snapshot.
    func pullToRefresh() async {
        if TwelveVolt.isLow(status) && !isDemo {
            // Low 12V: never wake the car from a casual pull. The info sheet still can, on purpose.
            await refreshCached()
            showNote("12V low · saved status")
        } else if canRefreshFromCar && !isDemo {
            Task { await refreshFromCar() }   // keeps polling in the background after the spinner ends
            try? await Task.sleep(for: .seconds(1))
        } else {
            await refreshCached()
        }
    }

    func loadTrips() async {
        guard let service else { return }
        trips = ((try? await service.trips()) ?? []).sorted { $0.startDate > $1.startDate }
    }

    // MARK: Commands

    func lock() async { await run(.lock, .lock) { $0.lockStatus = .locked } }
    func unlock() async { await run(.unlock, .unlock) { $0.lockStatus = .unlocked } }

    func startClimate(_ preset: ClimatePreset) async {
        let options = Self.climateOptions(for: preset)
        await run(.startClimate(options), .climateStart) {
            $0.climateStatus.airControlOn = true
            $0.climateStatus.temperature = options.temperature
        }
    }

    nonisolated static func climateOptions(for preset: ClimatePreset) -> ClimateOptions {
        var options = ClimateOptions(preferredUnits: .fahrenheit)
        options.temperature = Temperature(value: preset.temperatureF, units: .fahrenheit)
        options.duration = preset.minutes
        options.defrost = preset.frontDefrost
        options.rearDefrost = preset.rearDefrost
        options.frontLeftSeat = preset.driverSeatHeat
        options.frontRightSeat = preset.passengerSeatHeat
        options.steeringWheel = 0   // this car has no heated wheel
        return options
    }

    func stopClimate() async { await run(.stopClimate, .climateStop) { $0.climateStatus.airControlOn = false } }
    func startCharge() async { await run(.startCharge, .chargeStart) { $0.evStatus?.charging = true } }
    func stopCharge() async { await run(.stopCharge, .chargeStop) { $0.evStatus?.charging = false } }

    func setLimits(ac: Int, dc: Int) async {
        await run(.setTargetSOC(acLevel: ac, dcLevel: dc), .limits) {
            $0.evStatus?.targetSocAC = Double(ac)
            $0.evStatus?.targetSocDC = Double(dc)
        }
    }

    func setOffPeak(start: TimeOfDay, end: TimeOfDay) async {
        let window = ChargingSchedule.OffPeakWindow(start: start, end: end)
        await run(.setChargingSchedule(window), .schedule) {
            $0.evStatus?.chargingSchedule = ChargingSchedule(offPeakWindow: window, offPeakPreference: .only)
        }
    }

    /// Sends a command, shows it optimistically, then re-reads the *cached*
    /// status a little later instead of waking the car to double-check.
    private func run(_ command: VehicleCommand, _ kind: PendingCommand,
                     optimistic: (inout VehicleStatus) -> Void) async {
        guard let service, pending == nil else { return }
        pending = kind
        defer { pending = nil }
        do {
            try await service.send(command)
            if var updated = status {
                optimistic(&updated)
                updated.lastUpdated = .now
                status = updated
            }
            Task {
                try? await Task.sleep(for: .seconds(isDemo ? 1 : 20))
                // Only replace our optimistic state if Hyundai's snapshot is actually newer.
                if let fresh = try? await service.status(cached: true),
                   (fresh.syncDate ?? fresh.lastUpdated) >= (status?.lastUpdated ?? .distantPast) {
                    status = fresh
                }
            }
        } catch is PinError {
            showPinSheet = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: PIN

    /// Saves a re-entered Bluelink PIN and lets commands through again. Sends nothing.
    func updatePin(_ pin: String) async {
        guard var creds = Keychain.load() else { return }
        creds.pin = pin
        Keychain.save(creds)
        PinGuard.clear()
        showPinSheet = false
        await connect(with: creds, saveOnSuccess: false)
    }
}
