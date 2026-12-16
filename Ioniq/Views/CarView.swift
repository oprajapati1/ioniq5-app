import SwiftUI
import BetterBlueKit

struct CarView: View {
    @Environment(VehicleStore.self) private var store
    @State private var showSettings = false
    @State private var showStatusInfo = false
    @State private var editingPreset: ClimateView.EditTarget?

    private var status: VehicleStatus? { store.status }
    private var ev: VehicleStatus.EVStatus? { status?.evStatus }
    private var locked: Bool { status?.lockStatus != .unlocked }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                switch store.settings.homeLayout {
                case .classic:
                    lockRow.padding(.top, 22)
                    StatusLine(showInfo: $showStatusInfo).padding(.top, 14)
                case .centered:
                    centeredLock.padding(.top, 24)
                case .underTitle:
                    EmptyView()
                }
                odometerRow.padding(.top, store.settings.homeLayout == .underTitle ? 30 : 26)
                Spacer(minLength: 12)
                CarImage(openParts: OpenPart.list(status)).padding(.horizontal, 34)
                HealthStrip(status: status) { showStatusInfo = true }.padding(.top, 18)
                    .opacity(status == nil ? 0 : 1)
                Spacer(minLength: 12)
                batteryCard
                actionGrid.padding(.top, 10)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            // Fill exactly one screen: the car takes whatever room is left.
            .containerRelativeFrame(.vertical, alignment: .top)
        }
        .scrollIndicators(.hidden)
        // Pull down: wakes the car at most once per 15 min (same limit as the ⓘ button),
        // otherwise just re-reads Hyundai's saved status.
        .refreshable { await store.pullToRefresh() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(item: $editingPreset) { target in
            @Bindable var settings = store.settings
            if target == .cool {
                PresetEditorSheet(title: "Cool down", icon: "snowflake", tint: Theme.cool,
                                  preset: $settings.summer) { p in Task { await store.startClimate(p) } }
            } else {
                PresetEditorSheet(title: "Warm up", icon: "flame.fill", tint: Theme.warm,
                                  preset: $settings.winter) { p in Task { await store.startClimate(p) } }
            }
        }
        .sheet(isPresented: $showStatusInfo) { StatusInfoSheet().presentationDetents([.height((TwelveVolt.history.count >= 2 ? 540 : 450) + (TwelveVolt.isLow(store.status) ? 50 : 0))]) }
    }

    // "P45        IONIQ 5        ⚙︎"
    private var header: some View {
        ZStack {
            VStack(spacing: 3) {
                Text(store.vehicle?.model ?? "IONIQ 5")
                    .font(.system(size: 18, weight: .semibold))
                    .tracking(0.2)
                if store.settings.homeLayout == .underTitle { titleStatus }
            }
            HStack {
                Text(store.isDemo ? "Demo" : store.settings.nickname)
                    .font(.system(size: store.isDemo ? 13 : 18, weight: .semibold))
                    .foregroundStyle(store.isDemo ? Theme.warm : .white)
                Spacer()
                Button { showSettings = true } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 17, weight: .regular))
                        .frame(width: 36, height: 36, alignment: .trailing)
                }
                .foregroundStyle(.white)
            }
        }
        .padding(.top, 0)
    }

    /// Under-title style: "🔒 Locked · 6:00 PM" in small type below the car name.
    private var titleStatus: some View {
        Button { showStatusInfo = true } label: {
            HStack(spacing: 5) {
                Image(systemName: locked ? "lock.fill" : "lock.open.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(locked ? Theme.accent : Theme.warm)
                    .contentTransition(.symbolEffect(.replace))
                Text(lockText).foregroundStyle(.white)
                if store.awaitingCarReport {
                    Text("· Updating…")
                } else if let note = store.statusNote {
                    Text("· \(note)").foregroundStyle(Theme.warm)
                } else if let time = store.statusDate {
                    Text("· \(StatusLine.label(time))")
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(Theme.secondary)
            .lineLimit(1)
        }
        .buttonStyle(.plain)
        .animation(.snappy, value: lockText)
    }

    /// Centered style: lock state and status line stacked on the center axis.
    private var centeredLock: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: locked ? "lock.fill" : "lock.open.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(locked ? Theme.accent : Theme.warm)
                    .contentTransition(.symbolEffect(.replace))
                Text(lockText).font(.system(size: 20))
                    .contentTransition(.opacity)
                if let doors = status?.doorOpen, doors.anyOpen {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12)).foregroundStyle(Theme.warm)
                }
            }
            StatusLine(showInfo: $showStatusInfo, centered: true)
        }
        .frame(maxWidth: .infinity)
        .animation(.snappy, value: lockText)
    }

    private var lockRow: some View {
        HStack(spacing: 10) {
            Image(systemName: locked ? "lock.fill" : "lock.open.fill")
                .font(.system(size: 17))
                .foregroundStyle(locked ? Theme.accent : Theme.warm)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 20)
            Text(lockText)
                .font(.system(size: 21, weight: .regular))
                .contentTransition(.opacity)
            if let doors = status?.doorOpen, doors.anyOpen {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12)).foregroundStyle(Theme.warm)
            }
            Spacer()
        }
        .animation(.snappy, value: lockText)
    }

    private var lockText: String {
        switch store.pending {
        case .lock: "Locking…"
        case .unlock: "Unlocking…"
        default: locked ? "Locked" : "Unlocked"
        }
    }

    // fan · odometer · bolt, like the screenshot
    private var odometerRow: some View {
        let climateOn = status?.climateStatus.airControlOn == true
        let charging = ev?.charging == true
        return HStack {
            Image(systemName: "fan.fill")
                .font(.system(size: 19))
                .foregroundStyle(climateOn ? Theme.accent : Color(white: 0.32))
                .symbolEffect(.rotate, isActive: climateOn)
            Spacer()
            VStack(spacing: 3) {
                Text(odometerText).font(.system(size: 17, weight: .regular)).monospacedDigit()
                Text("Odometer").font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Image(systemName: "bolt.fill")
                .font(.system(size: 19))
                .foregroundStyle(charging ? Theme.accent : Color(white: 0.32))
                .symbolEffect(.pulse, isActive: charging)
        }
        .padding(.horizontal, 44)
    }

    private var odometerText: String {
        guard let odo = status?.odometer ?? store.vehicle?.odometer else { return "—" }
        let miles = odo.units.convert(odo.length, to: .miles)
        return "\(Int(miles).formatted()) mi"
    }

    private var batteryCard: some View {
        let pct = ev?.evRange.percentage ?? 0
        let range = ev.map { $0.evRange.range.units.convert($0.evRange.range.length, to: .miles) } ?? 0
        return Tile {
            VStack(spacing: 18) {
                HStack(alignment: .lastTextBaseline) {
                    Text("\(Int(pct))%")
                        .font(.system(size: 40, weight: .light))
                        .contentTransition(.numericText())
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("\(Int(range)) mi").font(.system(size: 20, weight: .regular))
                        Text("Estimated range").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                }
                LevelBar(value: pct / 100, height: 4)
            }
            .padding(.vertical, 2)
        }
    }

    private var actionGrid: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                ActionTile(icon: "lock.fill", title: "Lock", subtitle: "Lock doors",
                           tint: Theme.accent, active: locked, busy: store.pending == .lock) {
                    Task { await store.lock() }
                }
                ActionTile(icon: "lock.open.fill", title: "Unlock", subtitle: "Unlock doors",
                           tint: Theme.warm, active: !locked, busy: store.pending == .unlock) {
                    Task { await store.unlock() }
                }
            }
            GridRow {
                presetTile(store.settings.summer, title: "Cool down", icon: "snowflake", tint: Theme.cool)
                presetTile(store.settings.winter, title: "Warm up", icon: "flame.fill", tint: Theme.warm)
            }
        }
    }

    private func presetTile(_ preset: ClimatePreset, title: String, icon: String, tint: Color) -> some View {
        let target: ClimateView.EditTarget = preset == store.settings.summer ? .cool : .warm
        return ActionTileLabel(icon: icon, title: title,
                               subtitle: "\(Int(preset.temperatureF))° · \(preset.minutes) min",
                               tint: tint, busy: store.pending == .climateStart)
            .holdToEdit(onTap: { Task { await store.startClimate(preset) } },
                        onHold: { editingPreset = target })
    }
}

/// One button in the 2×2 grid.
struct ActionTile: View {
    let icon: String
    let title: String
    let subtitle: String
    let tint: Color
    var active = false
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ActionTileLabel(icon: icon, title: title, subtitle: subtitle, tint: tint, active: active, busy: busy)
        }
        .buttonStyle(PressScale())
        .disabled(busy)
    }
}

struct ActionTileLabel: View {
    let icon: String
    let title: String
    let subtitle: String
    let tint: Color
    var active = false
    var busy = false

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if busy { ProgressView().tint(tint) } else {
                    Image(systemName: icon).font(.system(size: 17)).foregroundStyle(tint)
                }
            }
            .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(active ? tint.opacity(0.35) : .clear, lineWidth: 1)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: busy)
    }
}

struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// "● Last status 18:00 · Climate off        ⓘ"
struct StatusLine: View {
    @Environment(VehicleStore.self) private var store
    @Binding var showInfo: Bool
    var centered = false

    var body: some View {
        let status = store.status
        let busy = store.isLoading || store.awaitingCarReport
        HStack(spacing: 8) {
            Circle().fill(busy ? Theme.warm : Theme.accent).frame(width: 6, height: 6)
                .symbolEffect(.pulse, isActive: busy)
            if store.awaitingCarReport {
                Text("Waiting for your car…").foregroundStyle(.white)
            } else if let note = store.statusNote {
                Text(note).foregroundStyle(Theme.warm)
                if let time = store.statusDate { Text("· last \(Self.label(time))").foregroundStyle(Theme.secondary) }
            } else {
                Text("Last status").foregroundStyle(.white)
                if let time = store.statusDate { Text(Self.label(time)).foregroundStyle(Theme.secondary) }
            }
            Text("· Climate \(status?.climateStatus.airControlOn == true ? "on" : "off")")
                .foregroundStyle(Theme.secondary)
            if !centered { Spacer() }
            Button { showInfo = true } label: { Image(systemName: "info.circle") }
                .foregroundStyle(Theme.secondary)
        }
        .font(.system(size: 12.5))
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    /// "6:00 PM" today, "Yesterday 6:00 PM", or "Mon 6:00 PM".
    static func label(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        let cal = Calendar.current
        if cal.isDateInToday(date) { return time }
        if cal.isDateInYesterday(date) { return "Yesterday \(time)" }
        return "\(date.formatted(.dateTime.weekday(.abbreviated))) \(time)"
    }
}

/// Explains the cached status and holds the one button that wakes the car.
struct StatusInfoSheet: View {
    @Environment(VehicleStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("About this status").font(.title3.weight(.semibold))
            Text("You're seeing the last status Hyundai saved. Reading it doesn't wake your car, so it can't drain the 12V battery.")
                .foregroundStyle(Theme.secondary)
            CarHealthCard(status: store.status)
            if TwelveVolt.isLow(store.status) {
                Text("The 12V is low, so pull-to-refresh and the left-open check won't wake the car. Use this button only if you need to.")
                    .font(.footnote).foregroundStyle(Theme.warm)
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                Button {
                    dismiss(); Task { await store.refreshFromCar() }
                } label: {
                    Text(store.canRefreshFromCar
                         ? "Refresh from car"
                         : "Available \(store.nextLiveRefreshAllowed.formatted(date: .omitted, time: .shortened))")
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!store.canRefreshFromCar || store.isLoading)
            }
            Text("Wakes the car for a fresh reading. Limited to once every 15 minutes.")
                .font(.footnote).foregroundStyle(Theme.secondary)
        }
        .padding(24)
        .presentationBackground(Theme.card)
    }
}

/// The car in a soft "studio": a faint light pool behind it, a contact shadow
/// under the wheels, and a dim reflection on the floor.
/// Uses the "IONIQ5" image asset when present, otherwise an SF Symbol stand-in.
struct CarImage: View {
    var openParts: [OpenPart] = []

    private var car: Image {
        UIImage(named: "IONIQ5") != nil ? Image("IONIQ5") : Image(systemName: "car.side.fill")
    }

    var body: some View {
        car.resizable().scaledToFit()
            .foregroundStyle(Color(white: 0.8))
            .modifier(StudioGrade())
            .overlay { OpenPartMarkers(parts: openParts) }
            .background(alignment: .bottom) { floor }
            .frame(maxWidth: .infinity, maxHeight: 200)
    }

    /// A lit studio floor: soft white glow, a dark pool under the body,
    /// and a tight dark line where the tires meet the ground.
    private var floor: some View {
        ZStack {
            Ellipse()                                   // lit floor
                .fill(Color(white: 1, opacity: 0.26))
                .frame(height: 40)
                .padding(.horizontal, 0)
                .blur(radius: 16)
                .offset(y: 14)
            Ellipse()                                   // shadow cast by the body
                .fill(.black.opacity(0.7))
                .frame(height: 22)
                .padding(.horizontal, 14)
                .blur(radius: 12)
                .offset(y: 8)
            Capsule()                                   // tire contact
                .fill(.black.opacity(0.95))
                .frame(height: 7)
                .padding(.horizontal, 30)
                .blur(radius: 3.5)
                .offset(y: 1)
        }
    }
}

/// Dims and cools the car render so it sits in the dark UI like a moody studio shot.
struct StudioGrade: ViewModifier {
    func body(content: Content) -> some View {
        content
            .colorMultiply(Color(red: 0.80, green: 0.85, blue: 0.95))
            .saturation(0.8)
            .contrast(1.08)
            .brightness(-0.06)
    }
}

/// Explicit lock control next to the lock state: "🔓 Unlock" when locked, "🔒 Lock" when not.
struct LockButton: View {
    let locked: Bool
    let busy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if busy {
                    ProgressView().controlSize(.mini).tint(.white)
                } else {
                    Image(systemName: locked ? "lock.open.fill" : "lock.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                }
                Text(locked ? "Unlock" : "Lock").font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(locked ? .white : .black)
            .padding(.horizontal, 15)
            .frame(height: 34)
            .background(locked ? Color(white: 1, opacity: 0.1) : Theme.accent, in: Capsule())
            .overlay(Capsule().stroke(Color(white: 1, opacity: locked ? 0.12 : 0), lineWidth: 1))
        }
        .buttonStyle(PressScale())
        .sensoryFeedback(.impact(weight: .medium), trigger: locked)
        .animation(.snappy, value: locked)
    }
}
