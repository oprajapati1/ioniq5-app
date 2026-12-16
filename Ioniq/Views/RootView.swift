import SwiftUI

enum AppTab: String, CaseIterable {
    case car = "Car", climate = "Climate", charge = "Charge", map = "Map"

    var icon: String {
        switch self {
        case .car: "car.fill"
        case .climate: "wind"
        case .charge: "bolt.fill"
        case .map: "map.fill"
        }
    }
}

struct RootView: View {
    @Environment(VehicleStore.self) private var store
    @State private var tab: AppTab = .car

    var body: some View {
        @Bindable var store = store
        ZStack(alignment: .bottom) {
            Theme.background.ignoresSafeArea()

            Group {
                switch tab {
                case .car: CarView()
                case .climate: ClimateView()
                case .charge: ChargeView()
                case .map: MapTabView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaPadding(.bottom, 96)

            if let command = store.command {
                CommandBanner(progress: command)
                    .padding(.bottom, 92)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(command.id)
            }

            TabBar(selection: $tab)
                .padding(.horizontal, 20)
                .padding(.bottom, 4)
        }
        .animation(.snappy(duration: 0.3), value: store.command)
        .alert("Something went wrong", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .sheet(isPresented: Binding(
            get: { store.showPinSheet },
            set: { store.showPinSheet = $0 }
        )) { PinSheet() }
    }
}

/// Floating pill tab bar: icon on top, small label below, selected tab sits in a darker capsule.
struct TabBar: View {
    @Binding var selection: AppTab
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                let selected = tab == selection
                Button {
                    withAnimation(.snappy(duration: 0.25)) { selection = tab }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 22, weight: .medium))
                            .frame(height: 26)
                        Text(tab.rawValue)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(selected ? Theme.accent : .white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background {
                        if selected {
                            Capsule().fill(Theme.background)
                                .matchedGeometryEffect(id: "pill", in: pill)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: selected)
            }
        }
        .padding(6)
        .background(Color(red: 0.13, green: 0.15, blue: 0.18), in: Capsule())
        .overlay(Capsule().stroke(Theme.hairline))
    }
}

/// "Sending to car…" → "Waiting for car…" → "Locked · confirmed", floating above the tab bar.
struct CommandBanner: View {
    let progress: CommandProgress

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            HStack(spacing: 8) {
                icon(at: context.date)
                Text(progress.title(at: context.date))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .contentTransition(.opacity)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule().fill(Theme.card))
            .overlay(Capsule().strokeBorder(Theme.hairline))
            .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
            .animation(.snappy, value: progress.phase)
        }
    }

    @ViewBuilder private func icon(at now: Date) -> some View {
        Group {
            if progress.isLost(at: now) {
                Image(systemName: "clock").foregroundStyle(Theme.warm)
            } else {
                switch progress.phase {
                case .sending, .waiting:
                    Image(systemName: progress.command.symbol).foregroundStyle(Theme.accent)
                        .symbolEffect(.pulse, isActive: true)
                case .confirmed, .accepted:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                case .unconfirmed:
                    Image(systemName: "clock").foregroundStyle(Theme.warm)
                case .failed:
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warm)
                }
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .contentTransition(.symbolEffect(.replace))
    }
}
