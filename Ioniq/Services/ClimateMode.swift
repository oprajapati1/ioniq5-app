import SwiftUI
import BetterBlueKit

/// What the climate is doing: warming (orange), cooling (blue) or just holding a
/// middle temperature (teal).
///
/// Hyundai only reports "climate on" and the set temperature, not the cabin
/// temperature, so the mode comes from what was started:
/// - Started with Warm up / Cool down → that preset's mode, whatever its temperature.
/// - Anything else → by the set temperature:
///   72° or more is warming, 68° or less is cooling, and 69–71° is warming only if
///   something is heating (seats, defrost, wheel), otherwise holding.
enum ClimateMode: String, Codable, Equatable {
    case warming, cooling, holding

    static let warmAtOrAbove = 72.0
    static let coolAtOrBelow = 68.0

    static func guess(targetF: Double?, heaters: Bool) -> ClimateMode {
        guard let t = targetF else { return heaters ? .warming : .holding }
        if t >= warmAtOrAbove { return .warming }
        if t <= coolAtOrBelow { return .cooling }
        return heaters ? .warming : .holding
    }

    var tint: Color {
        switch self {
        case .warming: Theme.warm
        case .cooling: Theme.cool
        case .holding: Theme.accent
        }
    }

    var symbol: String {
        switch self {
        case .warming: "flame.fill"
        case .cooling: "snowflake"
        case .holding: "fan.fill"
        }
    }
}

/// The last climate run started from this phone (app, widget or Siri). The car
/// doesn't report seat heat or how long it will run, so this fills those in.
struct ClimateSession: Codable, Equatable {
    var mode: ClimateMode
    var preset: ClimatePreset
    var startedAt: Date

    var endsAt: Date { startedAt.addingTimeInterval(Double(preset.minutes) * 60) }

    private static let key = "climate.session.v1"

    static var last: ClimateSession? {
        get {
            UserDefaults.standard.data(forKey: key)
                .flatMap { try? JSONDecoder().decode(ClimateSession.self, from: $0) }
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    init(preset: ClimatePreset, mode: ClimateMode? = nil, startedAt: Date = .now) {
        self.preset = preset
        self.startedAt = startedAt
        self.mode = mode ?? ClimateMode.guess(targetF: preset.temperatureF, heaters: preset.heats)
    }
}

extension ClimatePreset {
    /// Anything that only makes sense when it's cold.
    var heats: Bool { frontDefrost || rearDefrost || driverSeatHeat > 0 || passengerSeatHeat > 0 }

    /// "Seats · Defrost", for the running climate's subtitle.
    var extras: [String] {
        var list: [String] = []
        if driverSeatHeat > 0 || passengerSeatHeat > 0 { list.append("Seats") }
        if frontDefrost || rearDefrost { list.append("Defrost") }
        return list
    }
}

/// The climate as the screen should show it right now, or nil when it's off.
struct ClimateState: Equatable {
    var mode: ClimateMode
    var targetF: Int?
    /// When the run ends, if it was started from this phone.
    var endsAt: Date?
    var extras: [String] = []
    /// The run this state comes from, if it was started from this phone.
    var session: ClimateSession?

    /// "Warming to 74°", "Cooling to 66°", "Holding 70°".
    var title: String {
        guard let t = targetF else { return "Climate on" }
        switch mode {
        case .warming: return "Warming to \(t)°"
        case .cooling: return "Cooling to \(t)°"
        case .holding: return "Holding \(t)°"
        }
    }

    /// "8 min left · Seats", or nil.
    func detail(at now: Date = .now) -> String? {
        var parts: [String] = []
        if let endsAt, endsAt > now {
            let minutes = Int((endsAt.timeIntervalSince(now) / 60).rounded(.up))
            parts.append(minutes <= 1 ? "1 min left" : "\(minutes) min left")
        }
        parts += extras
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// - Parameters:
    ///   - reportedAt: when the car sent `status`. A run of ours that has ended since
    ///     the car last reported is shown as off: the car turns itself off on time,
    ///     even though its last report still says "on".
    static func current(_ status: VehicleStatus?, session: ClimateSession?,
                        reportedAt: Date?, now: Date = .now) -> ClimateState? {
        guard let climate = status?.climateStatus, climate.airControlOn else { return nil }
        let reported = climate.temperature
        var target: Double? = reported.units.convert(reported.value, to: .fahrenheit)
        if let t = target, !(55...95).contains(t) { target = nil }     // LO/HI codes

        // Our run, if the car's set temperature agrees and it started recently enough.
        let ours = session.flatMap { s -> ClimateSession? in
            if let t = target, abs(t - s.preset.temperatureF) > 1.5 { return nil }
            guard now >= s.startedAt.addingTimeInterval(-60),
                  now < s.endsAt.addingTimeInterval(30 * 60) else { return nil }
            return s
        }

        if let s = ours {
            if now >= s.endsAt, (reportedAt ?? .distantPast) < s.endsAt { return nil }
            var extras = s.preset.extras
            if climate.steeringWheelHeatingOn { extras.append("Wheel") }
            return ClimateState(mode: s.mode, targetF: Int((target ?? s.preset.temperatureF).rounded()),
                                endsAt: s.endsAt, extras: extras, session: s)
        }

        var extras: [String] = []
        if climate.defrostOn { extras.append("Defrost") }
        if climate.steeringWheelHeatingOn { extras.append("Wheel") }
        let mode = ClimateMode.guess(targetF: target, heaters: !extras.isEmpty)
        return ClimateState(mode: mode, targetF: target.map { Int($0.rounded()) }, extras: extras)
    }
}
