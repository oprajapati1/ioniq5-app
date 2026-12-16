import WidgetKit
import SwiftUI

@main
struct IoniqWidgets: WidgetBundle {
    var body: some Widget {
        CarWidget()
        ChargingLiveActivity()
    }
}

// MARK: - Timeline

struct CarEntry: TimelineEntry {
    let date: Date
    let car: CarSnapshot
}

struct CarProvider: TimelineProvider {
    func placeholder(in context: Context) -> CarEntry { CarEntry(date: .now, car: .placeholder) }

    func getSnapshot(in context: Context, completion: @escaping (CarEntry) -> Void) {
        completion(CarEntry(date: .now, car: SharedStore.load() ?? .placeholder))
    }

    /// The app (and its background refresh) writes the snapshot and asks for a reload.
    /// We also tick every 30 min so "6:30 PM" style labels and charge countdowns stay honest.
    func getTimeline(in context: Context, completion: @escaping (Timeline<CarEntry>) -> Void) {
        let entry = CarEntry(date: .now, car: SharedStore.load() ?? .placeholder)
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

struct CarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CarWidget", provider: CarProvider()) { entry in
            CarWidgetView(car: entry.car)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [Color(red: 0.06, green: 0.075, blue: 0.11), Theme.background],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
        .configurationDisplayName("IONIQ 5")
        .description("Battery, range and lock state at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Views

struct CarWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let car: CarSnapshot

    var body: some View {
        switch family {
        case .systemSmall: small
        case .systemMedium: medium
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

    // ▢ Small: status · car · 84% / 169 mi · bar
    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: car.charging ? "bolt.fill" : lockIcon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(car.locked || car.charging ? Theme.accent : Theme.warm)
                Text(statusText).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(white: 0.75))
            }
            carImage.frame(maxWidth: .infinity).padding(.vertical, 6)
            HStack(alignment: .lastTextBaseline) {
                Text("\(car.percent)%").font(.system(size: 26, weight: .light))
                Spacer(minLength: 0)
                Text("\(car.rangeMiles) mi").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            LevelBar(value: Double(car.percent) / 100, limit: car.charging ? car.limit.map { Double($0) / 100 } : nil,
                     height: 3)
                .padding(.top, 6)
        }
        .foregroundStyle(.white)
    }

    // ▭ Medium: numbers on the left, car on the right.
    private var medium: some View {
        HStack(spacing: 10) {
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
                        Text("Charging · done \(done.formatted(date: .omitted, time: .shortened))")
                    } else {
                        Text(statusText)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color(white: 0.75))
                .lineLimit(1)
            }
            .frame(width: 120, alignment: .leading)
            VStack(spacing: 10) {
                carImage
                LevelBar(value: Double(car.percent) / 100,
                         limit: car.limit.map { Double($0) / 100 }, height: 3)
            }
        }
        .foregroundStyle(.white)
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

#Preview(as: .systemMedium) { CarWidget() } timeline: { CarEntry(date: .now, car: .placeholder) }
