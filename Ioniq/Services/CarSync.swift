import Foundation
import ActivityKit
import WidgetKit
import UserNotifications
import BackgroundTasks
import os
import BetterBlueKit

/// Pushes each new status out to the widgets, the charging Live Activity
/// and the unlocked reminder. Called whenever the app's status changes.
@MainActor
enum CarSync {
    static func publish(_ status: VehicleStatus?, model: String?, isDemo: Bool, reminderMinutes: Int) {
        guard let status, status.evStatus != nil else { return }
        var snapshot = CarSnapshot(status: status, model: model, isDemo: isDemo)
        let settings = AppSettings()
        snapshot.warmUpF = Int(settings.winter.temperatureF)
        snapshot.coolDownF = Int(settings.summer.temperatureF)
        if SharedStore.load() != snapshot {
            SharedStore.save(snapshot)
            WidgetCenter.shared.reloadAllTimelines()
        }
        ChargingActivity.sync(snapshot)
        TwelveVolt.record(status, model: snapshot.model)
        UnlockReminder.sync(status, minutes: reminderMinutes)
    }

    static func signedOut() {
        SharedStore.clear()
        WidgetCenter.shared.reloadAllTimelines()
        ChargingActivity.endAll()
        UnlockReminder.cancel()
    }
}

extension CarSnapshot {
    init(status: VehicleStatus, model: String?, isDemo: Bool) {
        let ev = status.evStatus
        let seconds = Double(ev?.chargeTime.components.seconds ?? 0)
        let date = status.syncDate ?? status.lastUpdated
        let charging = ev?.charging ?? false
        self.init(
            model: model ?? "IONIQ 5",
            percent: Int(ev?.evRange.percentage ?? 0),
            rangeMiles: ev.map { Int($0.evRange.range.units.convert($0.evRange.range.length, to: .miles)) } ?? 0,
            locked: status.lockStatus != .unlocked,
            charging: charging,
            pluggedIn: ev?.pluggedIn ?? false,
            chargeKW: ev?.chargeSpeed ?? 0,
            chargeDone: charging && seconds > 0 ? date.addingTimeInterval(seconds) : nil,
            limit: (ev?.currentTargetSOC ?? ev?.targetSocAC).map { Int($0) },
            climateOn: status.climateStatus.airControlOn,
            statusDate: date,
            isDemo: isDemo
        )
    }
}

// MARK: - Live Activity

@MainActor
enum ChargingActivity {
    private static var requesting = false
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ioniq", category: "LiveActivity")

    static func sync(_ car: CarSnapshot) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let current = Activity<ChargingAttributes>.activities.first
        guard car.charging else {
            if current != nil { endAll() }
            return
        }
        let state = ChargingAttributes.ContentState(
            percent: car.percent, limit: car.limit ?? 100, rangeMiles: car.rangeMiles,
            kw: car.chargeKW, doneAt: car.chargeDone, started: current?.content.state.started ?? .now
        )
        // Stale once the estimated finish is well past and we haven't heard anything newer.
        let content = ActivityContent(state: state, staleDate: (car.chargeDone ?? .now).addingTimeInterval(30 * 60))
        if let current {
            Task { await current.update(content) }
        } else if !requesting {
            requesting = true
            defer { requesting = false }
            do {
                _ = try Activity.request(attributes: ChargingAttributes(model: car.model), content: content)
            } catch {
                log.error("Live Activity request failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    static func endAll() {
        for activity in Activity<ChargingAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .default) }
        }
    }
}

// MARK: - Background refresh

/// While the app is closed, iOS occasionally lets us re-read Hyundai's *saved*
/// status to keep widgets, the Live Activity and the reminders current.
/// iOS decides how often — usually every 15–60 min.
@MainActor
enum BackgroundRefresh {
    static let id = (Bundle.main.bundleIdentifier ?? "ioniq") + ".refresh"

    /// Every ~20 min, or sooner when a left-open check is due.
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: id)
        var earliest = Date.now.addingTimeInterval(20 * 60)
        if let due = UnlockReminder.due { earliest = min(earliest, max(due, .now.addingTimeInterval(60))) }
        request.earliestBeginDate = earliest
        try? BGTaskScheduler.shared.submit(request)
    }

    static func run() async {
        guard let service = CarActions.makeService() else { schedule(); return }
        _ = try? await service.signIn()
        guard let status = try? await service.status(cached: true) else { schedule(); return }
        let settings = AppSettings()
        publish(status, settings: settings, service: service)
        CommandRunner.resolve(with: status, isDemo: service is DemoVehicleService)
        // The one place the app may wake the car on its own: once per parking stop,
        // to confirm a left-open car before alerting. Skipped when the 12V is low.
        if let fresh = await UnlockReminder.verifyIfDue(service: service, status: status,
                                                         minutes: settings.unlockReminderMinutes) {
            publish(fresh, settings: settings, service: service)
        }
        schedule()
    }

    private static func publish(_ status: VehicleStatus, settings: AppSettings, service: VehicleService) {
        CarSync.publish(status, model: SharedStore.load()?.model, isDemo: service is DemoVehicleService,
                        reminderMinutes: settings.unlockReminderMinutes)
    }
}
