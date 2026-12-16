import SwiftUI
import MapKit
import BetterBlueKit

struct MapTabView: View {
    @Environment(VehicleStore.self) private var store
    @State private var address: String?
    @State private var camera: MapCameraPosition = .automatic

    private var coordinate: CLLocationCoordinate2D? {
        guard let loc = store.status?.location, loc.hasCoordinates else { return nil }
        return CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude)
    }

    var body: some View {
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

                Caption("Recent trips").padding(.top, 28).padding(.bottom, 6)
                TripList()
            }
            .padding(.horizontal, 20)
        }
        .refreshable { await store.pullToRefresh() }
        .scrollIndicators(.hidden)
        .refreshable { await store.refreshCached(); await store.loadTrips() }
        .task(id: store.status?.location) { await lookUpAddress() }
    }

    private var map: some View {
        Map(position: $camera, interactionModes: [.zoom, .pan]) {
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
        .frame(height: 280)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onChange(of: coordinate?.latitude) { _, _ in recenter() }
        .onAppear(perform: recenter)
    }

    private func recenter() {
        guard let coordinate else { return }
        camera = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 600, longitudinalMeters: 600))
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
