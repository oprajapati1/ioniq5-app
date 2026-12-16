import SwiftUI
import Charts
import BetterBlueKit

/// 12V level, its trend from every status the app has read, and the doors.
struct CarHealthCard: View {
    let status: VehicleStatus?

    var body: some View {
        let history = TwelveVolt.history.filter { $0.date > .now.addingTimeInterval(-30 * 86_400) }
        let percent = status?.battery12V.flatMap { $0 > 0 ? $0 : nil }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "minus.plus.batteryblock")
                    .foregroundStyle(tint(percent))
                Text("12V battery").font(.system(size: 15, weight: .medium))
                Spacer()
                if let percent {
                    Text("\(percent)%").font(.system(size: 17, weight: .semibold)).monospacedDigit()
                    Text(word(percent)).font(.system(size: 13)).foregroundStyle(tint(percent))
                } else {
                    Text("Not reported").font(.system(size: 13)).foregroundStyle(Theme.secondary)
                }
            }
            if history.count >= 2 {
                Chart {
                    RuleMark(y: .value("Low", TwelveVolt.low))
                        .foregroundStyle(Theme.warm.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    ForEach(history) { r in
                        LineMark(x: .value("Date", r.date), y: .value("12V", r.percent))
                            .foregroundStyle(Theme.accent)
                            .interpolationMethod(.monotone)
                    }
                }
                .chartYScale(domain: 40...100)
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(values: [TwelveVolt.low, 100]) { _ in
                        AxisValueLabel().foregroundStyle(Theme.secondary)
                    }
                }
                .frame(height: 54)
                Text("Last 30 days · \(history.count) readings")
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            if let status {
                Divider().overlay(Theme.hairline)
                HStack {
                    Image(systemName: "car.side").foregroundStyle(Theme.secondary)
                    Text("Doors, trunk & hood").font(.system(size: 15))
                    Spacer()
                    let open = openParts(status)
                    Text(open.isEmpty ? "All closed" : open.joined(separator: ", ").capitalizedFirst + " open")
                        .font(.system(size: 13))
                        .foregroundStyle(open.isEmpty ? Theme.secondary : Theme.warm)
                }
                HStack {
                    Image(systemName: "tirepressure").foregroundStyle(Theme.secondary)
                    Text("Tire pressure").font(.system(size: 15))
                    Spacer()
                    let tires = OpenPart.tires(status)
                    Text(status.tirePressureWarning == nil ? "Not reported"
                         : tires.isEmpty ? "OK"
                         : "Low: " + tires.map { $0.label.replacingOccurrences(of: " tire", with: "").lowercased() }.joined(separator: ", "))
                        .font(.system(size: 13))
                        .foregroundStyle(tires.isEmpty ? Theme.secondary : Theme.warm)
                }
            }
        }
        .padding(16)
        .background(Theme.background.opacity(0.6), in: .rect(cornerRadius: 18))
    }

    private func openParts(_ s: VehicleStatus) -> [String] {
        var out: [String] = []
        if let d = s.doorOpen {
            let n = [d.frontLeft, d.frontRight, d.backLeft, d.backRight].filter { $0 }.count
            if n > 0 { out.append(n == 1 ? "a door" : "\(n) doors") }
        }
        if s.trunkOpen == true { out.append("trunk") }
        if s.hoodOpen == true { out.append("hood") }
        return out
    }

    private func word(_ p: Int) -> String {
        p >= TwelveVolt.good ? "Healthy" : p >= TwelveVolt.low ? "OK" : "Low"
    }

    private func tint(_ p: Int?) -> Color {
        guard let p else { return Theme.secondary }
        return p >= TwelveVolt.good ? Theme.accent : p >= TwelveVolt.low ? .white : Theme.warm
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - Car tab: health strip and open-part markers

/// A door, the trunk or the hood that's open, and where it sits on the car render
/// (front three-quarter view: you see the hood, the driver side and the tailgate).
struct OpenPart: Identifiable, Equatable {
    let id: String
    /// Short callout on the car.
    let label: String
    let x: Double
    let y: Double
    /// Full phrase for the chip under the car.
    var chip: String { isTire ? "\(label) low" : "\(label) open" }
    var isTire: Bool { id.hasPrefix("tire") }

    static func list(_ s: VehicleStatus?) -> [OpenPart] {
        guard let s else { return [] }
        var out: [OpenPart] = []
        if s.hoodOpen == true { out.append(.init(id: "hood", label: "Hood", x: 0.17, y: 0.33)) }
        if let d = s.doorOpen {
            // Driver side is the side in view. Passenger doors sit just behind theirs, a touch higher.
            if d.frontLeft { out.append(.init(id: "fl", label: "Driver door", x: 0.54, y: 0.47)) }
            if d.backLeft { out.append(.init(id: "bl", label: "Rear door", x: 0.75, y: 0.45)) }
            if d.frontRight { out.append(.init(id: "fr", label: "Passenger door", x: 0.58, y: 0.33)) }
            if d.backRight { out.append(.init(id: "br", label: "Rear right door", x: 0.78, y: 0.31)) }
        }
        if s.trunkOpen == true { out.append(.init(id: "trunk", label: "Trunk", x: 0.93, y: 0.3)) }
        out += tires(s)
        return out
    }

    /// Low tire pressure lights. The driver-side wheels are in view; the passenger-side
    /// ones get a dot just inside their twin.
    static func tires(_ s: VehicleStatus) -> [OpenPart] {
        guard let t = s.tirePressureWarning, t.hasWarning else { return [] }
        if t.all || [t.frontLeft, t.frontRight, t.rearLeft, t.rearRight].allSatisfy({ $0 }) {
            return [.init(id: "tire-all", label: "All tires", x: 0.6, y: 0.8)]
        }
        var out: [OpenPart] = []
        if t.frontLeft { out.append(.init(id: "tire-fl", label: "Front left tire", x: 0.31, y: 0.74)) }
        if t.rearLeft { out.append(.init(id: "tire-rl", label: "Rear left tire", x: 0.87, y: 0.72)) }
        if t.frontRight { out.append(.init(id: "tire-fr", label: "Front right tire", x: 0.2, y: 0.62)) }
        if t.rearRight { out.append(.init(id: "tire-rr", label: "Rear right tire", x: 0.74, y: 0.62)) }
        return out
    }
}

/// Warm, pulsing dots with small callouts, laid over the car render.
struct OpenPartMarkers: View {
    let parts: [OpenPart]
    @State private var pulse = false

    var body: some View {
        GeometryReader { geo in
            ForEach(parts) { part in
                VStack(spacing: 4) {
                    Text(part.label)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.black.opacity(0.65), in: .capsule)
                        .overlay(Capsule().stroke(Theme.warm.opacity(0.6), lineWidth: 0.5))
                        .foregroundStyle(Theme.warm)
                        .fixedSize()
                    ZStack {
                        Circle().fill(Theme.warm.opacity(0.35))
                            .frame(width: 26, height: 26)
                            .scaleEffect(pulse ? 1.25 : 0.6)
                            .opacity(pulse ? 0 : 0.9)
                        Circle().fill(Theme.warm).frame(width: 9, height: 9)
                            .shadow(color: Theme.warm, radius: 6)
                    }
                }
                // Anchor the dot (not the label) on the spot.
                .position(x: geo.size.width * part.x, y: geo.size.height * part.y - 11)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
        }
        .animation(.snappy, value: parts)
        .allowsHitTesting(false)
    }
}

/// "12V 82% · All closed" under the car; warm when something needs a look. Tap for details.
struct HealthStrip: View {
    let status: VehicleStatus?
    let onTap: () -> Void

    var body: some View {
        let volts = status?.battery12V.flatMap { $0 > 0 ? $0 : nil }
        let open = OpenPart.list(status)
        Button(action: onTap) {
            HStack(spacing: 8) {
                chip(icon: "minus.plus.batteryblock",
                     text: volts.map { "12V  \($0)%" } ?? "12V  —",
                     warn: TwelveVolt.isLow(status))
                chip(icon: open.isEmpty ? "car.side" : open.allSatisfy(\.isTire) ? "exclamationmark.tirepressure" : "exclamationmark.triangle.fill",
                     text: open.isEmpty ? "All good" : summary(open),
                     warn: !open.isEmpty)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .animation(.snappy, value: open)
    }

    private func summary(_ open: [OpenPart]) -> String {
        if open.count == 1 { return open[0].chip }
        if open.allSatisfy(\.isTire) { return "Tire pressure low" }
        if open.contains(where: \.isTire) { return "\(open.count) alerts" }
        return "\(open.count) things open"
    }

    private func chip(icon: String, text: String, warn: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11))
            Text(text).font(.system(size: 12, weight: .medium)).monospacedDigit()
        }
        .foregroundStyle(warn ? Theme.warm : Color(white: 0.62))
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background(warn ? Theme.warm.opacity(0.12) : Color.white.opacity(0.05), in: .capsule)
    }
}
