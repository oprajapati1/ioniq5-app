import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

/// The few numbers the widgets, Live Activity and Siri need, saved by the app
/// into the shared App Group so they never have to talk to Hyundai themselves.
struct CarSnapshot: Codable, Equatable {
    var model: String
    var percent: Int
    var rangeMiles: Int
    var locked: Bool
    var charging: Bool
    var pluggedIn: Bool
    var chargeKW: Double
    var chargeDone: Date?
    var limit: Int?
    var climateOn: Bool
    var statusDate: Date
    var isDemo: Bool
    /// The climate presets' temperatures, for the widget's buttons.
    var warmUpF: Int? = nil
    var coolDownF: Int? = nil

    static let placeholder = CarSnapshot(
        model: "IONIQ 5", percent: 84, rangeMiles: 169, locked: true, charging: false, pluggedIn: false,
        chargeKW: 0, chargeDone: nil, limit: 90, climateOn: false, statusDate: .now, isDemo: true
    )
}

enum SharedStore {
    /// From Info.plist, set by APP_GROUP in Config.xcconfig.
    static let appGroup = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String ?? "group.com.example.ioniq"
    private static let key = "snapshot.v1"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func load() -> CarSnapshot? {
        defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(CarSnapshot.self, from: $0) }
    }

    static func save(_ snapshot: CarSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults?.set(data, forKey: key)
    }

    static func clear() { defaults?.removeObject(forKey: key) }
}

#if canImport(ActivityKit)
/// Live Activity shown while the car charges (Lock Screen + Dynamic Island).
struct ChargingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var percent: Int
        var limit: Int
        var rangeMiles: Int
        var kw: Double
        var doneAt: Date?
        var started: Date
    }
    var model: String
}
#endif
