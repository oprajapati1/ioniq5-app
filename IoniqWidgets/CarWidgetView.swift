import SwiftUI
import WidgetKit
#if WIDGET_RENDER_TESTS
// The test suite also compiles this file, to render the widgets to images.
@testable import Ioniq
#endif

// MARK: - Views

struct CarWidgetView: View {
    @Environment(\.widgetFamily) private var widgetFamily
    let car: CarSnapshot
    var command: CommandProgress? = nil
    var date: Date = .now
    /// Set only by the tests that render the widget to images.
    var familyOverride: WidgetFamily? = nil
    private var family: WidgetFamily { familyOverride ?? widgetFamily }

    var body: some View {
        switch family {
        // Margins are ours (see contentMarginsDisabled): a little tighter at the
        // bottom of the medium widget so its buttons sit lower.
        case .systemSmall: small.padding(16)
        case .systemMedium: medium.padding(EdgeInsets(top: 15, leading: 16, bottom: 11, trailing: 14))
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        default: inline
        }
    }

    private var lockIcon: String { car.locked ? "lock.fill" : "lock.open.fill" }
    private var tint: Color { car.charging ? Theme.accent : (car.percent <= 20 ? Theme.warm : Theme.accent) }

    private var statusText: String {
        if car.charging { return "Charging" }
        return car.locked ? "Locked" : "Unlocked"
    }

    private var carImage: some View {
        Image("IONIQ5").resizable().scaledToFit()
            .colorMultiply(Color(red: 0.82, green: 0.86, blue: 0.95))
            .shadow(color: .black.opacity(0.7), radius: 6, y: 5)
    }

    // ▢ Small: status · range / car / 84% / [lock] [climate]
    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: car.charging ? "bolt.fill" : lockIcon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(car.locked || car.charging ? Theme.accent : Theme.warm)
                Text(statusText).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(white: 0.75))
                Spacer(minLength: 0)
                Text("\(car.rangeMiles) mi").font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            carImage.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.vertical, 2)
            Text("\(car.percent)%").font(.system(size: 24, weight: .light))
                .padding(.bottom, 6)
            controls(small: true)
        }
        .foregroundStyle(.white)
    }

    // ▭ Medium: numbers on the left; car, bar and buttons on the right.
    private var medium: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(car.model.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1.2)
                    .foregroundStyle(Theme.secondary)
                Spacer(minLength: 4)
                Text("\(car.percent)%").font(.system(size: 38, weight: .light))
                Text("\(car.rangeMiles) mi").font(.system(size: 13)).foregroundStyle(Theme.secondary)
                Spacer(minLength: 6)
                HStack(spacing: 5) {
                    Image(systemName: car.charging ? "bolt.fill" : lockIcon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(car.locked || car.charging ? Theme.accent : Theme.warm)
                    if car.charging, let done = car.chargeDone, done > .now {
                        Text("Done \(done.formatted(date: .omitted, time: .shortened))")
                    } else {
                        Text(statusText)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color(white: 0.75))
                .lineLimit(1)
            }
            .frame(width: 108, alignment: .leading)
            VStack(spacing: 0) {
                // Car and bar sit up top; the free space goes between the bar and the buttons.
                carImage.frame(height: 70)
                LevelBar(value: Double(car.percent) / 100,
                         limit: car.limit.map { Double($0) / 100 }, height: 3)
                    .padding(.top, 9)
                Spacer(minLength: 10)
                // Sits on the bottom edge, in line with the status text on the left.
                controls(small: false)
            }
        }
        .foregroundStyle(.white)
    }

    // MARK: Buttons

    /// The buttons, or, while a command is out, how it's going.
    @ViewBuilder private func controls(small: Bool) -> some View {
        if let command, command.isVisible(at: date) {
            progressPill(command, small: small)
        } else {
            HStack(spacing: 6) {
                ForEach(WidgetButton.resolve(for: car, small: small, now: date), id: \.title) { button in
                    WidgetControl(button: button, showTitle: !small || button.kind != .run(.lock) && button.kind != .openCar)
                }
            }
        }
    }

    private func progressPill(_ command: CommandProgress, small: Bool) -> some View {
        let lost = command.isLost(at: date)
        let (symbol, tint): (String, Color) = switch command.phase {
        case _ where lost: ("clock", Theme.warm)
        case .sending, .waiting: (command.command.symbol, Theme.accent)
        case .confirmed, .accepted: ("checkmark.circle.fill", Theme.accent)
        case .unconfirmed: ("clock", Theme.warm)
        case .failed: ("exclamationmark.triangle.fill", Theme.warm)
        }
        return HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(small ? command.shortTitle(at: date) : command.title(at: date))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(.system(size: 11, weight: .medium))
        .frame(maxWidth: .infinity)
        .frame(height: WidgetControl.height)
        .background(Capsule().fill(.white.opacity(0.07)))
    }

    // ◯ Lock Screen circular: battery ring.
    private var circular: some View {
        Gauge(value: Double(car.percent), in: 0...100) {
            Image(systemName: car.charging ? "bolt.fill" : "car.fill")
        } currentValueLabel: {
            Text("\(car.percent)").font(.system(size: 17, weight: .medium))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
    }

    // ▭ Lock Screen rectangular.
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: car.charging ? "bolt.fill" : lockIcon).font(.system(size: 11, weight: .semibold))
                Text(car.model).font(.system(size: 13, weight: .semibold))
            }
            .widgetAccentable()
            Text("\(car.percent)%  ·  \(car.rangeMiles) mi").font(.system(size: 15, weight: .medium))
            Gauge(value: Double(car.percent), in: 0...100) { EmptyView() }
                .gaugeStyle(.accessoryLinearCapacity)
        }
    }

    // — Lock Screen inline (above the clock).
    private var inline: some View {
        Label("\(car.percent)% · \(car.rangeMiles) mi", systemImage: car.charging ? "bolt.fill" : lockIcon)
    }
}

/// A pill-shaped widget button in the app's style.
struct WidgetControl: View {
    static let height: CGFloat = 32
    let button: WidgetButton
    var showTitle = true

    private var tint: Color {
        switch button.tint {
        case .plain: Color(white: 0.85)
        case .accent: Theme.accent
        case .warm: Theme.warm
        case .cool: Theme.cool
        }
    }

    var body: some View {
        Group {
            switch button.kind {
            case .run(let action): Button(intent: WidgetCarIntent(action)) { label }
            case .openCar: Button(intent: OpenCarIntent()) { label }
            }
        }
        .buttonStyle(.plain)
    }

    private var label: some View {
        // Lock/Unlock takes the width its word needs; the other pills share the rest.
        let hug = showTitle && (button.kind == .openCar || button.kind == .run(.lock))
        return HStack(spacing: 4) {
            Image(systemName: button.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
            if showTitle {
                Text(button.title).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                    .lineLimit(1).fixedSize()
            }
        }
        .padding(.horizontal, hug ? 12 : 4)
        .frame(maxWidth: hug ? nil : .infinity)
        .frame(height: Self.height)
        .background(Capsule().fill(.white.opacity(0.08)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.06)))
        .contentShape(Capsule())
    }
}

