import Foundation
import BetterBlueKit

/// The thin seam between the UI and Hyundai. Live talks to Bluelink through
/// BetterBlueKit; Demo returns sample data so the UI can run without the car.
@MainActor
protocol VehicleService {
    func signIn() async throws -> Vehicle
    /// cached = true reads Hyundai's server snapshot and never wakes the car.
    func status(cached: Bool) async throws -> VehicleStatus
    func send(_ command: VehicleCommand) async throws
    func trips() async throws -> [EVTripSummary]
}

// MARK: - Live

@MainActor
final class LiveVehicleService: VehicleService {
    private let client: any APIClientProtocol
    private var token: AuthToken?
    private var vehicle: Vehicle?

    init(credentials: Credentials, onRefreshToken: @escaping @MainActor @Sendable (String) -> Void) throws {
        let config = APIClientConfiguration(
            region: .usa,
            brand: .hyundai,
            username: credentials.email,
            password: credentials.password,
            refreshToken: credentials.refreshToken,
            pin: credentials.pin,
            accountId: credentials.accountId,
            onRefreshTokenRotated: onRefreshToken
        )
        client = try createBetterBlueKitAPIClient(configuration: config)
    }

    private func validToken() async throws -> AuthToken {
        if let token, token.isValid { return token }
        let fresh = try await client.login()
        token = fresh
        return fresh
    }

    func signIn() async throws -> Vehicle {
        let token = try await validToken()
        let vehicles = try await client.fetchVehicles(authToken: token)
        guard let car = vehicles.first(where: { $0.fuelType == .electric }) ?? vehicles.first else {
            throw APIError(message: "No vehicles found on this Bluelink account.", apiName: "Ioniq")
        }
        vehicle = car
        return car
    }

    private func currentVehicle() async throws -> Vehicle {
        if let vehicle { return vehicle }
        return try await signIn()
    }

    func status(cached: Bool) async throws -> VehicleStatus {
        let car = try await currentVehicle()
        return try await client.fetchVehicleStatus(for: car, authToken: try await validToken(), cached: cached)
    }

    func send(_ command: VehicleCommand) async throws {
        // Never spend another PIN attempt on a PIN Hyundai already rejected.
        try PinGuard.check()
        let car = try await currentVehicle()
        do {
            try await client.sendCommand(for: car, command: command, authToken: try await validToken())
        } catch {
            throw PinGuard.record(error)
        }
    }

    func trips() async throws -> [EVTripSummary] {
        let car = try await currentVehicle()
        return try await client.fetchEVTripSummary(for: car, authToken: try await validToken()) ?? []
    }
}

// MARK: - PIN guard

/// Hyundai only checks the PIN when a command is sent, and locks it after a few
/// wrong tries. Once it says the PIN is wrong, block every command (app, Siri,
/// notifications) until the user enters it again, so nothing burns more attempts.
enum PinGuard {
    private static let rejectedKey = "pin.rejected"
    private static let lockedUntilKey = "pin.lockedUntil"

    static var isRejected: Bool { UserDefaults.standard.bool(forKey: rejectedKey) }
    static var lockedUntil: Date? {
        (UserDefaults.standard.object(forKey: lockedUntilKey) as? Date).flatMap { $0 > .now ? $0 : nil }
    }

    static func check() throws {
        if isRejected { throw PinError.needsNewPin(lockedUntil: lockedUntil) }
    }

    /// Turns Hyundai's PIN errors into a PinError and remembers them; passes others through.
    static func record(_ error: Error) -> Error {
        let message = (error as? APIError)?.message ?? error.localizedDescription
        let locked = message.contains("PIN_603") || message.localizedCaseInsensitiveContains("PIN has been locked")
        let invalid = (error as? APIError)?.errorType == .invalidPin
        guard locked || invalid else { return error }
        UserDefaults.standard.set(true, forKey: rejectedKey)
        if locked { UserDefaults.standard.set(Date.now.addingTimeInterval(5 * 60), forKey: lockedUntilKey) }
        return PinError.needsNewPin(lockedUntil: lockedUntil)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: rejectedKey)
    }
}

enum PinError: LocalizedError {
    case needsNewPin(lockedUntil: Date?)
    var errorDescription: String? {
        switch self {
        case .needsNewPin(let until?):
            "Hyundai locked your PIN after wrong tries. Re-enter it in the IONIQ 5 app; it unlocks at \(until.formatted(date: .omitted, time: .shortened))."
        case .needsNewPin:
            "Hyundai says the saved PIN is wrong. Re-enter it in the IONIQ 5 app."
        }
    }
}

// MARK: - Demo

@MainActor
final class DemoVehicleService: VehicleService {
    private var current = DemoData.status

    func signIn() async throws -> Vehicle { DemoData.vehicle }

    func status(cached: Bool) async throws -> VehicleStatus {
        try await Task.sleep(for: .milliseconds(cached ? 300 : 1500))
        return current
    }

    func send(_ command: VehicleCommand) async throws {
        try await Task.sleep(for: .seconds(1.5))
        switch command {
        case .lock: current.lockStatus = .locked
        case .unlock: current.lockStatus = .unlocked
        case .startClimate(let options):
            current.climateStatus.airControlOn = true
            current.climateStatus.temperature = options.temperature
            current.climateStatus.defrostOn = options.defrost
        case .stopClimate: current.climateStatus.airControlOn = false
        case .startCharge: current.evStatus?.charging = true
        case .stopCharge: current.evStatus?.charging = false
        case .setTargetSOC(let ac, let dc):
            current.evStatus?.targetSocAC = Double(ac)
            current.evStatus?.targetSocDC = Double(dc)
        case .setChargingSchedule(let window):
            current.evStatus?.chargingSchedule = ChargingSchedule(offPeakWindow: window, offPeakPreference: .only)
        }
        current.lastUpdated = .now
    }

    func trips() async throws -> [EVTripSummary] { DemoData.trips }
}

enum DemoData {
    static let vehicle = Vehicle(
        vin: "KM8KRDAF0NU000000", regId: "demo", model: "IONIQ 5", accountId: UUID(),
        fuelType: .electric, generation: 3, odometer: Distance(length: 73_925, units: .miles)
    )

    static let status: VehicleStatus = {
        var status = VehicleStatus(
            vin: vehicle.vin,
            evStatus: .init(
                charging: true, chargeSpeed: 10.9,
                evRange: .init(range: Distance(length: 169, units: .miles), percentage: 84),
                plugType: .acCharger, chargeTime: .seconds(48 * 60),
                targetSocAC: 90, targetSocDC: 80,
                chargingSchedule: ChargingSchedule(
                    offPeakWindow: .init(start: TimeOfDay(hour: 23, minute: 0), end: TimeOfDay(hour: 6, minute: 0)),
                    offPeakPreference: .only
                )
            ),
            location: .init(latitude: 37.7793, longitude: -122.4193),
            lockStatus: .locked,
            climateStatus: .init(defrostOn: false, airControlOn: false, steeringWheelHeatingOn: false,
                                 temperature: Temperature(value: 72, units: .fahrenheit)),
            odometer: Distance(length: 73_925, units: .miles)
        )
        status.lastUpdated = .now.addingTimeInterval(-12 * 60)
        status.battery12V = 82
        status.doorOpen = .init(frontLeft: false, frontRight: false, backLeft: false, backRight: false)
        status.trunkOpen = false
        status.hoodOpen = false
        status.tirePressureWarning = .init(frontLeft: false, frontRight: false, rearLeft: false, rearRight: false, all: false)
        return status
    }()

    static let trips: [EVTripSummary] = {
        func trip(_ hoursAgo: Double, miles: Double, wh: Int, minutes: Int, avg: Double) -> EVTripSummary {
            EVTripSummary(
                distance: Distance(length: miles, units: .miles),
                odometer: Distance(length: 73_925, units: .miles),
                accessoriesEnergy: wh * 9 / 100, totalEnergyUsed: wh,
                regenEnergy: wh / 5, climateEnergy: wh * 17 / 100,
                drivetrainEnergy: wh * 68 / 100, batteryCareEnergy: wh * 6 / 100,
                startDate: .now.addingTimeInterval(-hoursAgo * 3600),
                duration: .seconds(minutes * 60), avgSpeed: avg, maxSpeed: avg * 1.9
            )
        }
        // 8 weeks of plausible history so the trend charts have something to show.
        let history: [EVTripSummary] = (4..<56).map { i in
            let miles = [6.2, 11.8, 14.5, 23.0, 8.9, 31.4, 4.1][i % 7]
            let eff = 3.0 + Double((i * 37) % 11) / 10      // 3.0–4.0 mi/kWh
            return trip(Double(i) * 26, miles: miles, wh: Int(miles / eff * 1000),
                        minutes: Int(miles * 2.2), avg: 24 + Double(i % 5) * 4)
        }
        return [
            trip(2, miles: 12.4, wh: 3_440, minutes: 24, avg: 31),
            trip(11, miles: 12.6, wh: 4_060, minutes: 27, avg: 28),
            trip(25, miles: 3.3, wh: 1_180, minutes: 9, avg: 22),
            trip(50, miles: 41.0, wh: 12_300, minutes: 52, avg: 47),
            trip(75, miles: 8.2, wh: 2_400, minutes: 18, avg: 27),
        ] + history
    }()
}
