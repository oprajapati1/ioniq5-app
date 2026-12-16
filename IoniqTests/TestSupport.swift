import Foundation
import BetterBlueKit
@testable import Ioniq

/// A pretend car for tests: remembers what it was asked, and can refuse
/// commands or stay silent after one.
@MainActor
final class FakeService: VehicleService {
    var current: VehicleStatus
    var sendError: Error?
    /// When false the car takes the command but never reports back.
    var reportsBack = true
    private(set) var sent = 0
    private(set) var liveReads = 0
    private(set) var cachedReads = 0

    init(_ status: VehicleStatus = DemoData.status) { current = status }

    func signIn() async throws -> Vehicle { DemoData.vehicle }

    func status(cached: Bool) async throws -> VehicleStatus {
        if cached { cachedReads += 1 } else { liveReads += 1 }
        return current
    }

    func send(_ command: VehicleCommand) async throws {
        if let sendError { throw sendError }
        sent += 1
        guard reportsBack else { return }
        switch command {
        case .lock: current.lockStatus = .locked
        case .unlock: current.lockStatus = .unlocked
        case .startClimate: current.climateStatus.airControlOn = true
        case .stopClimate: current.climateStatus.airControlOn = false
        default: break
        }
        current.syncDate = .now
    }

    func trips() async throws -> [EVTripSummary] { [] }
}

enum Fixtures {
    static func car(locked: Bool = true, climateOn: Bool = false, charging: Bool = false,
                    reportedAt: Date = .now) -> CarSnapshot {
        var car = CarSnapshot.placeholder
        car.locked = locked
        car.climateOn = climateOn
        car.charging = charging
        car.statusDate = reportedAt
        car.warmUpF = 72
        car.coolDownF = 68
        return car
    }

    static func trip(milesAgo hoursAgo: Double = 1, miles: Double, kwh: Double, regenShare: Double = 0.2,
                     maxSpeed: Double = 60, start: Date? = nil) -> EVTripSummary {
        let wh = Int(kwh * 1000)
        return EVTripSummary(
            distance: Distance(length: miles, units: .miles),
            odometer: Distance(length: 1000, units: .miles),
            accessoriesEnergy: 0, totalEnergyUsed: wh,
            regenEnergy: Int(Double(wh) * regenShare), climateEnergy: 0,
            drivetrainEnergy: wh, batteryCareEnergy: 0,
            startDate: start ?? .now.addingTimeInterval(-hoursAgo * 3600),
            duration: .seconds(1200), avgSpeed: 30, maxSpeed: maxSpeed
        )
    }

    /// Clears the app's saved state that tests touch.
    static func resetDefaults() {
        for key in ["pin.rejected", "pin.lockedUntil", "liveRead.last",
                    "leftOpen.due", "leftOpen.checkedFor", "leftOpen.alerted", "climate.session.v1"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        CommandLog.clear()
    }
}
