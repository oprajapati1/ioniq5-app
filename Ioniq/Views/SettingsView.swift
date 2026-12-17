import SwiftUI

struct SettingsView: View {
    @Environment(VehicleStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editingPin = false

    var body: some View {
        @Bindable var settings = store.settings
        NavigationStack {
            Form {
                Section("Car") {
                    TextField("Nickname (shown top-left)", text: $settings.nickname)
                    Picker("Lock status", selection: $settings.homeLayout) {
                        ForEach(HomeLayout.allCases) { Text($0.label).tag($0) }
                    }
                }
                Section {
                    Picker("Left-open reminder", selection: $settings.unlockReminderMinutes) {
                        Text("Off").tag(0)
                        ForEach([5, 10, 15, 30], id: \.self) { Text("After \($0) min").tag($0) }
                    }
                    .onChange(of: settings.unlockReminderMinutes) { _, new in
                        if new > 0 { UnlockReminder.requestPermission() }
                    }
                } footer: {
                    Text("If Hyundai's saved status still shows the car unlocked, or a door, the trunk or the hood open, after this long, the app asks the car once to confirm and alerts only if it agrees. At most one check per parking stop, and none while the 12V battery is low. iOS decides exactly when the check runs.")
                }
                Section("Cool down") { PresetEditor(preset: $settings.summer) }
                Section("Warm up") { PresetEditor(preset: $settings.winter) }
                Section {
                    HStack {
                        Text("Electricity price")
                        Spacer()
                        TextField("0.17", value: $settings.pricePerKWh, format: .currency(code: "USD"))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                        Text("/ kWh").foregroundStyle(Theme.secondary)
                    }
                } footer: { Text("Used for the weekly cost estimate on the Charge tab.") }
                Section {
                    plugToggle("CCS chargers", .ccs, settings: settings)
                    plugToggle("Tesla Superchargers (NACS)", .nacs, settings: settings)
                } header: { Text("Public chargers") } footer: {
                    Text("Which chargers the Map tab shows. 2025 and newer IONIQ 5s have the Tesla plug and come with a CCS adapter; older ones use a NACS adapter at Superchargers.")
                }
                if !store.isDemo {
                    Section {
                        Button {
                            editingPin = true
                        } label: {
                            HStack {
                                Text("Bluelink PIN").foregroundStyle(.white)
                                Spacer()
                                Text(PinGuard.isRejected ? "Needs re-entry" : "••••")
                                    .foregroundStyle(PinGuard.isRejected ? Theme.warm : Theme.secondary)
                            }
                        }
                    } footer: {
                        Text("Hyundai checks the PIN only when you send a command, and locks it after a few wrong tries.")
                    }
                }
                Section {
                    Button(store.isDemo ? "Leave demo mode" : "Sign out", role: .destructive) {
                        store.signOut(); dismiss()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $editingPin) { PinSheet() }
        }
    }
}

private func plugToggle(_ title: String, _ plug: PlugType, settings: AppSettings) -> some View {
    Toggle(title, isOn: Binding(
        get: { settings.chargerPlugs.contains(plug) },
        set: { on in
            if on { settings.chargerPlugs.insert(plug) }
            else if settings.chargerPlugs.count > 1 { settings.chargerPlugs.remove(plug) }   // keep at least one
        }))
}

struct PresetEditor: View {
    @Binding var preset: ClimatePreset

    var body: some View {
        Stepper("Temperature  \(Int(preset.temperatureF))°", value: $preset.temperatureF, in: 62...82)
        Stepper("Run for  \(preset.minutes) min", value: $preset.minutes, in: 5...30, step: 5)
        Toggle("Front defrost", isOn: $preset.frontDefrost)
        Toggle("Rear defrost", isOn: $preset.rearDefrost)
        Picker("Driver seat heat", selection: $preset.driverSeatHeat) { levels }
        Picker("Passenger seat heat", selection: $preset.passengerSeatHeat) { levels }
    }

    @ViewBuilder private var levels: some View {
        Text("Off").tag(0); Text("Low").tag(1); Text("Medium").tag(2); Text("High").tag(3)
    }
}
