import Foundation
import UserNotifications
import BetterBlueKit

// MARK: - 12V battery

struct TwelveVoltReading: Codable, Hashable, Identifiable {
    let date: Date
    let percent: Int
    var id: Date { date }
}

/// Logs the 12V level from every status the app reads (Hyundai reports it with
/// each one), warns once when it gets low, and tells the rest of the app to stop
/// waking the car while it is.
@MainActor
enum TwelveVolt {
    /// Below this the app never wakes the car on its own.
    static let low = 60
    static let good = 75

    private static let historyKey = "twelveVolt.history"
    private static let warnedKey = "twelveVolt.warned"

    static var history: [TwelveVoltReading] {
        guard let data = UserDefaults.standard.data(forKey: historyKey) else { return [] }
        return (try? JSONDecoder().decode([TwelveVoltReading].self, from: data)) ?? []
    }

    static func isLow(_ status: VehicleStatus?) -> Bool {
        guard let percent = status?.battery12V, percent > 0 else { return false }
        return percent < low
    }

    static func record(_ status: VehicleStatus, model: String) {
        guard let percent = status.battery12V, percent > 0 else { return }
        let date = status.syncDate ?? status.lastUpdated
        var list = history
        guard list.last?.date != date else { return }
        list.append(TwelveVoltReading(date: date, percent: percent))
        list = Array(list.suffix(400))
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: historyKey) }
        warnIfLow(percent, model: model)
    }

    private static func warnIfLow(_ percent: Int, model: String) {
        let warned = UserDefaults.standard.bool(forKey: warnedKey)
        if percent >= low + 10 { UserDefaults.standard.set(false, forKey: warnedKey); return }
        guard percent < low, !warned else { return }
        UserDefaults.standard.set(true, forKey: warnedKey)
        let content = UNMutableNotificationContent()
        content.title = "\(model) 12V battery is low"
        content.body = "It reads \(percent)%. A drive, or leaving the car on a charger, tops it up. The app won't wake the car until it recovers."
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "twelve-volt-low", content: content, trigger: nil))
    }
}

// MARK: - Waking the car

/// Every request that wakes the car (Refresh from car, the left-open check) is
/// logged here, attempts included: one that times out may still have woken it.
/// Nothing wakes the car again within 15 minutes, even across app launches.
enum LiveReads {
    static let cooldown: TimeInterval = 15 * 60
    private static let key = "liveRead.last"

    static var last: Date? { UserDefaults.standard.object(forKey: key) as? Date }

    static func record(at date: Date) { UserDefaults.standard.set(date, forKey: key) }

    static func allowed(at now: Date = .now) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= cooldown
    }
}

// MARK: - Left-open reminder

/// "IONIQ 5 is unlocked." / "…has the trunk open."
///
/// Hyundai's saved status is taken when the car switches off, usually *before*
/// you lock it, so it can't be trusted on its own. When it still says unlocked
/// (or a door, the trunk or the hood is open) after the chosen minutes, a
/// background run asks the car once to confirm, and only alerts if the car
/// says so too. At most one wake per parking stop, never when the 12V is low.
@MainActor
enum UnlockReminder {
    static let id = "unlocked-reminder"
    static let category = "UNLOCKED"
    static let lockAction = "LOCK"
    private static let dueKey = "leftOpen.due"
    private static let checkedKey = "leftOpen.checkedFor"
    private static let alertedKey = "leftOpen.alerted"

    static var due: Date? { UserDefaults.standard.object(forKey: dueKey) as? Date }
    private static var alerted: Bool { UserDefaults.standard.bool(forKey: alertedKey) }

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let lock = UNNotificationAction(identifier: lockAction, title: "Lock",
                                        options: [.authenticationRequired])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: category, actions: [lock], intentIdentifiers: [])
        ])
    }

    /// What's wrong, phrased to follow the car's name.
    static func problems(_ s: VehicleStatus) -> [String] {
        var out: [String] = []
        if s.lockStatus == .unlocked { out.append("is unlocked") }
        if s.doorOpen?.anyOpen == true { out.append("has a door open") }
        if s.trunkOpen == true { out.append("has the trunk open") }
        if s.hoodOpen == true { out.append("has the hood open") }
        return out
    }

    /// Called with every status: arms the check, or clears it once all is shut and locked.
    static func sync(_ status: VehicleStatus, minutes: Int) {
        guard minutes > 0, !problems(status).isEmpty else { cancel(); return }
        guard !alerted else { return }
        let date = status.syncDate ?? status.lastUpdated
        UserDefaults.standard.set(date.addingTimeInterval(Double(minutes) * 60), forKey: dueKey)
        BackgroundRefresh.schedule()
    }

    /// Background only. Returns the car's fresh status when it answered.
    static func verifyIfDue(service: VehicleService, status: VehicleStatus, minutes: Int) async -> VehicleStatus? {
        let date = status.syncDate ?? status.lastUpdated
        guard minutes > 0, !alerted, !problems(status).isEmpty,
              let due, due <= .now,
              UserDefaults.standard.double(forKey: checkedKey) != date.timeIntervalSince1970,
              !TwelveVolt.isLow(status), LiveReads.allowed() else { return nil }
        // Mark first, so a failed or ignored wake is never repeated for this stop.
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: checkedKey)

        func newer(_ s: VehicleStatus) -> Bool { (s.syncDate ?? s.lastUpdated) > date }
        var fresh: VehicleStatus?
        // The car may have reported since (you drove, or locked it from the app): no wake needed.
        if let saved = try? await service.status(cached: true), newer(saved) {
            fresh = saved
        } else {
            LiveReads.record(at: .now)
            if let live = try? await service.status(cached: false), newer(live) { fresh = live }
        }
        if fresh == nil {
            for delay in [6, 10] {
                try? await Task.sleep(for: .seconds(delay))
                if let c = try? await service.status(cached: true), newer(c) { fresh = c; break }
            }
        }
        // No answer: the car is asleep. Don't guess, and don't alert.
        guard let fresh else { return nil }
        let issues = problems(fresh)
        if !issues.isEmpty { notify(issues, at: fresh.syncDate ?? fresh.lastUpdated) }
        return fresh
    }

    private static func notify(_ issues: [String], at date: Date) {
        UserDefaults.standard.set(true, forKey: alertedKey)
        let model = SharedStore.load()?.model ?? "IONIQ 5"
        let content = UNMutableNotificationContent()
        content.title = "\(model) \(issues[0])"
        let all = ListFormatter.localizedString(byJoining: issues)
        content.body = "The car confirmed it \(all) as of \(date.formatted(date: .omitted, time: .shortened))."
            + (issues.contains("is unlocked") ? " Press and hold to lock." : "")
        content.sound = .default
        content.categoryIdentifier = category
        content.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        for key in [dueKey, checkedKey, alertedKey] { UserDefaults.standard.removeObject(forKey: key) }
    }
}
