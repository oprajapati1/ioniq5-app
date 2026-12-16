import AppIntents
import BetterBlueKit

/// Shared plumbing for Siri/Shortcuts and notification actions: talks to Hyundai
/// with the saved login, without needing the app on screen.
@MainActor
enum CarActions {
    static func makeService() -> VehicleService? {
        if UserDefaults.standard.bool(forKey: "demoMode") { return DemoVehicleService() }
        guard let creds = Keychain.load() else { return nil }
        return try? LiveVehicleService(credentials: creds) { token in
            guard var saved = Keychain.load() else { return }
            saved.refreshToken = token
            Keychain.save(saved)
        }
    }

    /// Sends and tracks the command, so the widget and app show "Waiting for car…".
    /// Siri answers right away (watchFor 0); the app settles it later.
    static func send(_ command: VehicleCommand, as kind: CarCommand, watchFor: TimeInterval = 0) async throws {
        guard let service = makeService() else { throw CarIntentError.signedOut }
        try await CommandRunner.run(command, as: kind, service: service,
                                    isDemo: service is DemoVehicleService, watchFor: watchFor)
    }

    static func climate(_ preset: ClimatePreset) -> VehicleCommand {
        .startClimate(VehicleStore.climateOptions(for: preset))
    }

    /// Starts a preset and remembers it, so the app shows it warming or cooling.
    static func startClimate(_ preset: ClimatePreset, mode: ClimateMode, watchFor: TimeInterval = 0) async throws {
        let startedAt = Date.now
        try await send(climate(preset), as: .climateStart, watchFor: watchFor)
        ClimateSession.last = ClimateSession(preset: preset, mode: mode, startedAt: startedAt)
    }

    static func stopClimate(watchFor: TimeInterval = 0) async throws {
        try await send(.stopClimate, as: .climateStop, watchFor: watchFor)
        ClimateSession.last = nil
    }
}

enum CarIntentError: Error, CustomLocalizedStringResourceConvertible {
    case signedOut
    var localizedStringResource: LocalizedStringResource { "Open the IONIQ 5 app and sign in first." }
}

struct LockCarIntent: AppIntent {
    static let title: LocalizedStringResource = "Lock Car"
    static let description = IntentDescription("Locks your IONIQ 5.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await CarActions.send(.lock, as: .lock)
        return .result(dialog: "Locking your car.")
    }
}

struct UnlockCarIntent: AppIntent {
    static let title: LocalizedStringResource = "Unlock Car"
    static let description = IntentDescription("Unlocks your IONIQ 5.")
    // Unlocking from a locked phone would be a security hole.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await requestConfirmation(dialog: "Unlock your car?")
        try await CarActions.send(.unlock, as: .unlock)
        return .result(dialog: "Unlocking your car.")
    }
}

struct WarmUpIntent: AppIntent {
    static let title: LocalizedStringResource = "Warm Up Car"
    static let description = IntentDescription("Starts climate with your Warm up preset.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let preset = AppSettings().winter
        try await CarActions.startClimate(preset, mode: .warming)
        return .result(dialog: "Warming up to \(Int(preset.temperatureF))° for \(preset.minutes) minutes.")
    }
}

struct CoolDownIntent: AppIntent {
    static let title: LocalizedStringResource = "Cool Down Car"
    static let description = IntentDescription("Starts climate with your Cool down preset.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let preset = AppSettings().summer
        try await CarActions.startClimate(preset, mode: .cooling)
        return .result(dialog: "Cooling down to \(Int(preset.temperatureF))° for \(preset.minutes) minutes.")
    }
}

struct StopClimateIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Car Climate"

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await CarActions.stopClimate()
        return .result(dialog: "Turning climate off.")
    }
}

/// Reads Hyundai's saved status (doesn't wake the car).
struct CarStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Car Battery"
    static let description = IntentDescription("Battery, range and lock state from the last status.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let service = CarActions.makeService() else { throw CarIntentError.signedOut }
        let status = try await service.status(cached: true)
        guard let ev = status.evStatus else { return .result(dialog: "I couldn't read your car's battery.") }
        let miles = Int(ev.evRange.range.units.convert(ev.evRange.range.length, to: .miles))
        var line = "Your car is at \(Int(ev.evRange.percentage)) percent, about \(miles) miles of range"
        line += status.lockStatus == .unlocked ? ", and it's unlocked." : ", and it's locked."
        if ev.charging { line += " It's charging." }
        return .result(dialog: "\(line)")
    }
}

struct CarShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: WarmUpIntent(), phrases: [
            "Warm up my car with \(.applicationName)", "Warm up \(.applicationName)", "Heat up \(.applicationName)",
        ], shortTitle: "Warm up", systemImageName: "flame.fill")
        AppShortcut(intent: CoolDownIntent(), phrases: [
            "Cool down my car with \(.applicationName)", "Cool down \(.applicationName)",
        ], shortTitle: "Cool down", systemImageName: "snowflake")
        AppShortcut(intent: LockCarIntent(), phrases: [
            "Lock my car with \(.applicationName)", "Lock \(.applicationName)",
        ], shortTitle: "Lock", systemImageName: "lock.fill")
        AppShortcut(intent: UnlockCarIntent(), phrases: [
            "Unlock my car with \(.applicationName)", "Unlock \(.applicationName)",
        ], shortTitle: "Unlock", systemImageName: "lock.open.fill")
        AppShortcut(intent: CarStatusIntent(), phrases: [
            "How charged is \(.applicationName)", "\(.applicationName) battery", "Check \(.applicationName)",
        ], shortTitle: "Battery", systemImageName: "battery.75percent")
        AppShortcut(intent: StopClimateIntent(), phrases: [
            "Turn off climate in \(.applicationName)", "Stop \(.applicationName) climate",
        ], shortTitle: "Stop climate", systemImageName: "power")
    }
}

/// Runs a widget button's command in the app's process. iOS gives it about 30 s,
/// so it watches for the car's report for 20 s; the app settles the rest later.
@MainActor
enum WidgetCommands {
    static func perform(_ action: WidgetCarAction) async throws {
        let settings = AppSettings()
        switch action {
        case .lock: try await CarActions.send(.lock, as: .lock, watchFor: 20)
        case .warmUp: try await CarActions.startClimate(settings.winter, mode: .warming, watchFor: 20)
        case .coolDown: try await CarActions.startClimate(settings.summer, mode: .cooling, watchFor: 20)
        case .stopClimate: try await CarActions.stopClimate(watchFor: 20)
        }
    }
}
