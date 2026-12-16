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
    var command: CommandProgress? = nil
}

struct CarProvider: TimelineProvider {
    func placeholder(in context: Context) -> CarEntry { CarEntry(date: .now, car: .placeholder) }

    func getSnapshot(in context: Context, completion: @escaping (CarEntry) -> Void) {
        completion(CarEntry(date: .now, car: SharedStore.load() ?? .placeholder))
    }

    /// The app (and its background refresh) writes the snapshot and asks for a reload.
    /// We also tick every 30 min so "6:30 PM" style labels and charge countdowns stay honest,
    /// and redraw when a command's banner should change on its own (lost, or time to hide).
    func getTimeline(in context: Context, completion: @escaping (Timeline<CarEntry>) -> Void) {
        let car = SharedStore.load() ?? .placeholder
        let command = CommandLog.load()
        var entries = [CarEntry(date: .now, car: car, command: command)]
        if let command, let change = command.nextChange(after: .now) {
            entries.append(CarEntry(date: change, car: car, command: command))
        }
        completion(Timeline(entries: entries, policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

struct CarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CarWidget", provider: CarProvider()) { entry in
            CarWidgetView(car: entry.car, command: entry.command, date: entry.date)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [Color(red: 0.06, green: 0.075, blue: 0.11), Theme.background],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
        .configurationDisplayName("IONIQ 5")
        .description("Battery, range and lock state, with Lock and climate buttons.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall, .systemMedium,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

#Preview(as: .systemMedium) { CarWidget() } timeline: { CarEntry(date: .now, car: .placeholder) }
