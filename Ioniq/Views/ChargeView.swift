import SwiftUI
import BetterBlueKit

struct ChargeView: View {
    @Environment(VehicleStore.self) private var store
    @State private var editingLimits = false
    @State private var editingSchedule = false

    private var ev: VehicleStatus.EVStatus? { store.status?.evStatus }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Charging").font(.system(size: 34, weight: .semibold))
                    Text(subtitle).font(.system(size: 16)).foregroundStyle(ev?.charging == true ? Theme.accent : Theme.secondary)
                }
                .padding(.top, 8)

                level.padding(.top, 34)

                if let ev, ev.charging { ChargingStats(ev: ev).padding(.top, 24) }

                if ev?.pluggedIn == true { chargeButton.padding(.top, 16) }

                Tile {
                    VStack(spacing: 0) {
                        SettingRow(title: "Home limit", value: "\(Int(ev?.targetSocAC ?? 100))%") { editingLimits = true }
                        Divider().overlay(Theme.hairline)
                        SettingRow(title: "Fast-charge limit", value: "\(Int(ev?.targetSocDC ?? 100))%") { editingLimits = true }
                        Divider().overlay(Theme.hairline)
                        SettingRow(title: "Off-peak window", value: offPeakText) { editingSchedule = true }
                    }
                }
                .padding(.top, 26)

                WeeklyEnergy().padding(.top, 14)
                EnergyTrends().padding(.top, 14).padding(.bottom, 20)
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.pullToRefresh() }
        .sheet(isPresented: $editingLimits) {
            LimitsSheet(ac: Int(ev?.targetSocAC ?? 80), dc: Int(ev?.targetSocDC ?? 80))
                .presentationDetents([.height(360)])
        }
        .sheet(isPresented: $editingSchedule) {
            ScheduleSheet(window: ev?.chargingSchedule?.offPeakWindow)
                .presentationDetents([.height(340)])
        }
    }

    private var subtitle: String {
        guard let ev else { return "—" }
        if ev.charging {
            return ev.plugType == .dcCharger ? "Fast charger" : "Home charger"
        }
        if ev.isWaitingForScheduledCharge, let start = ev.expectedChargeStart(after: .now) {
            return "Plugged in · starts \(start.formatted(date: .omitted, time: .shortened))"
        }
        return ev.pluggedIn ? "Plugged in" : "Not plugged in"
    }

    private var level: some View {
        let pct = ev?.evRange.percentage ?? 0
        let limit = ev?.currentTargetSOC ?? ev?.targetSocAC
        let miles = ev.map { $0.evRange.range.units.convert($0.evRange.range.length, to: .miles) } ?? 0
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .lastTextBaseline) {
                Text("\(Int(pct))").font(.system(size: 80, weight: .thin))
                + Text("%").font(.system(size: 30, weight: .light)).foregroundColor(Theme.secondary)
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(Int(miles)) mi").font(.system(size: 22))
                    if let limit { Text("limit \(Int(limit))%").font(.footnote).foregroundStyle(Theme.secondary) }
                }
            }
            LevelBar(value: pct / 100, limit: limit.map { $0 / 100 }, height: 8)
        }
    }

    private var chargeButton: some View {
        let charging = ev?.charging == true
        let busy = store.pending == .chargeStart || store.pending == .chargeStop
        return Button {
            Task { charging ? await store.stopCharge() : await store.startCharge() }
        } label: {
            HStack {
                if busy { ProgressView().tint(.white) }
                Text(charging ? "Stop charging" : "Start charging").font(.system(size: 17, weight: .semibold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .background(charging ? Theme.card : Theme.cardHighlight, in: Capsule())
            .foregroundStyle(charging ? .white : Theme.accent)
        }
        .buttonStyle(PressScale())
        .disabled(busy)
    }

    private var offPeakText: String {
        guard let s = ev?.chargingSchedule, s.offPeakEnabled else { return "Off" }
        return "\(s.offPeakWindow.start.localizedString) – \(s.offPeakWindow.end.localizedString)"
    }
}

struct SettingRow: View {
    let title: String
    let value: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(.white)
                Spacer()
                Text(value).foregroundStyle(Theme.secondary)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color(white: 0.35))
            }
            .font(.system(size: 16))
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// "This week": efficiency, energy, cost, and where the energy went. Built from trip summaries.
struct WeeklyEnergy: View {
    @Environment(VehicleStore.self) private var store

    var body: some View {
        let week = store.trips.filter { $0.startDate > .now.addingTimeInterval(-7 * 86_400) }
        let kwh = Double(week.reduce(0) { $0 + $1.totalEnergyUsed }) / 1000
        let miles = week.reduce(0.0) { $0 + $1.distance.units.convert($1.distance.length, to: .miles) }
        let parts: [(String, Double, Color)] = [
            ("Driving", Double(week.reduce(0) { $0 + $1.drivetrainEnergy }), Theme.accent),
            ("Climate", Double(week.reduce(0) { $0 + $1.climateEnergy }), Theme.warm),
            ("Accessories", Double(week.reduce(0) { $0 + $1.accessoriesEnergy }), Theme.cool),
            ("Battery care", Double(week.reduce(0) { $0 + $1.batteryCareEnergy }), Color(white: 0.4)),
        ]
        let total = max(parts.reduce(0) { $0 + $1.1 }, 1)

        Tile {
            VStack(alignment: .leading, spacing: 16) {
                Caption("This week")
                if week.isEmpty {
                    Text("No trips in the last 7 days.").foregroundStyle(Theme.secondary)
                } else {
                    HStack {
                        stat(kwh > 0 ? (miles / kwh).formatted(.number.precision(.fractionLength(1))) : "—", "mi / kWh")
                        Spacer()
                        stat(Int(kwh).formatted(), "kWh used")
                        Spacer()
                        stat((kwh * store.settings.pricePerKWh).formatted(.currency(code: "USD").precision(.fractionLength(0))), "est. cost")
                    }
                    GeometryReader { geo in
                        HStack(spacing: 2) {
                            ForEach(parts, id: \.0) { part in
                                Capsule().fill(part.2).frame(width: max(geo.size.width * part.1 / total - 2, 0))
                            }
                        }
                    }
                    .frame(height: 6)
                    LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading),
                                        GridItem(.flexible(), alignment: .leading)], spacing: 8) {
                        ForEach(parts, id: \.0) { part in
                            HStack(spacing: 6) {
                                Circle().fill(part.2).frame(width: 7, height: 7)
                                Text(part.0)
                                Text("\(Int((part.1 / total * 100).rounded()))%").foregroundStyle(.white)
                            }
                        }
                    }
                    .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                }
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 26, weight: .light))
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
    }
}

struct LimitsSheet: View {
    @Environment(VehicleStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var ac: Int
    @State var dc: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Charge limits").font(.title3.weight(.semibold))
            limitRow("Home (AC)", value: $ac)
            limitRow("Fast charge (DC)", value: $dc)
            Spacer()
            Button {
                Task { await store.setLimits(ac: ac, dc: dc); dismiss() }
            } label: {
                Group {
                    if store.pending == .limits { ProgressView() } else { Text("Save") }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .presentationBackground(Theme.card)
    }

    private func limitRow(_ title: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text(title); Spacer(); Text("\(value.wrappedValue)%").monospacedDigit().foregroundStyle(Theme.accent) }
            Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0) }),
                   in: 50...100, step: 10)
        }
    }
}

struct ScheduleSheet: View {
    @Environment(VehicleStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var start: Date
    @State private var end: Date

    init(window: ChargingSchedule.OffPeakWindow?) {
        let today = Date.now
        _start = State(initialValue: (window?.start ?? TimeOfDay(hour: 23, minute: 0)).date(on: today) ?? today)
        _end = State(initialValue: (window?.end ?? TimeOfDay(hour: 6, minute: 0)).date(on: today) ?? today)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Off-peak charging").font(.title3.weight(.semibold))
            Text("When plugged in at home, the car waits for this window to charge.")
                .font(.subheadline).foregroundStyle(Theme.secondary)
            DatePicker("Starts", selection: $start, displayedComponents: .hourAndMinute)
            DatePicker("Ends", selection: $end, displayedComponents: .hourAndMinute)
            Spacer()
            Button {
                let cal = Calendar.current
                let s = TimeOfDay(hour: cal.component(.hour, from: start), minute: cal.component(.minute, from: start))
                let e = TimeOfDay(hour: cal.component(.hour, from: end), minute: cal.component(.minute, from: end))
                Task { await store.setOffPeak(start: s, end: e); dismiss() }
            } label: {
                Group {
                    if store.pending == .schedule { ProgressView() } else { Text("Save") }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .presentationBackground(Theme.card)
    }
}

/// While charging: power, time left, and when it'll be done.
struct ChargingStats: View {
    let ev: VehicleStatus.EVStatus

    var body: some View {
        let seconds = Double(ev.chargeTime.components.seconds)
        HStack(spacing: 0) {
            stat(ev.chargeSpeed > 0 ? ev.chargeSpeed.formatted(.number.precision(.fractionLength(1))) : "—",
                 unit: "kW", label: "Charging rate")
            divider
            stat(seconds > 0 ? Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow)) : "—",
                 unit: nil, label: "Time left")
            divider
            stat(seconds > 0 ? Date.now.addingTimeInterval(seconds).formatted(date: .omitted, time: .shortened) : "—",
                 unit: nil, label: "Done at")
        }
        .padding(.vertical, 16)
        .background(Theme.cardHighlight.opacity(0.55), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var divider: some View {
        Rectangle().fill(Theme.hairline).frame(width: 1, height: 34)
    }

    private func stat(_ value: String, unit: String?, label: String) -> some View {
        VStack(spacing: 4) {
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 22, weight: .light)).monospacedDigit()
                if let unit { Text(unit).font(.system(size: 13)).foregroundStyle(Theme.secondary) }
            }
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
