import SwiftUI

struct LoginView: View {
    @Environment(VehicleStore.self) private var store
    @State private var email = ""
    @State private var password = ""
    @State private var pin = ""

    private var canSubmit: Bool { !email.isEmpty && !password.isEmpty && pin.count == 4 && !store.isLoading }

    var body: some View {
        @Bindable var store = store
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Spacer()
                Text("IONIQ 5").font(.system(size: 40, weight: .semibold))
                Text("Sign in with your Hyundai Bluelink account.")
                    .foregroundStyle(Theme.secondary).padding(.bottom, 18)

                field { TextField("Email", text: $email).textContentType(.username).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled() }
                field { SecureField("Password", text: $password).textContentType(.password) }
                field { SecureField("Bluelink PIN", text: $pin).keyboardType(.numberPad)
                        .onChange(of: pin) { _, new in pin = String(new.filter(\.isNumber).prefix(4)) } }

                Button {
                    Task { await store.signIn(email: email, password: password, pin: pin) }
                } label: {
                    Group {
                        if store.isLoading { ProgressView().tint(.black) } else { Text("Sign in") }
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(canSubmit ? Theme.accent : Theme.card, in: Capsule())
                    .foregroundStyle(canSubmit ? .black : Theme.secondary)
                }
                .disabled(!canSubmit)
                .padding(.top, 8)

                Button("Try demo mode") { Task { await store.startDemo() } }
                    .frame(maxWidth: .infinity).padding(.top, 4)
                    .foregroundStyle(Theme.secondary)

                Spacer()
                Text("Your login is stored only in this iPhone's Keychain and sent only to Hyundai.")
                    .font(.footnote).foregroundStyle(Theme.secondary)
            }
            .padding(24)
        }
        .alert("Couldn't sign in", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.errorMessage ?? "") }
    }

    private func field<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
