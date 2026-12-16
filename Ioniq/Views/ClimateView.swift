import SwiftUI
import BetterBlueKit

struct ClimateView: View {
    @Environment(VehicleStore.self) private var store
    @State private var setup = ClimatePreset(name: "Custom", temperatureF: 72, minutes: 10)
    @State private var editing: EditTarget?

    enum EditTarget: String, Identifiable { case cool, warm; var id: String { rawValue } }

    @State private var tick = 0   // bumps every 20 s so times stay current
    private var now: Date { _ = tick; return .now }

    private var climate: ClimateState? { store.climate(at: now) }
    private var isOn: Bool { climate != nil }
    /// The power button started the run being sent (not a preset chip).
    @State private var powerStarting = false
    private var busy: Bool { store.pending == .climateStop || (powerStarting && store.pending == .climateStart) }
    private func chipBusy(_ mode: ClimateMode) -> Bool { !powerStarting && store.startingClimate == mode }
    private var tint: Color { climate?.mode.tint ?? Theme.accent }

    var body: some View {
        ScrollView {
            content
                .containerRelativeFrame(.vertical, alignment: .top)
        }
        .scrollIndicators(.hidden)
        .background(alignment: .top) { ambient }
        .refreshable { await store.pullToRefresh() }
        .task {
            loadRunning()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                tick += 1
            }
        }
        .onChange(of: store.climateSession) { loadRunning() }
        .sheet(item: $editing) { target in
            @Bindable var settings = store.settings
            switch target {
            case .cool:
                PresetEditorSheet(title: "Cool down", icon: "snowflake", tint: Theme.cool,
                                  preset: $settings.summer) { run($0, mode: .cooling) }
            case .warm:
                PresetEditorSheet(title: "Warm up", icon: "flame.fill", tint: Theme.warm,
                                  preset: $settings.winter) { run($0, mode: .warming) }
            }
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Climate").font(.system(size: 34, weight: .semibold))
                HStack(spacing: 6) {
                    if let climate {
                        Image(systemName: climate.mode.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .symbolEffect(.pulse, options: .repeating)
                        Text(climate.title)
                        if let detail = climate.detail(at: now) {
                            Text("· \(detail)").foregroundStyle(Theme.secondary)
                        }
                    } else {
                        Text("Off").foregroundStyle(Theme.secondary)
                    }
                }
                .font(.system(size: 16)).foregroundStyle(tint)
                .contentTransition(.opacity)
                .animation(.snappy, value: climate)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)

            Spacer()

            temperature

            Menu {
                ForEach([5, 10, 15, 20, 30], id: \.self) { m in
                    Button("\(m) minutes") { setup.minutes = m }
                }
            } label: {
                Text("Runs for \(setup.minutes) min ⌄").font(.system(size: 15)).foregroundStyle(Theme.secondary)
            }
            .padding(.top, 6)

            Spacer()

            powerButton

            Spacer()

            HStack(spacing: 10) {
                PresetChip(title: "Cool down", preset: store.settings.summer, icon: "snowflake", tint: Theme.cool,
                           running: climate?.mode == .cooling, busy: chipBusy(.cooling))
                    .holdToEdit(onTap: { run(store.settings.summer, mode: .cooling) }, onHold: { editing = .cool })
                PresetChip(title: "Warm up", preset: store.settings.winter, icon: "flame.fill", tint: Theme.warm,
                           running: climate?.mode == .warming, busy: chipBusy(.warming))
                    .holdToEdit(onTap: { run(store.settings.winter, mode: .warming) }, onHold: { editing = .warm })
            }
            Text("Tap to start · hold to edit")
                .font(.system(size: 11)).foregroundStyle(Color(white: 0.35))
                .padding(.top, 8)
                .padding(.bottom, 14)

            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    DefrostBlock(title: "Front", icon: "windshield.front.and.heat.waves",
                                 on: $setup.frontDefrost)
                    DefrostBlock(title: "Rear", icon: "windshield.rear.and.heat.waves",
                                 on: $setup.rearDefrost)
                }
                GridRow {
                    SeatBlock(title: "Driver", side: .left, level: $setup.driverSeatHeat)
                    SeatBlock(title: "Passenger", side: .right, level: $setup.passengerSeatHeat)
                }
            }
            .padding(.bottom, 16)
        }
        .padding(.horizontal, 20)
    }

    /// Load a preset into the controls and start climate with it.
    private func run(_ preset: ClimatePreset, mode: ClimateMode? = nil) {
        withAnimation(.snappy) { setup = preset }
        Task { await store.startClimate(preset, mode: mode) }
    }

    /// While a run from this phone is going, the controls show what it's running with.
    private func loadRunning() {
        guard let running = climate?.session?.preset, running != setup else { return }
        withAnimation(.snappy) { setup = running }
    }

    /// A soft orange or blue light from the top of the screen while climate runs.
    private var ambient: some View {
        ZStack {
            if let climate {
                PhaseAnimator([false, true]) { up in
                    Ellipse()
                        .fill(climate.mode.tint.opacity(up ? 0.22 : 0.12))
                        .frame(width: 520, height: 380)
                        .blur(radius: 90)
                        .offset(y: -190)
                } animation: { _ in .easeInOut(duration: 2.6) }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.8), value: climate?.mode)
        .allowsHitTesting(false)
    }

    private var temperature: some View {
        HStack {
            stepButton("chevron.down") { setup.temperatureF = max(62, setup.temperatureF - 1) }
            Spacer()
            Text("\(Int(setup.temperatureF))°")
                .font(.system(size: 80, weight: .thin))
                .foregroundStyle(isOn && climate?.targetF == Int(setup.temperatureF) ? tint : .white)
                .animation(.easeInOut(duration: 0.6), value: tint)
                .monospacedDigit()
                .contentTransition(.numericText(value: setup.temperatureF))
                .animation(.snappy, value: setup.temperatureF)
            Spacer()
            stepButton("chevron.up") { setup.temperatureF = min(82, setup.temperatureF + 1) }
        }
        .padding(.horizontal, 8)
    }

    private func stepButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .medium))
                .frame(width: 56, height: 56)
                .background(Theme.card, in: Circle())
        }
        .foregroundStyle(.white)
        .sensoryFeedback(.selection, trigger: setup.temperatureF)
    }

    private var powerButton: some View {
        Button {
            Task {
                if isOn { await store.stopClimate(); return }
                powerStarting = true
                await store.startClimate(setup)
                powerStarting = false
            }
        } label: {
            ZStack {
                Circle().stroke(isOn ? tint.opacity(0.35) : Color(white: 0.25), lineWidth: 2)
                if isOn { SpinningArc(tint: tint).transition(.opacity) }
                Circle().fill(isOn ? tint.opacity(0.14) : Theme.card).padding(6)
                if busy {
                    ProgressView().tint(tint)
                } else {
                    Image(systemName: "power").font(.system(size: 28, weight: .medium))
                        .foregroundStyle(isOn ? tint : .white)
                }
            }
            .frame(width: 80, height: 80)
            .shadow(color: isOn ? tint.opacity(0.35) : .clear, radius: 18)
            .animation(.easeInOut(duration: 0.6), value: tint)
            .animation(.easeInOut(duration: 0.6), value: isOn)
        }
        .buttonStyle(PressScale())
        .disabled(busy)
        .sensoryFeedback(.impact(weight: .heavy), trigger: isOn)
    }
}

/// Shared look for the four climate blocks: icon · title/status · optional accessory.
private struct ClimateBlock<Icon: View, Accessory: View>: View {
    let title: String
    let status: String
    let active: Bool
    let tint: Color
    @ViewBuilder let icon: Icon
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.85)
                Text(status).font(.system(size: 11.5)).foregroundStyle(active ? tint : Theme.secondary)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
            accessory
        }
        .padding(.horizontal, 13)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(active ? tint.opacity(0.12) : Theme.card,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(active ? tint.opacity(0.3) : Theme.hairline, lineWidth: 1)
        }
        .animation(.snappy(duration: 0.2), value: active)
        .animation(.snappy(duration: 0.2), value: status)
    }
}

/// Front/rear defroster: tap for on/off.
struct DefrostBlock: View {
    let title: String
    let icon: String
    @Binding var on: Bool

    var body: some View {
        Button { on.toggle() } label: {
            ClimateBlock(title: title, status: on ? "On" : "Off", active: on, tint: Theme.warm) {
                Image(systemName: icon)
                    .font(.system(size: 19))
                    .foregroundStyle(on ? Theme.warm : Color(white: 0.55))
                    .symbolEffect(.bounce, value: on)
            } accessory: { EmptyView() }
        }
        .buttonStyle(PressScale())
        .sensoryFeedback(.selection, trigger: on)
    }
}

/// Seat heat: tap cycles Off → Low → Medium → High; the bars fill with the level.
struct SeatBlock: View {
    enum Side { case left, right }
    let title: String
    let side: Side
    @Binding var level: Int

    private let names = ["Off", "Low", "Medium", "High"]

    var body: some View {
        Button { level = (level + 1) % 4 } label: {
            ClimateBlock(title: title, status: names[level], active: level > 0, tint: Theme.warm) {
                Image(systemName: level > 0
                      ? (side == .left ? "carseat.left.and.heat.waves.fill" : "carseat.right.and.heat.waves.fill")
                      : (side == .left ? "carseat.left.fill" : "carseat.right.fill"))
                    .font(.system(size: 19))
                    .foregroundStyle(level > 0 ? Theme.warm : Color(white: 0.55))
                    .contentTransition(.symbolEffect(.replace))
            } accessory: {
                HStack(spacing: 3) {
                    ForEach(1...3, id: \.self) { i in
                        Capsule()
                            .fill(i <= level ? Theme.warm : Color(white: 0.22))
                            .frame(width: 4, height: 7 + CGFloat(i) * 3)
                    }
                }
                .frame(height: 16, alignment: .bottom)
            }
        }
        .buttonStyle(PressScale())
        .sensoryFeedback(.selection, trigger: level)
    }
}

/// "❄︎ Cool down · 68°" — tap runs it, press and hold edits it (see holdToEdit).
struct PresetChip: View {
    let title: String
    let preset: ClimatePreset
    let icon: String
    let tint: Color
    var running = false
    var busy = false

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if busy { ProgressView().controlSize(.small).tint(tint) } else {
                    Image(systemName: icon).font(.system(size: 14)).foregroundStyle(tint)
                        .symbolEffect(.pulse, options: .repeating, isActive: running)
                }
            }
            .frame(width: 18)
            Text(title).font(.system(size: 14, weight: .medium))
            Text("\(Int(preset.temperatureF))°").font(.system(size: 14))
                .foregroundStyle(running ? tint : Theme.secondary)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 13)
        .background(running ? tint.opacity(0.14) : Theme.card, in: Capsule())
        .overlay(Capsule().stroke(running ? tint.opacity(0.45) : Theme.hairline))
        .animation(.snappy, value: running)
    }
}

/// A bright arc that circles the power button while climate runs.
struct SpinningArc: View {
    let tint: Color
    @State private var spin = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.3)
            .stroke(AngularGradient(colors: [tint.opacity(0), tint], center: .center,
                                    startAngle: .degrees(0), endAngle: .degrees(108)),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            .rotationEffect(.degrees(spin ? 360 : 0))
            .animation(.linear(duration: 2.4).repeatForever(autoreverses: false), value: spin)
            .onAppear { spin = true }
    }
}
