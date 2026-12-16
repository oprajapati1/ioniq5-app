import Foundation

/// Every command the app can send to the car.
enum CarCommand: String, Codable, CaseIterable, Sendable {
    case lock, unlock, climateStart, climateStop, chargeStart, chargeStop, limits, schedule

    /// "Lock" → "Locked", for "Locked · confirmed by car".
    var doneText: String {
        switch self {
        case .lock: "Locked"
        case .unlock: "Unlocked"
        case .climateStart: "Climate on"
        case .climateStop: "Climate off"
        case .chargeStart: "Charging"
        case .chargeStop: "Charging stopped"
        case .limits: "Limits saved"
        case .schedule: "Schedule saved"
        }
    }

    var symbol: String {
        switch self {
        case .lock: "lock.fill"
        case .unlock: "lock.open.fill"
        case .climateStart, .climateStop: "fan.fill"
        case .chargeStart, .chargeStop, .limits, .schedule: "bolt.fill"
        }
    }

    /// Whether the car's status shows this command's result at all.
    var canConfirm: Bool { self != .limits && self != .schedule }

    /// Does this saved status show the command took effect? nil = the status can't tell us.
    func isDone(in car: CarSnapshot) -> Bool? {
        switch self {
        case .lock: car.locked
        case .unlock: !car.locked
        case .climateStart: car.climateOn
        case .climateStop: !car.climateOn
        case .chargeStart: car.charging
        case .chargeStop: !car.charging
        case .limits, .schedule: nil
        }
    }
}

/// Where a command is: sent to Hyundai, waiting for the car to report back,
/// then confirmed (or not). Saved in the App Group so the app, the widgets and
/// Siri all show the same story.
struct CommandProgress: Codable, Equatable, Identifiable, Sendable {
    enum Phase: String, Codable, Sendable {
        /// Hyundai is passing it to the car.
        case sending
        /// Hyundai accepted it; waiting for the car's next report to show it.
        case waiting
        /// The car's own report shows it took effect.
        case confirmed
        /// Hyundai accepted it, and there's nothing in the status to check (limits, schedule).
        case accepted
        /// Accepted, but the car hasn't reported it yet.
        case unconfirmed
        /// Hyundai refused it or the request failed.
        case failed
    }

    var id = UUID()
    var command: CarCommand
    var phase: Phase
    var startedAt: Date
    var updatedAt: Date
    var message: String?

    /// After this long, a command still "in flight" is assumed lost (the app was closed mid-way).
    static let giveUpAfter: TimeInterval = 150
    /// How long a finished result stays on screen.
    static let showResultFor: TimeInterval = 4 * 60
    /// Hyundai's report time and the phone's clock can differ a little.
    static let clockSlack: TimeInterval = 60

    init(command: CarCommand, phase: Phase = .sending, at date: Date = .now) {
        self.command = command
        self.phase = phase
        startedAt = date
        updatedAt = date
    }

    var inFlight: Bool { phase == .sending || phase == .waiting }

    /// In flight, but for so long that whoever was tracking it must have stopped.
    func isLost(at now: Date) -> Bool { inFlight && now.timeIntervalSince(startedAt) > Self.giveUpAfter }

    /// Still worth showing: in flight, or finished a moment ago.
    func isVisible(at now: Date) -> Bool {
        inFlight || now.timeIntervalSince(updatedAt) < Self.showResultFor
    }

    /// When the widget has to redraw this on its own (lost, or time to hide it).
    func nextChange(after now: Date) -> Date? {
        let change = inFlight ? startedAt.addingTimeInterval(Self.giveUpAfter + 1)
                              : updatedAt.addingTimeInterval(Self.showResultFor)
        return change > now ? change : nil
    }

    /// A status reported by the car since this command was sent that shows it took effect.
    func isConfirmed(by car: CarSnapshot) -> Bool {
        guard car.statusDate >= startedAt.addingTimeInterval(-Self.clockSlack) else { return false }
        return command.isDone(in: car) == true
    }

    /// Moves an in-flight command on, given a status freshly read from Hyundai.
    /// Never pass a status the app filled in itself: only Hyundai's.
    func resolved(with car: CarSnapshot?, at now: Date = .now) -> CommandProgress {
        guard inFlight else { return self }
        var next = self
        if let car, isConfirmed(by: car) {
            next.phase = .confirmed
        } else if isLost(at: now) {
            next.phase = .unconfirmed
        } else {
            return self
        }
        next.updatedAt = now
        return next
    }

    func title(at now: Date = .now) -> String {
        if isLost(at: now) { return "Sent · open the app to check" }
        switch phase {
        case .sending: return "Sending to car…"
        case .waiting: return "Waiting for car…"
        case .confirmed: return "\(command.doneText) · confirmed"
        case .accepted: return command.doneText
        case .unconfirmed: return "Sent · car hasn't reported yet"
        case .failed: return message.map { "Didn't go through · \($0)" } ?? "Didn't go through"
        }
    }

    /// Short form for the small widget.
    func shortTitle(at now: Date = .now) -> String {
        if isLost(at: now) { return "Check app" }
        switch phase {
        case .sending: return "Sending…"
        case .waiting: return "Waiting for car…"
        case .confirmed: return command.doneText
        case .accepted: return command.doneText
        case .unconfirmed: return "Not confirmed"
        case .failed: return "Didn't go through"
        }
    }
}

/// The current command, shared through the App Group.
enum CommandLog {
    private static let key = "command.v1"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: SharedStore.appGroup) }

    static func load() -> CommandProgress? {
        defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(CommandProgress.self, from: $0) }
    }

    static func save(_ progress: CommandProgress) {
        guard let data = try? JSONEncoder().encode(progress) else { return }
        defaults?.set(data, forKey: key)
    }

    static func clear() { defaults?.removeObject(forKey: key) }
}
