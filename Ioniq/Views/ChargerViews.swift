import SwiftUI
import MapKit

extension ChargerStation.Availability {
    var tint: Color {
        switch self {
        case .free: Theme.accent
        case .busy: Theme.warm
        case .down: Color(red: 0.95, green: 0.42, blue: 0.42)
        case .closed: Color(white: 0.4)
        case .unknown: Color(white: 0.85)
        }
    }

    /// "3 of 4 free", "All in use", …
    var label: String {
        switch self {
        case .free(let n, let total): "\(n) of \(total) free"
        case .busy: "All in use"
        case .down: "Out of service"
        case .closed: "Temporarily closed"
        case .unknown: "No live data"
        }
    }
}

/// Map pin: "⚡︎ 350", colored by live availability.
struct ChargerPin: View {
    let station: ChargerStation
    let usable: Set<PlugType>
    var selected = false

    var body: some View {
        let availability = station.availability()
        let live = availability != .unknown
        HStack(spacing: 2) {
            Image(systemName: "bolt.fill").font(.system(size: 8, weight: .bold))
            Text(station.maxKW(for: usable).map { "\(Int($0))" } ?? "–")
                .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
        }
        .foregroundStyle(live ? .black : .white)
        .padding(.horizontal, 6)
        .frame(height: 20)
        .background(live ? availability.tint : Color(white: 0.2), in: Capsule())
        .overlay(Capsule().stroke(selected ? .white : .black.opacity(0.35), lineWidth: selected ? 1.5 : 0.5))
        .scaleEffect(selected ? 1.3 : 1)
        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
        .animation(.snappy(duration: 0.2), value: selected)
    }
}

/// One quiet row above the list: speed · free now · networks.
struct ChargerFilterBar: View {
    @Bindable var chargers: ChargerStore

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("Speed", selection: $chargers.filter.speed) {
                    ForEach(ChargerFilter.Speed.allCases) { Text($0.label).tag($0) }
                }
            } label: { chip(chargers.filter.speed.label, icon: "bolt.fill", on: chargers.filter.speed != .any) }

            if chargers.hasLiveKey {
                Button { chargers.filter.freeNow.toggle() } label: {
                    chip("Free", icon: "checkmark.circle.fill", on: chargers.filter.freeNow)
                }
                .buttonStyle(.plain)
            }

            Menu {
                Button("All networks") { chargers.filter.hiddenNetworks = [] }
                Divider()
                ForEach(chargers.networks, id: \.self) { network in
                    Toggle(network, isOn: Binding(
                        get: { !chargers.filter.hiddenNetworks.contains(network) },
                        set: { on in
                            if on { chargers.filter.hiddenNetworks.remove(network) }
                            else { chargers.filter.hiddenNetworks.insert(network) }
                        }))
                }
            } label: {
                chip(chargers.filter.hiddenNetworks.isEmpty ? "Networks" : "Networks (\(chargers.networks.count - chargers.filter.hiddenNetworks.count))",
                     icon: "line.3.horizontal.decrease", on: !chargers.filter.hiddenNetworks.isEmpty)
            }

            Spacer(minLength: 0)
            if chargers.isLoading {
                ProgressView().controlSize(.mini).tint(Theme.secondary)
            }
        }
        .sensoryFeedback(.selection, trigger: chargers.filter)
    }

    private func chip(_ title: String, icon: String, on: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold))
            Text(title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(on ? Theme.accent : Color(white: 0.75))
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(on ? Theme.accent.opacity(0.12) : Color(white: 1, opacity: 0.06), in: Capsule())
        .overlay(Capsule().stroke(on ? Theme.accent.opacity(0.35) : Theme.hairline))
    }
}

/// Under the map: "Car" (where it's parked, recent trips) or "Chargers" (the list).
struct MapModeSwitch: View {
    @Binding var chargers: Bool
    @Namespace private var glide

    var body: some View {
        HStack(spacing: 4) {
            segment("Car", icon: "car.fill", on: !chargers) { chargers = false }
            segment("Chargers", icon: "bolt.fill", on: chargers) { chargers = true }
        }
        .padding(4)
        .background(Theme.card, in: Capsule())
        .overlay(Capsule().stroke(Theme.hairline))
        .sensoryFeedback(.selection, trigger: chargers)
    }

    private func segment(_ title: String, icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy(duration: 0.25)) { action() } } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(title).font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(on ? .black : Color(white: 0.7))
            .frame(maxWidth: .infinity).frame(height: 34)
            .background {
                if on { Capsule().fill(Theme.accent).matchedGeometryEffect(id: "pill", in: glide) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Every charger in the map's view, best first. Moves with the map.
struct ChargerList: View {
    @Bindable var chargers: ChargerStore
    let stations: [ChargerStation]
    let usable: Set<PlugType>
    let from: CLLocationCoordinate2D?
    @Binding var showAll: Bool

    private static let collapsed = 6

    var body: some View {
        let shown = showAll ? stations : Array(stations.prefix(Self.collapsed))
        VStack(spacing: 0) {
            HStack {
                Caption(stations.count == 1 ? "1 charger in view" : "\(stations.count) chargers in view")
                    .contentTransition(.numericText())
                Spacer()
                Menu {
                    Picker("Sort by", selection: $chargers.sort) {
                        ForEach(ChargerSort.allCases) { Text($0.label).tag($0) }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(chargers.sort.label)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.accent)
                }
            }
            .padding(.bottom, 4)

            if stations.isEmpty {
                Text(chargers.isLoading ? "Finding chargers…" : "No chargers here. Zoom out or loosen the filters.")
                    .font(.system(size: 14)).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14)
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, station in
                ChargerRow(station: station, usable: usable, from: from,
                           best: index == 0 && chargers.sort == .best && stations.count > 1,
                           selected: station.id == chargers.selectedID)
                    .id(station.id)
                    .onTapGesture {
                        withAnimation(.snappy) {
                            chargers.selectedID = chargers.selectedID == station.id ? nil : station.id
                        }
                    }
                if station.id != shown.last?.id { Divider().overlay(Theme.hairline) }
            }
            if stations.count > Self.collapsed {
                Button(showAll ? "Show less" : "Show all \(stations.count)") { withAnimation { showAll.toggle() } }
                    .font(.system(size: 15)).padding(.top, 12)
            }
        }
        .animation(.snappy, value: stations.map(\.id))
    }
}

/// One charger: name, network, distance, live stalls, plugs, price, Go.
struct ChargerRow: View {
    let station: ChargerStation
    let usable: Set<PlugType>
    let from: CLLocationCoordinate2D?
    var best = false
    var selected = false

    var body: some View {
        let availability = station.availability()
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(availability.tint).frame(width: 8, height: 8)
                    .opacity(availability == .unknown ? 0.35 : 1)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                Text(station.name).font(.system(size: 16, weight: .medium)).lineLimit(1)
                if best {
                    Text("BEST").font(.system(size: 9.5, weight: .bold)).tracking(0.6)
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 6).padding(.vertical, 2.5)
                        .background(Theme.accent.opacity(0.14), in: Capsule())
                        .fixedSize()
                }
                Spacer(minLength: 6)
                if let distanceText {
                    Text(distanceText).font(.system(size: 15)).monospacedDigit().fixedSize()
                }
            }

            (Text(station.network).foregroundStyle(Theme.secondary)
             + Text("  ·  ").foregroundStyle(Theme.secondary)
             + Text(availability.label).foregroundStyle(availability == .unknown ? Theme.secondary : availability.tint)
             + Text(liveAge).foregroundStyle(Theme.secondary))
                .font(.system(size: 13)).lineLimit(1)
                .padding(.leading, 16)

            HStack(spacing: 6) {
                ForEach(plugs, id: \.self) { plug in
                    Text("\(plug.type.label)\(plug.kw.map { " \(Int($0)) kW" } ?? "") ×\(plug.count)")
                        .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                        .padding(.horizontal, 8).frame(height: 22)
                        .background(Color(white: 1, opacity: 0.07), in: Capsule())
                        .fixedSize()
                }
                Spacer(minLength: 0)
                Button(action: directions) {
                    Label("Go", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12).frame(height: 28)
                        .background(Theme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 16)

            if let pricing = station.pricing {
                Text(pricing).font(.system(size: 12)).foregroundStyle(Color(white: 0.5)).lineLimit(1)
                    .padding(.leading, 16)
            }
        }
        .padding(.vertical, 13)
        .padding(.horizontal, selected ? 10 : 0)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.accent.opacity(0.09))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.accent.opacity(0.35)))
            }
        }
        .padding(.horizontal, selected ? -10 : 0)
        .contentShape(Rectangle())
    }

    /// Fast plugs your car can use (slow ones only if that's all there is).
    private var plugs: [ChargerPlug] {
        let all = station.plugs(for: usable)
        let fast = all.filter(\.type.isFast)
        return fast.isEmpty ? all : fast
    }

    private var liveAge: String {
        guard let live = station.live, station.availability() != .unknown, station.availability() != .closed else { return "" }
        return " · " + Self.ago(live.updatedAt)
    }

    private var distanceText: String? {
        guard let from else { return nil }
        let miles = station.distance(from: from) / 1609.34
        return miles < 10 ? String(format: "%.1f mi", miles) : "\(Int(miles)) mi"
    }

    static func ago(_ date: Date, now: Date = .now) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        return minutes < 1 ? "just now" : "\(minutes) min ago"
    }

    private func directions() {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: station.coordinate))
        item.name = station.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}
