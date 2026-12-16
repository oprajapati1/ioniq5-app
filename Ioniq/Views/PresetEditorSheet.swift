import SwiftUI

/// Opened by pressing and holding a preset. Edit it, then Save or Save & start.
struct PresetEditorSheet: View {
    let title: String
    let icon: String
    let tint: Color
    @Binding var preset: ClimatePreset
    let onStart: (ClimatePreset) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: ClimatePreset

    init(title: String, icon: String, tint: Color, preset: Binding<ClimatePreset>,
         onStart: @escaping (ClimatePreset) -> Void) {
        self.title = title
        self.icon = icon
        self.tint = tint
        _preset = preset
        self.onStart = onStart
        _draft = State(initialValue: preset.wrappedValue)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(tint)
                Text(title).font(.system(size: 17, weight: .semibold))
                Spacer()
            }
            .padding(.top, 26)

            // temperature
            HStack {
                round("minus") { draft.temperatureF = max(62, draft.temperatureF - 1) }
                Spacer()
                Text("\(Int(draft.temperatureF))°")
                    .font(.system(size: 64, weight: .thin))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: draft.temperatureF))
                    .animation(.snappy, value: draft.temperatureF)
                Spacer()
                round("plus") { draft.temperatureF = min(82, draft.temperatureF + 1) }
            }
            .padding(.top, 18)

            // duration
            Picker("Run for", selection: $draft.minutes) {
                ForEach([5, 10, 15, 20, 30], id: \.self) { Text("\($0) min").tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.top, 18)

            // extras
            VStack(spacing: 0) {
                toggleRow("Front defrost", isOn: $draft.frontDefrost)
                Divider().overlay(Theme.hairline)
                toggleRow("Rear defrost", isOn: $draft.rearDefrost)
                Divider().overlay(Theme.hairline)
                seatRow("Driver seat", level: $draft.driverSeatHeat)
                Divider().overlay(Theme.hairline)
                seatRow("Passenger seat", level: $draft.passengerSeatHeat)
            }
            .padding(.horizontal, 16)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.top, 18)

            Spacer(minLength: 16)

            HStack(spacing: 10) {
                Button {
                    preset = draft
                    dismiss()
                } label: {
                    Text("Save").frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(Theme.background, in: Capsule())
                }
                Button {
                    preset = draft
                    onStart(draft)
                    dismiss()
                } label: {
                    Text("Save & start").frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(Theme.accent, in: Capsule())
                        .foregroundStyle(.black)
                }
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 20)
        .presentationDetents([.height(480)])
        .presentationCornerRadius(32)
        .presentationBackground(Theme.card)
    }

    private func round(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium))
                .frame(width: 48, height: 48).background(Theme.background, in: Circle())
        }
        .foregroundStyle(.white)
        .sensoryFeedback(.selection, trigger: draft.temperatureF)
    }

    private func toggleRow(_ label: String, isOn: Binding<Bool>) -> some View {
        Toggle(label, isOn: isOn).tint(Theme.accent)
            .font(.system(size: 15)).padding(.vertical, 9)
    }

    private func seatRow(_ label: String, level: Binding<Int>) -> some View {
        HStack {
            Text(label).font(.system(size: 15))
            Spacer()
            Picker(label, selection: level) {
                Text("Off").tag(0); Text("1").tag(1); Text("2").tag(2); Text("3").tag(3)
            }
            .pickerStyle(.segmented)
            .frame(width: 170)
        }
        .padding(.vertical, 9)
    }
}

/// Tap to run, press and hold to edit. Used for presets on Car and Climate.
/// Tracks the press itself so a hold never also counts as a tap.
struct HoldToEdit: ViewModifier {
    let onTap: () -> Void
    let onHold: () -> Void
    @State private var pressed = false
    @State private var didHold = false
    @State private var timer: Task<Void, Never>?
    @State private var holds = 0

    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.18), value: pressed)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard !pressed else {
                            // finger slid off: cancel
                            if abs(value.translation.width) > 30 || abs(value.translation.height) > 30 {
                                timer?.cancel()
                                pressed = false
                            }
                            return
                        }
                        pressed = true
                        didHold = false
                        timer = Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(450))
                            guard !Task.isCancelled, pressed else { return }
                            didHold = true
                            pressed = false
                            holds += 1
                            onHold()
                        }
                    }
                    .onEnded { value in
                        timer?.cancel()
                        let wasPressed = pressed
                        pressed = false
                        if wasPressed && !didHold
                            && abs(value.translation.width) < 30 && abs(value.translation.height) < 30 {
                            onTap()
                        }
                        didHold = false
                    }
            )
            .sensoryFeedback(.impact(weight: .medium), trigger: holds)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap() }
            .accessibilityAction(named: "Edit") { onHold() }
    }
}

extension View {
    func holdToEdit(onTap: @escaping () -> Void, onHold: @escaping () -> Void) -> some View {
        modifier(HoldToEdit(onTap: onTap, onHold: onHold))
    }
}
