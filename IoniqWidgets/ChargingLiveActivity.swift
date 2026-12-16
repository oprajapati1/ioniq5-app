import ActivityKit
import WidgetKit
import SwiftUI

/// Lock Screen + Dynamic Island while charging. The countdown ticks on its own,
/// so it stays live between the app's status reads.
struct ChargingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ChargingAttributes.self) { context in
            LockScreenCharging(model: context.attributes.model, state: context.state)
                .activityBackgroundTint(Theme.background)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(alignment: .lastTextBaseline, spacing: 2) {
                        Text("\(s.percent)").font(.system(size: 34, weight: .light))
                        Text("%").font(.system(size: 15)).foregroundStyle(Theme.secondary)
                    }
                    .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 1) {
                        TimeLeft(doneAt: s.doneAt, ticking: true).font(.system(size: 17, weight: .medium))
                        Text("left").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    }
                    .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    Image("IONIQ5Small").resizable().scaledToFit().frame(height: 30)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        LevelBar(value: Double(s.percent) / 100, limit: Double(s.limit) / 100, height: 5)
                        HStack {
                            Text(s.kw > 0 ? "\(s.kw.formatted(.number.precision(.fractionLength(1)))) kW" : "Charging")
                            Spacer()
                            if let done = s.doneAt {
                                Text("Done \(done.formatted(date: .omitted, time: .shortened))")
                            } else {
                                Text("Limit \(s.limit)%")
                            }
                        }
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                HStack(spacing: 3) {
                    Image(systemName: "bolt.fill").foregroundStyle(Theme.accent)
                    Text("\(s.percent)%").font(.system(size: 14, weight: .medium))
                }
            } compactTrailing: {
                TimeLeft(doneAt: s.doneAt, ticking: true).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, alignment: .trailing)
            } minimal: {
                Image(systemName: "bolt.fill").foregroundStyle(Theme.accent)
            }
            .keylineTint(Theme.accent)
        }
    }
}

private struct LockScreenCharging: View {
    let model: String
    let state: ChargingAttributes.ContentState

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Image(systemName: "bolt.fill").foregroundStyle(Theme.accent)
                        Text("Charging").foregroundStyle(Theme.accent)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    HStack(alignment: .lastTextBaseline, spacing: 2) {
                        Text("\(state.percent)").font(.system(size: 40, weight: .light))
                        Text("%").font(.system(size: 18)).foregroundStyle(Theme.secondary)
                    }
                }
                Spacer()
                Image("IONIQ5Small").resizable().scaledToFit().frame(height: 52)
                    .colorMultiply(Color(red: 0.82, green: 0.86, blue: 0.95))
            }
            LevelBar(value: Double(state.percent) / 100, limit: Double(state.limit) / 100, height: 5)
            HStack(spacing: 0) {
                stat(state.kw > 0 ? "\(state.kw.formatted(.number.precision(.fractionLength(1)))) kW" : "—", "rate")
                    .frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 1) {
                    TimeLeft(doneAt: state.doneAt).font(.system(size: 15, weight: .medium))
                        .multilineTextAlignment(.center)
                    Text("left").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity)
                stat(state.doneAt?.formatted(date: .omitted, time: .shortened) ?? "Limit \(state.limit)%", "done at")
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .foregroundStyle(.white)
        .padding(18)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 1) {
            Text(value).font(.system(size: 15, weight: .medium))
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.secondary)
        }
    }
}

/// "48:12" counting down to the finish time, or "—".
private struct TimeLeft: View {
    let doneAt: Date?
    /// Dynamic Island: a compact ticking "34:12". Lock Screen: "34 minutes", which
    /// never turns into "34:--" when the screen dims.
    var ticking = false
    var body: some View {
        if let doneAt, doneAt > .now, ticking {
            Text(timerInterval: Date.now...doneAt, countsDown: true, showsHours: true)
                .monospacedDigit()
        } else if let doneAt, doneAt > .now {
            // "1 hr 12 min" / "34 min": minute precision, so the Lock Screen never shows "34:--".
            Text(.currentDate, format: .offset(to: doneAt, allowedFields: [.hour, .minute], maxFieldCount: 2, sign: .never))
                .monospacedDigit()
        } else {
            Text("—")
        }
    }
}
