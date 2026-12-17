import Foundation
import Observation

/// A one-tap climate preset ("Start summer", "Start winter").
struct ClimatePreset: Codable, Equatable {
    var name: String
    var temperatureF: Double
    var minutes: Int
    var frontDefrost: Bool = false
    var rearDefrost: Bool = false
    var driverSeatHeat: Int = 0      // 0 = off, 1...3
    var passengerSeatHeat: Int = 0
}

/// How the lock state sits on the Car tab. Try each in Settings.
enum HomeLayout: String, Codable, CaseIterable, Identifiable {
    case classic, centered, underTitle
    var id: String { rawValue }
    var label: String {
        switch self {
        case .classic: "Left-aligned"
        case .centered: "Centered"
        case .underTitle: "Under title"
        }
    }
}

/// User preferences, persisted in UserDefaults.
@Observable
final class AppSettings {
    var nickname: String { didSet { save() } }
    var summer: ClimatePreset { didSet { save() } }
    var winter: ClimatePreset { didSet { save() } }
    /// Electricity price in dollars per kWh, used for the weekly cost estimate.
    var pricePerKWh: Double { didSet { save() } }
    var homeLayout: HomeLayout { didSet { save() } }
    /// Remind me when the car has been unlocked this long. 0 = off.
    var unlockReminderMinutes: Int { didSet { save() } }
    /// Plugs this car can use at public chargers (with the adapters it carries).
    var chargerPlugs: Set<PlugType> { didSet { save() } }

    private static let key = "settings.v1"

    private struct Stored: Codable {
        var nickname: String
        var summer: ClimatePreset
        var winter: ClimatePreset
        var pricePerKWh: Double
        var homeLayout: HomeLayout?
        var unlockReminderMinutes: Int?
        var chargerPlugs: Set<PlugType>?
    }

    init() {
        let stored = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        nickname = stored?.nickname ?? ""
        summer = stored?.summer ?? ClimatePreset(name: "Summer", temperatureF: 68, minutes: 10)
        winter = stored?.winter ?? ClimatePreset(name: "Winter", temperatureF: 72, minutes: 10,
                                                 frontDefrost: true, driverSeatHeat: 2)
        pricePerKWh = stored?.pricePerKWh ?? 0.17
        homeLayout = stored?.homeLayout ?? .centered
        unlockReminderMinutes = stored?.unlockReminderMinutes ?? 10
        // 2025+ IONIQ 5s have the Tesla plug and come with a CCS adapter; older ones got NACS adapters.
        chargerPlugs = stored?.chargerPlugs ?? [.ccs, .nacs]
    }

    private func save() {
        let stored = Stored(nickname: nickname, summer: summer, winter: winter, pricePerKWh: pricePerKWh,
                            homeLayout: homeLayout, unlockReminderMinutes: unlockReminderMinutes,
                            chargerPlugs: chargerPlugs)
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
