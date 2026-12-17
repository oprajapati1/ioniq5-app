import SwiftUI
import MapKit
import BetterBlueKit

struct MapTabView: View {
    @Environment(VehicleStore.self) private var store
    @State private var address: String?
    @State private var camera: MapCameraPosition = .automatic
    @AppStorage("chargers.on") private var showChargers = false
    @State private var chargers = ChargerStore()
    @State private var region: MKCoordinateRegion?
    @State private var showAllChargers = false
    /// Set when a pin is tapped, so the list scrolls to its row (a row tap doesn't scroll).
    @State private var scrollTarget: String?

    private var usable: Set<PlugType> { store.settings.chargerPlugs }
    private var pins: [ChargerStation] {
        guard showChargers, let region else { return [] }
        return chargers.visible(in: region, usable: usable, keepClear: coordinate)
    }

    private var coordinate: CLLocationCoordinate2D? {
        guard let loc = store.status?.location, loc.hasCoordinates else { return nil }
        return CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude)
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Parked").font(.system(size: 34, weight: .semibold))
                        Text(address ?? "Locating…").font(.system(size: 16)).foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Menu {
                        Section("Walk to car with") {
                            Button("Apple Maps", systemImage: "map") { openDirections() }
                            Button("Google Maps", systemImage: "globe.americas") { open(.google) }
                            Button("Waze", systemImage: "car") { open(.waze) }
                        }
                    } label: {
                        Image(systemName: "location.north.fill")
                            .font(.system(size: 20))
                            .frame(width: 48, height: 48)
                            .background(Theme.cardHighlight, in: Circle())
                            .foregroundStyle(Theme.accent)
                    }
                    .disabled(coordinate == nil)
                }
                .padding(.top, 8)

                map.padding(.top, 20)
                MapModeSwitch(chargers: $showChargers).padding(.top, 12)

                if showChargers, let region {
                    let list = chargers.list(in: region, usable: usable, from: coordinate)
                    ChargerFilterBar(chargers: chargers).padding(.top, 14)
                    if let note = chargers.note {
                        Text(note).font(.system(size: 12)).foregroundStyle(Theme.warm).padding(.top, 6)
                    }
                    ChargerList(chargers: chargers, stations: list, usable: usable, from: coordinate,
                                showAll: $showAllChargers)
                        .padding(.top, 20)
                        .onChange(of: scrollTarget) { _, id in
                            guard let id else { return }
                            if !list.prefix(6).contains(where: { $0.id == id }) { showAllChargers = true }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) }
                            }
                            scrollTarget = nil
                        }
                } else {
                    Caption("Recent trips").padding(.top, 24).padding(.bottom, 6)
                    TripList()
                }
            }
            .padding(.horizontal, 20)
        }
        }
        .refreshable { await store.pullToRefresh() }
        .scrollIndicators(.hidden)
        .refreshable { await store.refreshCached(); await store.loadTrips() }
        .task(id: store.status?.location) { await lookUpAddress() }
    }

    private var map: some View {
        Map(position: $camera, interactionModes: [.zoom, .pan]) {
            ForEach(pins) { station in
                Annotation("", coordinate: station.coordinate) {
                    Button {
                        withAnimation(.snappy) { chargers.selectedID = chargers.selectedID == station.id ? nil : station.id }
                        if chargers.selectedID != nil { scrollTarget = station.id }
                    } label: {
                        ChargerPin(station: station, usable: usable, selected: station.id == chargers.selectedID)
                    }
                    .buttonStyle(.plain)
                }
            }
            if let coordinate {
                Annotation("", coordinate: coordinate) {
                    ZStack {
                        Circle().fill(Theme.accent.opacity(0.2)).frame(width: 44, height: 44)
                        Image(systemName: "car.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.black)
                            .frame(width: 28, height: 28)
                            .background(Theme.accent, in: Circle())
                    }
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .environment(\.colorScheme, .dark)
        .frame(height: showChargers ? 340 : 280)
        .overlay(alignment: .topTrailing) { recenterButton.padding(10) }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onMapCameraChange(frequency: .onEnd) { context in
            region = context.region
            loadChargers()
        }
        .onChange(of: chargers.filter.speed) { _, _ in loadChargers() }
        .onChange(of: store.settings.chargerPlugs) { _, plugs in chargers.rebuild(usable: plugs) }
        .onChange(of: coordinate?.latitude) { _, _ in recenter() }
        .onChange(of: showChargers) { _, _ in
            chargers.selectedID = nil
            showAllChargers = false
            recenter()
        }
        .onAppear(perform: recenter)
    }

    /// Map corner: back to the car, at the zoom for the current mode.
    private var recenterButton: some View {
        Button(action: recenter) {
            Image(systemName: "location.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 36, height: 36)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(Theme.hairline))
        }
        .disabled(coordinate == nil)
        .accessibilityLabel("Center on car")
    }

    private func loadChargers() {
        guard showChargers, let region else { return }
        let radius = region.span.latitudeDelta * 111_000 / 2
        chargers.mapMoved(to: region.center, radiusMeters: radius, usable: usable)
    }

    /// Close on the car normally; zoomed out to the nearby chargers when they're on.
    private func recenter() {
        guard let coordinate else { return }
        let meters: Double = showChargers ? 12_000 : 600
        withAnimation(.easeInOut(duration: 0.5)) {
            camera = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: meters, longitudinalMeters: meters))
        }
    }

    private func lookUpAddress() async {
        guard let coordinate else { return }
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first {
            address = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
                .nilIfEmpty ?? mark.locality
        }
    }

    private enum NavApp { case google, waze }

    /// Universal links: open the app if installed, otherwise the website.
    private func open(_ app: NavApp) {
        guard let c = coordinate else { return }
        let ll = "\(c.latitude),\(c.longitude)"
        let url = switch app {
        case .google: URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(ll)&travelmode=walking")
        case .waze: URL(string: "https://waze.com/ul?ll=\(ll)&navigate=yes")
        }
        if let url { UIApplication.shared.open(url) }
    }

    private func openDirections() {
        guard let coordinate else { return }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = store.vehicle?.model ?? "IONIQ 5"
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }
}

struct TripList: View {
    @Environment(VehicleStore.self) private var store
    @State private var showAll = false
    @State private var selected: EVTripSummary?

    var body: some View {
        let trips = showAll ? store.trips : Array(store.trips.prefix(4))
        VStack(spacing: 0) {
            if trips.isEmpty {
                Text("No recent trips.").foregroundStyle(Theme.secondary).padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            let baseline = DriveScore.baseline(store.trips)
            ForEach(trips) { trip in
                Button { selected = trip } label: { TripRow(trip: trip, baseline: baseline).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                if trip.id != trips.last?.id { Divider().overlay(Theme.hairline) }
            }
            if store.trips.count > 4 {
                Button(showAll ? "Show less" : "Show all \(store.trips.count) trips") {
                    withAnimation { showAll.toggle() }
                }
                .font(.system(size: 15)).padding(.top, 12)
            }
        }
        .sheet(item: $selected) { trip in
            TripDetailView(trip: trip, score: DriveScore.make(trip, baseline: DriveScore.baseline(store.trips)))
                .presentationDetents([.large])
                .presentationBackground(Theme.background)
        }
    }
}

struct TripRow: View {
    let trip: EVTripSummary
    let baseline: Double

    var body: some View {
        let miles = trip.distance.units.convert(trip.distance.length, to: .miles)
        HStack(spacing: 12) {
            ScoreRing(score: DriveScore.make(trip, baseline: baseline))
            VStack(alignment: .leading, spacing: 3) {
                Text(dayLabel + ", " + trip.startDate.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 16))
                Text("\(trip.formattedDuration) · avg \(Int(trip.avgSpeed)) mph")
                    .font(.system(size: 13)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(miles.formatted(.number.precision(.fractionLength(1)))) mi").font(.system(size: 16))
                Text("\(trip.efficiency(in: .miles).formatted(.number.precision(.fractionLength(1)))) mi/kWh")
                    .font(.system(size: 13)).foregroundStyle(Theme.accent)
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(white: 0.3)).padding(.leading, 6)
        }
        .padding(.vertical, 12)
    }

    /// "Today", "Yesterday", "Sat", or "Dec 3" for older trips.
    var dayLabel: String {
        let cal = Calendar.current
        let date = trip.startDate
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        if let days = cal.dateComponents([.day], from: date, to: .now).day, days < 7 {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
