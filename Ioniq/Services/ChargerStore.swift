import Foundation
import CoreLocation
import MapKit
import Observation

/// Loads chargers for the part of the map you're looking at.
/// DOE lists are kept 12 hours (they change daily); live counts are rationed by `LiveBudget`.
@MainActor @Observable
final class ChargerStore {
    private(set) var stations: [ChargerStation] = []
    private(set) var isLoading = false
    /// A short note under the filters when something's off ("Live counts paused until tomorrow").
    private(set) var note: String?
    var filter = ChargerFilter() { didSet { saveFilter() } }
    var selectedID: String?
    var sort: ChargerSort = ChargerSort(rawValue: UserDefaults.standard.string(forKey: "chargers.sort") ?? "") ?? .best {
        didSet { UserDefaults.standard.set(sort.rawValue, forKey: "chargers.sort") }
    }

    var hasLiveKey: Bool { ChargerKeys.places != nil }

    private var doe: [String: ChargerStation] = [:]
    private var places: [String: (place: GoogleChargers.Place, fetched: Date)] = [:]
    private var doeCache = DiskCache()
    private var liveAsked: [String: Date] = [:]
    private var pending: Task<Void, Never>?
    private let session: URLSession
    private let budget: LiveBudget

    private static let filterKey = "chargers.filter"

    init(session: URLSession = .shared, budget: LiveBudget = LiveBudget()) {
        self.session = session
        self.budget = budget
        if let data = UserDefaults.standard.data(forKey: Self.filterKey),
           let saved = try? JSONDecoder().decode(ChargerFilter.self, from: data) {
            filter = saved
        }
        doe = doeCache.allStations()
    }

    var selected: ChargerStation? { stations.first { $0.id == selectedID } }

    /// Every station that passes the filters, for the count.
    func matching(usable: Set<PlugType>, now: Date = .now) -> [ChargerStation] {
        stations.filter { filter.shows($0, usable: usable, now: now) || $0.id == selectedID }
    }

    /// Every charger in the map's view that passes the filters, in list order.
    /// Pins may hide some of these; the list never does.
    func list(in region: MKCoordinateRegion, usable: Set<PlugType>, from: CLLocationCoordinate2D?,
              now: Date = .now) -> [ChargerStation] {
        let inView = matching(usable: usable, now: now).filter {
            abs($0.latitude - region.center.latitude) < region.span.latitudeDelta / 2 &&
            abs($0.longitude - region.center.longitude) < region.span.longitudeDelta / 2
        }
        return ChargerRank.sorted(inView, by: sort, usable: usable, from: from ?? region.center, now: now)
    }

    /// The stations to pin. Pins that would overlap on screen are thinned out, keeping the best
    /// one in each spot (free now, then fastest); zooming in brings the others back.
    /// `keepClear` (the car) never gets covered.
    func visible(in region: MKCoordinateRegion, usable: Set<PlugType>, keepClear: CLLocationCoordinate2D?,
                 now: Date = .now) -> [ChargerStation] {
        Self.declutter(matching(usable: usable, now: now), in: region, usable: usable,
                       keepClear: keepClear, selectedID: selectedID, now: now)
    }

    nonisolated static func declutter(_ stations: [ChargerStation], in region: MKCoordinateRegion,
                                      usable: Set<PlugType>, keepClear: CLLocationCoordinate2D?,
                                      selectedID: String?, now: Date = .now, limit: Int = 40) -> [ChargerStation] {
        // A pin is about 60×20 pt on a ~650×340 pt map.
        let dLat = region.span.latitudeDelta * 0.075
        let dLon = region.span.longitudeDelta * 0.10
        func overlaps(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Bool {
            abs(a.latitude - b.latitude) < dLat && abs(a.longitude - b.longitude) < dLon
        }
        func rank(_ s: ChargerStation) -> (Int, Double) {
            let free: Int = if case .free = s.availability(at: now) { 1 } else { 0 }
            return (s.id == selectedID ? 2 : free, s.maxKW(for: usable) ?? 0)
        }
        let inView = stations.filter {
            abs($0.latitude - region.center.latitude) < region.span.latitudeDelta / 2 &&
            abs($0.longitude - region.center.longitude) < region.span.longitudeDelta / 2
        }
        var kept: [ChargerStation] = []
        for s in inView.sorted(by: { rank($0) > rank($1) }) {
            if s.id != selectedID {
                if let car = keepClear, overlaps(s.coordinate, car) { continue }
                if kept.contains(where: { overlaps($0.coordinate, s.coordinate) }) { continue }
            }
            kept.append(s)
            if kept.count == limit { break }
        }
        return kept
    }

    /// Networks present nearby, for the network filter.
    var networks: [String] { Array(Set(stations.map(\.network))).sorted() }

    /// Called when the map settles. Waits a moment so a pan-and-zoom only loads once.
    func mapMoved(to center: CLLocationCoordinate2D, radiusMeters: Double, usable: Set<PlugType>) {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await load(center: center, radiusMeters: radiusMeters, usable: usable)
        }
    }

    func load(center: CLLocationCoordinate2D, radiusMeters: Double, usable: Set<PlugType>,
              now: Date = .now) async {
        isLoading = true
        defer { isLoading = false }
        note = nil
        await loadDOE(center: center, radiusMeters: radiusMeters, now: now)
        rebuild(usable: usable, now: now)   // pins first, live colors a moment later
        await loadLive(center: center, radiusMeters: radiusMeters, now: now)
        rebuild(usable: usable, now: now)
    }

    /// Re-merge after the plug settings change.
    func rebuild(usable: Set<PlugType>, now: Date = .now) {
        let fresh = places.values.filter { now.timeIntervalSince($0.fetched) < LiveCount.staleAfter }.map(\.place)
        stations = GoogleChargers.merge(Array(doe.values), with: fresh, usable: usable)
    }

    // MARK: DOE

    private func loadDOE(center: CLLocationCoordinate2D, radiusMeters: Double, now: Date) async {
        let miles = min(max(radiusMeters / 1609.34, 3), 30)
        let fastOnly = filter.speed != .any
        let key = Self.cell(center, size: 0.05) + "|\(Int(miles / 5))|\(fastOnly)"
        if doeCache.isFresh(key, at: now) { return }
        let request = DOEChargers.request(near: center, radiusMiles: miles, fastOnly: fastOnly, key: ChargerKeys.doe)
        do {
            let (data, response) = try await session.data(for: request)
            if (response as? HTTPURLResponse)?.statusCode == 429 {
                note = "Charger list is busy. Try again in a bit."
                return
            }
            let found = try DOEChargers.parse(data)
            for station in found { doe[station.id] = station }
            doeCache.store(key, found, at: now)
        } catch {
            if !(error is CancellationError) { note = "Couldn't load chargers." }
        }
    }

    // MARK: Google live counts

    private func loadLive(center: CLLocationCoordinate2D, radiusMeters: Double, now: Date) async {
        guard let key = ChargerKeys.places else { return }
        let cell = Self.cell(center, size: 0.02) + "|\(Int(min(radiusMeters, 50000) / 5000))"
        if let asked = liveAsked[cell], now.timeIntervalSince(asked) < LiveBudget.reuseFor { return }
        guard budget.canSpend(at: now) else {
            note = "Live counts paused until tomorrow."
            return
        }
        budget.spend(at: now)
        liveAsked[cell] = now
        let request = GoogleChargers.request(near: center, radiusMeters: radiusMeters, key: key,
                                             bundleID: Bundle.main.bundleIdentifier ?? "")
        do {
            let (data, _) = try await session.data(for: request)
            for place in try GoogleChargers.parse(data) { places[place.id] = (place, now) }
        } catch {
            if !(error is CancellationError) { note = "Live counts unavailable right now." }
        }
    }

    private func saveFilter() {
        UserDefaults.standard.set(try? JSONEncoder().encode(filter), forKey: Self.filterKey)
    }

    /// Rounds a coordinate to a grid so nearby map positions share a cache entry.
    static func cell(_ c: CLLocationCoordinate2D, size: Double) -> String {
        "\(Int((c.latitude / size).rounded())),\(Int((c.longitude / size).rounded()))"
    }
}

/// DOE results on disk for 12 hours, so reopening the app doesn't spend the hourly limit.
private struct DiskCache {
    static let keepFor: TimeInterval = 12 * 3600

    private struct Entry: Codable { var fetched: Date; var stations: [ChargerStation] }
    private var entries: [String: Entry] = [:]
    private let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("chargers-doe.json")

    init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = saved.filter { Date.now.timeIntervalSince($0.value.fetched) < Self.keepFor }
        }
    }

    func isFresh(_ key: String, at now: Date) -> Bool {
        entries[key].map { now.timeIntervalSince($0.fetched) < Self.keepFor } ?? false
    }

    func allStations() -> [String: ChargerStation] {
        var all: [String: ChargerStation] = [:]
        for entry in entries.values { for s in entry.stations { all[s.id] = s } }
        return all
    }

    mutating func store(_ key: String, _ stations: [ChargerStation], at now: Date) {
        entries[key] = Entry(fetched: now, stations: stations.map { var s = $0; s.live = nil; return s })
        try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }
}
