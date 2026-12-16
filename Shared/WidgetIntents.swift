import AppIntents
import Foundation

/// What the widget's buttons can do. Unlock is not here on purpose: the widget's
/// Unlock button only opens the app, where you unlock from the Car tab.
enum WidgetCarAction: String, AppEnum, CaseIterable, Sendable {
    case lock, warmUp, coolDown, stopClimate

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Car action"
    static let caseDisplayRepresentations: [WidgetCarAction: DisplayRepresentation] = [
        .lock: "Lock", .warmUp: "Warm up", .coolDown: "Cool down", .stopClimate: "Stop climate",
    ]

    var command: CarCommand {
        switch self {
        case .lock: .lock
        case .warmUp, .coolDown: .climateStart
        case .stopClimate: .climateStop
        }
    }
}

/// A widget button. As a LiveActivityIntent, iOS runs it inside the app's process
/// (in the background), so the login never leaves the app and the widget holds no keys.
struct WidgetCarIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Car action from widget"
    static let isDiscoverable = false

    @Parameter(title: "Action") var action: WidgetCarAction

    init() {}
    init(_ action: WidgetCarAction) { self.action = action }

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        try await WidgetCommands.perform(action)
        #endif
        return .result()
    }
}

/// The widget's Unlock button: opens the app on the Car tab.
struct OpenCarIntent: AppIntent {
    static let title: LocalizedStringResource = "Open car"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    init() {}
    func perform() async throws -> some IntentResult { .result() }
}

/// One button on the widget. Pure logic, so it's unit-tested.
struct WidgetButton: Equatable {
    enum Kind: Equatable { case run(WidgetCarAction), openCar }
    enum Tint: Equatable { case plain, accent, warm, cool }

    var kind: Kind
    var title: String
    var symbol: String
    var tint: Tint

    /// A climate run lasts at most 30 min, so an older "climate on" is over.
    static let climateMaxAge: TimeInterval = 30 * 60

    /// Lock (or Unlock, which opens the app), then climate: Stop while it's on,
    /// otherwise the presets (the small widget gets the one that fits the season).
    static func resolve(for car: CarSnapshot, small: Bool, now: Date = .now,
                        calendar: Calendar = .current) -> [WidgetButton] {
        let lock = car.locked
            ? WidgetButton(kind: .openCar, title: "Unlock", symbol: "lock.open", tint: .plain)
            : WidgetButton(kind: .run(.lock), title: "Lock", symbol: "lock.fill", tint: .warm)

        let climateOn = car.climateOn && now.timeIntervalSince(car.statusDate) < climateMaxAge
        if climateOn {
            return [lock, WidgetButton(kind: .run(.stopClimate), title: "Stop", symbol: "power", tint: .accent)]
        }
        let warm = WidgetButton(kind: .run(.warmUp), title: car.warmUpF.map { "\($0)°" } ?? "Warm",
                                symbol: "flame.fill", tint: .warm)
        let cool = WidgetButton(kind: .run(.coolDown), title: car.coolDownF.map { "\($0)°" } ?? "Cool",
                                symbol: "snowflake", tint: .cool)
        guard small else { return [lock, warm, cool] }
        let summer = (5...9).contains(calendar.component(.month, from: now))
        return [lock, summer ? cool : warm]
    }
}
