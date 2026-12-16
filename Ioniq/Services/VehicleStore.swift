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
    /// The last time anything asked the car itself for a status. Saved, so the
    /// 15-minute limit survives closing the app.
    private(set) var lastLiveRefresh: Date? = LiveReads.last {
        didSet { if let lastLiveRefresh { LiveReads.record(at: lastLiveRefresh) } }
    }

    // UI state
    private(set) var isLoading = false
    /// The command Hyundai is passing to the car right now, for "Locking…" states.
    private(set) var pending: PendingCommand?
    /// The latest command and how far it got, for the banner above the tab bar.
    private(set) var command: CommandProgress?
    /// Which kind of climate start is being sent, so only that button spins.
    private(set) var startingClimate: ClimateMode?
    /// The last climate run started from this phone (see `ClimateSession`).
    private(set) var climateSession: ClimateSession? = ClimateSession.last {
        didSet { ClimateSession.last = climateSession }
    }
    var errorMessage: String?
    /// Hyundai rejected the saved PIN; ask for it again instead of showing an error.
    var showPinSheet = false

    let settings = AppSettings()

    private static let demoKey = "demoMode"

    typealias PendingCommand = CarCommand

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
            let fresh = try await service.status(cached: true)
            status = fresh
            settleCommand(with: fresh)
        } catch {
            errorMessage = error.localizedDescription
        }
        if trips.isEmpty { await loadTrips() }
    }

    var canRefreshFromCar: Bool { nextLiveRefreshAllowed <= .now }

    var nextLiveRefreshAllowed: Date {
        // The background left-open check also counts, so read the saved time too.
        max(lastLiveRefresh ?? .distantPast, LiveReads.last ?? .distantPast).addingTimeInterval(LiveReads.cooldown)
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
        // Counted before asking: even an attempt that times out may have woken the car.
        lastLiveRefresh = .now
        isLoading = true
        defer { isLoading = false; awaitingCarReport = false }
        do {
            let live = try await service.status(cached: false)
            status = live
            settleCommand(with: live)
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
                settleCommand(with: fresh)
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

    /// - Parameter mode: Warm up / Cool down pass theirs; a custom start is judged
    ///   by its temperature (see `ClimateMode`).
    func startClimate(_ preset: ClimatePreset, mode: ClimateMode? = nil) async {
        let options = Self.climateOptions(for: preset)
        let session = ClimateSession(preset: preset, mode: mode)
        guard pending == nil else { return }
        startingClimate = session.mode
        defer { startingClimate = nil }
        await run(.startClimate(options), .climateStart, onSent: {
            self.startingClimate = nil
            self.climateSession = session
        }) {
            $0.climateStatus.airControlOn = true
            $0.climateStatus.temperature = options.temperature
            $0.climateStatus.defrostOn = options.defrost
        }
    }

    /// What the climate is doing right now, for the orange/blue look.
    func climate(at now: Date = .now) -> ClimateState? {
        ClimateState.current(status, session: climateSession, reportedAt: statusDate, now: now)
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

    func stopClimate() async {
        await run(.stopClimate, .climateStop, onSent: { self.climateSession = nil }) {
            $0.climateStatus.airControlOn = false
        }
    }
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

    /// Sends a command and follows it until the car reports back (see `CommandRunner`).
    /// Once Hyundai accepts it, the screen shows the expected result while the
    /// banner says "Waiting for car…"; the car's own report then confirms it.
    private func run(_ command: VehicleCommand, _ kind: PendingCommand,
                     onSent: () -> Void = {},
                     optimistic: (inout VehicleStatus) -> Void) async {
        guard let service, pending == nil else { return }
        pending = kind
        defer { if pending == kind { pending = nil } }
        do {
            try await CommandRunner.run(command, as: kind, service: service, isDemo: isDemo,
                onProgress: { progress in
                    show(progress)
                    if progress.phase == .waiting || progress.phase == .accepted {
                        pending = nil
                        onSent()
                        if var updated = status { optimistic(&updated); status = updated }
                    }
                },
                onStatus: { fresh in status = fresh })
        } catch is PinError {
            showPinSheet = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Command banner

    private func show(_ progress: CommandProgress) {
        command = progress
        guard !progress.inFlight else { return }
        Task {
            try? await Task.sleep(for: .seconds(5))
            if command?.id == progress.id && command?.inFlight == false { command = nil }
        }
    }

    /// A widget, Siri or a closed app may have left a command waiting; a fresh
    /// status from Hyundai can settle it.
    private func settleCommand(with fresh: VehicleStatus) {
        guard let settled = CommandRunner.resolve(with: fresh, isDemo: isDemo) else { return }
        // Only surface it here if it's ours or still news.
        if settled.inFlight || settled.id == command?.id || settled.updatedAt > .now.addingTimeInterval(-10) {
            show(settled)
        }
    }

    /// Coming back to the app: pick up a command sent from a widget or Siri.
    func syncCommandFromWidgets() {
        climateSession = ClimateSession.last   // a widget or Siri may have started or stopped it
        guard let shared = CommandLog.load(), shared.id != command?.id,
              shared.isVisible(at: .now), shared.updatedAt > .now.addingTimeInterval(-60) || shared.inFlight
        else { return }
        show(shared)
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
