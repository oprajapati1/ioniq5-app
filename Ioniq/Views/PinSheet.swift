import SwiftUI

/// Re-enter the Bluelink PIN. Saving sends nothing to the car; the next command uses it.
struct PinSheet: View {
    @Environment(VehicleStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var saving = false
    @FocusState private var focused: Bool
    var rejected: Bool = PinGuard.isRejected

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(rejected ? Theme.warm : Theme.accent)
                .padding(.top, 28)
            Text(rejected ? "Re-enter your PIN" : "Bluelink PIN")
                .font(.system(size: 22, weight: .semibold))
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            HStack(spacing: 14) {
                ForEach(0..<4, id: \.self) { i in
                    Circle()
                        .fill(i < pin.count ? Color.white : Color.white.opacity(0.12))
                        .frame(width: 14, height: 14)
                }
            }
            .padding(.vertical, 8)
            .overlay {
                TextField("", text: $pin)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .focused($focused)
                    .opacity(0.01)
                    .onChange(of: pin) { _, new in pin = String(new.filter(\.isNumber).prefix(4)) }
            }
            .onTapGesture { focused = true }

            Button {
                saving = true
                Task {
                    await store.updatePin(pin)
                    saving = false
                    dismiss()
                }
            } label: {
                Text(saving ? "Saving…" : "Save PIN")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(pin.count == 4 ? Theme.accent : Theme.card, in: .capsule)
                    .foregroundStyle(pin.count == 4 ? .black : Theme.secondary)
            }
            .disabled(pin.count != 4 || saving)
            .padding(.horizontal, 24)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .background(Theme.background)
        .presentationDetents([.height(430)])
        .presentationDragIndicator(.visible)
        .onAppear { focused = true }
    }

    private var message: String {
        guard rejected else {
            return "The 4-digit PIN you use in the MyHyundai app. Saving it doesn't contact the car."
        }
        var text = "Hyundai said the saved PIN is wrong, so commands are paused. Nothing will be sent until you save it again."
        if let until = PinGuard.lockedUntil {
            text += " Your PIN is locked until \(until.formatted(date: .omitted, time: .shortened)); after that, try a command once."
        }
        return text
    }
}
