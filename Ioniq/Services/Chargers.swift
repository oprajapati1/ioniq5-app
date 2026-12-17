import Foundation
import CoreLocation

// Public chargers for the Map tab.
//
// Two sources, merged:
// - The US Department of Energy's station list (developer.nlr.gov): every public
//   charger on every network, with plugs and power per plug, confirmed daily by the
//   networks. Free. This is the base layer.
// - Google Places: live "3 of 4 free" counts for the stations it has feeds for.
//   Billed per search, so it's rationed (see `LiveBudget`) and only ever asked for
//   fast chargers near where you're looking.
//
// Neither touches the car.

enum PlugType: String, Codable, CaseIterable, Hashable {
    case ccs, nacs, chademo, j1772

    var label: String {
        switch self {
        case .ccs: "CCS"
        case .nacs: "NACS"
        case .chademo: "CHAdeMO"
        case .j1772: "J1772"
        }
    }

    /// DOE connector codes.
    init?(doe code: String) {
        switch code {
        case "J1772COMBO": self = .ccs
        case "TESLA", "J3400": self = .nacs
        case "CHADEMO": self = .chademo
        case "J1772": self = .j1772
        default: return nil
        }
    }

    /// Google connector enums.
    init?(google type: String) {
        switch type {
        case "EV_CONNECTOR_TYPE_CCS_COMBO_1": self = .ccs
        case "EV_CONNECTOR_TYPE_TESLA", "EV_CONNECTOR_TYPE_NACS": self = .nacs
        case "EV_CONNECTOR_TYPE_CHADEMO": self = .chademo
        case "EV_CONNECTOR_TYPE_J1772": self = .j1772
        default: return nil
        }
    }

    var isFast: Bool { self != .j1772 }
}

struct ChargerPlug: Codable, Equatable, Hashable {
    var type: PlugType
    var kw: Double?
    var count: Int
}

/// Live counts for the plugs your car can use, from Google.
struct LiveCount: Codable, Equatable {
    var available: Int
    var outOfService: Int
    var total: Int
    var updatedAt: Date

    /// Google's feeds update every few minutes; older than this isn't "live".
    static let staleAfter: TimeInterval = 30 * 60

    func isFresh(at now: Date = .now) -> Bool { now.timeIntervalSince(updatedAt) < Self.staleAfter }
}

struct ChargerStation: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var network: String
    var latitude: Double
    var longitude: Double
    var address: String?
    var plugs: [ChargerPlug]
    var pricing: String?
    var hours: String?
    var temporarilyClosed = false
    /// When the network last confirmed this station's details to the DOE.
    var confirmedOn: String?
    var live: LiveCount?

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    func plugs(for usable: Set<PlugType>) -> [ChargerPlug] { plugs.filter { usable.contains($0.type) } }

    /// Fastest plug your car can use. Unknown power on a DC plug counts as 50 kW.
    func maxKW(for usable: Set<PlugType>) -> Double? {
        plugs(for: usable).map { $0.kw ?? ($0.type.isFast ? 50 : 7) }.max()
    }

    func distance(from point: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude))
    }

    enum Availability: Equatable {
        case free(Int, of: Int), busy, down, closed, unknown
    }

    func availability(at now: Date = .now) -> Availability {
        if temporarilyClosed { return .closed }
        guard let live, live.isFresh(at: now), live.total > 0 else { return .unknown }
        if live.available > 0 { return .free(live.available, of: live.total) }
        if live.outOfService >= live.total { return .down }
        return .busy
    }
}

// MARK: - Filters

struct ChargerFilter: Codable, Equatable {
    enum Speed: String, Codable, CaseIterable, Identifiable {
        case any, fast, kw150, kw350
        var id: String { rawValue }
        var label: String {
            switch self {
            case .any: "All speeds"
            case .fast: "Fast"
            case .kw150: "150+ kW"
            case .kw350: "350 kW"
            }
        }
        var minKW: Double {
            switch self {
            case .any: 0
            case .fast: 50
            case .kw150: 150
            case .kw350: 300   // "350 kW" stations are often listed as 300–350
            }
        }
    }

    var speed: Speed = .fast
    var freeNow = false
    /// Networks to hide. Empty shows every network.
    var hiddenNetworks: Set<String> = []

    func shows(_ station: ChargerStation, usable: Set<PlugType>, now: Date = .now) -> Bool {
        guard let kw = station.maxKW(for: usable), kw >= speed.minKW else { return false }
        if speed != .any, !station.plugs(for: usable).contains(where: { $0.type.isFast }) { return false }
        if hiddenNetworks.contains(station.network) { return false }
        if freeNow {
            guard case .free = station.availability(at: now) else { return false }
        }
        return true
    }
}

// MARK: - Ranking

/// How the charger list is ordered.
enum ChargerSort: String, CaseIterable, Identifiable {
    case best, closest, fastest
    var id: String { rawValue }
    var label: String {
        switch self {
        case .best: "Best"
        case .closest: "Closest"
        case .fastest: "Fastest"
        }
    }
}

/// "Best" blends four things, out of 1:
/// - **Free now** (up to 0.45): any free stall counts most; more free stalls a bit more.
///   No live feed scores in the middle, all-in-use low, down or closed zero.
/// - **Speed** for your plugs (up to 0.25), topping out at 350 kW.
/// - **Distance** from the car (up to 0.20), fading to nothing at 15 miles.
/// - **Reliability** (up to 0.10): more stalls, fewer out of service.
enum ChargerRank {
    static func score(_ s: ChargerStation, usable: Set<PlugType>, from: CLLocationCoordinate2D,
                      now: Date = .now) -> Double {
        let free: Double = switch s.availability(at: now) {
        case .free(let n, _): 0.35 + 0.10 * Double(min(n, 4)) / 4
        case .unknown: 0.20
        case .busy: 0.05
        case .down, .closed: 0
        }
        let speed = 0.25 * min(s.maxKW(for: usable) ?? 0, 350) / 350
        let miles = s.distance(from: from) / 1609.34
        let near = 0.20 * max(0, 1 - miles / 15)
        let stalls = s.plugs(for: usable).reduce(0) { $0 + $1.count }
        var reliable = 0.10 * Double(min(stalls, 8)) / 8
        if let live = s.live, live.isFresh(at: now), live.total > 0 {
            reliable *= 1 - Double(live.outOfService) / Double(live.total)
        }
        return free + speed + near + reliable
    }

    static func sorted(_ stations: [ChargerStation], by sort: ChargerSort, usable: Set<PlugType>,
                       from: CLLocationCoordinate2D, now: Date = .now) -> [ChargerStation] {
        switch sort {
        case .best:
            let scores = Dictionary(uniqueKeysWithValues: stations.map { ($0.id, score($0, usable: usable, from: from, now: now)) })
            return stations.sorted { scores[$0.id]! > scores[$1.id]! }
        case .closest:
            return stations.sorted { $0.distance(from: from) < $1.distance(from: from) }
        case .fastest:
            return stations.sorted {
                let a = $0.maxKW(for: usable) ?? 0, b = $1.maxKW(for: usable) ?? 0
                return a != b ? a > b : $0.distance(from: from) < $1.distance(from: from)
            }
        }
    }
}

// MARK: - DOE station list

enum DOEChargers {
    static let base = "https://developer.nlr.gov/api/alt-fuel-stations/v1/nearest.json"

    struct Response: Decodable { var fuel_stations: [Station] }
    struct Station: Decodable {
        var id: Int
        var station_name: String
        var ev_network: String?
        var latitude: Double
        var longitude: Double
        var street_address: String?
        var city: String?
        var status_code: String?
        var ev_pricing: String?
        var access_days_time: String?
        var date_last_confirmed: String?
        var ev_connector_types: [String]?
        var ev_dc_fast_num: Int?
        var ev_level2_evse_num: Int?
        var ev_charging_units: [Unit]?

        struct Unit: Decodable {
            var connectors: [String: Connector]?
            struct Connector: Decodable { var power_kw: Double?; var port_count: Int? }
        }
    }

    static func request(near center: CLLocationCoordinate2D, radiusMiles: Double, fastOnly: Bool,
                        key: String) -> URLRequest {
        var parts = URLComponents(string: base)!
        parts.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", center.latitude)),
            .init(name: "longitude", value: String(format: "%.4f", center.longitude)),
            .init(name: "radius", value: String(format: "%.1f", radiusMiles)),
            .init(name: "fuel_type", value: "ELEC"),
            .init(name: "status", value: "E,T"),
            .init(name: "access", value: "public"),
            .init(name: "limit", value: "200"),
        ] + (fastOnly ? [.init(name: "ev_charging_level", value: "dc_fast")] : [])
        var request = URLRequest(url: parts.url!, timeoutInterval: 15)
        request.setValue(key, forHTTPHeaderField: "X-Api-Key")
        return request
    }

    static func parse(_ data: Data) throws -> [ChargerStation] {
        try JSONDecoder().decode(Response.self, from: data).fuel_stations.map(station)
    }

    static func station(_ s: Station) -> ChargerStation {
        // Add up ports and take the top power per plug type across all charging units.
        var byType: [PlugType: (kw: Double?, count: Int)] = [:]
        for unit in s.ev_charging_units ?? [] {
            for (code, c) in unit.connectors ?? [:] {
                guard let type = PlugType(doe: code), let n = c.port_count, n > 0 else { continue }
                let old = byType[type]
                byType[type] = (max(old?.kw ?? 0, c.power_kw ?? 0).nonZero, (old?.count ?? 0) + n)
            }
        }
        // Older records list plug types without units.
        if byType.isEmpty {
            for code in s.ev_connector_types ?? [] {
                guard let type = PlugType(doe: code) else { continue }
                let count = type.isFast ? (s.ev_dc_fast_num ?? 1) : (s.ev_level2_evse_num ?? 1)
                byType[type] = (nil, max(count, 1))
            }
        }
        let plugs = byType.map { ChargerPlug(type: $0.key, kw: $0.value.kw, count: $0.value.count) }
            .sorted { ($0.kw ?? 0, $0.type.rawValue) > ($1.kw ?? 0, $1.type.rawValue) }
        let address = [s.street_address, s.city].compactMap { $0?.trimmed }.filter { !$0.isEmpty }
            .joined(separator: ", ")
        return ChargerStation(
            id: "doe-\(s.id)", name: s.station_name.trimmed, network: networkName(s.ev_network),
            latitude: s.latitude, longitude: s.longitude, address: address.isEmpty ? nil : address,
            plugs: plugs, pricing: s.ev_pricing?.trimmed.nilIfEmpty, hours: s.access_days_time?.trimmed.nilIfEmpty,
            temporarilyClosed: s.status_code == "T", confirmedOn: s.date_last_confirmed)
    }

    /// "eVgo Network" → "EVgo", "POWERFLEX" → "PowerFlex".
    static func networkName(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "Independent" }
        let known: [String: String] = [
            "eVgo Network": "EVgo", "ChargePoint Network": "ChargePoint", "Non-Networked": "Independent",
            "POWERFLEX": "PowerFlex", "7CHARGE": "7Charge", "EVGATEWAY": "EVgateway", "EVCS": "EVCS",
            "CHAEVI": "Chaevi", "EVOLV_CHARGING": "Evolv", "Blink Network": "Blink", "SHELL_RECHARGE": "Shell Recharge",
            "Volta": "Volta", "EV Connect": "EV Connect", "FLO": "FLO", "AMPUP": "AmpUp", "Francis Energy": "Francis Energy",
            "RIVIAN_ADVENTURE": "Rivian", "RIVIAN_WAYPOINTS": "Rivian", "BP_PULSE": "bp pulse", "IONNA": "IONNA",
            "MERCEDES_BENZ": "Mercedes-Benz", "CIRCLE_K": "Circle K", "WALMART": "Walmart", "UNIVERSAL": "Universal",
            "LOOP": "Loop", "ELECTRIC_ERA": "Electric Era",
        ]
        if let name = known[raw] { return name }
        if raw.contains("_") || raw == raw.uppercased() {
            return raw.split(separator: "_").map { $0.prefix(1) + $0.dropFirst().lowercased() }.joined(separator: " ")
        }
        return raw.replacingOccurrences(of: " Network", with: "")
    }
}

// MARK: - Google live counts

enum GoogleChargers {
    static let url = URL(string: "https://places.googleapis.com/v1/places:searchText")!

    struct Response: Decodable { var places: [Place]? }
    struct Place: Decodable {
        var id: String
        var displayName: Text?
        var location: Location
        var evChargeOptions: Options?

        struct Text: Decodable { var text: String }
        struct Location: Decodable { var latitude: Double; var longitude: Double }
        struct Options: Decodable { var connectorAggregation: [Aggregation]? }
        struct Aggregation: Decodable {
            var type: String
            var maxChargeRateKw: Double?
            var count: Int?
            var availableCount: Int?
            var outOfServiceCount: Int?
            var availabilityLastUpdateTime: String?
        }

        var name: String { displayName?.text ?? "" }
        var coordinate: CLLocationCoordinate2D { .init(latitude: location.latitude, longitude: location.longitude) }
    }

    /// The 20 fast chargers nearest `center` that have a CCS or Tesla plug.
    static func request(near center: CLLocationCoordinate2D, radiusMeters: Double, key: String,
                        bundleID: String) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        request.setValue(bundleID, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        request.setValue("places.id,places.displayName,places.location,places.evChargeOptions",
                         forHTTPHeaderField: "X-Goog-FieldMask")
        let body: [String: Any] = [
            "textQuery": "EV fast charging station",
            "includedType": "electric_vehicle_charging_station",
            "pageSize": 20,
            "rankPreference": "DISTANCE",
            "evOptions": [
                "minimumChargingRateKw": 50,
                "connectorTypes": ["EV_CONNECTOR_TYPE_CCS_COMBO_1", "EV_CONNECTOR_TYPE_TESLA",
                                   "EV_CONNECTOR_TYPE_NACS"],
            ],
            "locationBias": ["circle": [
                "center": ["latitude": center.latitude, "longitude": center.longitude],
                "radius": min(max(radiusMeters, 1000), 50000),
            ]],
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func parse(_ data: Data) throws -> [Place] {
        try JSONDecoder().decode(Response.self, from: data).places ?? []
    }

    /// Live counts for the fast plugs a car with `usable` plugs can use.
    /// Google lists Tesla stalls twice (as TESLA and as NACS), so those are merged per power level.
    static func liveCount(_ place: Place, usable: Set<PlugType>) -> LiveCount? {
        var groups: [String: (count: Int, available: Int, out: Int)] = [:]
        var latest: Date?
        for agg in place.evChargeOptions?.connectorAggregation ?? [] {
            guard let type = PlugType(google: agg.type), type.isFast, usable.contains(type),
                  let available = agg.availableCount, let count = agg.count, count > 0,
                  let stamp = agg.availabilityLastUpdateTime.flatMap(Self.date) else { continue }
            let key = "\(type.rawValue)-\(Int(agg.maxChargeRateKw ?? 0))"
            let old = groups[key]
            // Same plug type and power twice means the same stalls listed twice: keep the larger.
            if let old, old.count >= count { continue }
            groups[key] = (count, available, agg.outOfServiceCount ?? 0)
            latest = max(latest ?? stamp, stamp)
        }
        guard let latest, !groups.isEmpty else { return nil }
        let total = groups.values.reduce(0) { $0 + $1.count }
        return LiveCount(available: groups.values.reduce(0) { $0 + $1.available },
                         outOfService: groups.values.reduce(0) { $0 + $1.out },
                         total: total, updatedAt: latest)
    }

    static func date(_ string: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: string) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: string)
    }

    /// Attaches each Google place's live counts to the DOE station it is.
    /// Same place = within 150 m and the names agree on the network, or within 40 m.
    static func merge(_ stations: [ChargerStation], with places: [Place], usable: Set<PlugType>) -> [ChargerStation] {
        var stations = stations
        var taken = Set<Int>()
        for place in places {
            guard let live = liveCount(place, usable: usable) else { continue }
            let placeName = place.name.lowercased()
            var best: (index: Int, score: Double)?
            for (i, station) in stations.enumerated() where !taken.contains(i) {
                let d = station.distance(from: place.coordinate)
                guard d <= 150 else { continue }
                let netWord = station.network.lowercased().split(separator: " ").first.map(String.init) ?? ""
                let sameNetwork = !netWord.isEmpty && placeName.contains(netWord)
                guard sameNetwork || d <= 40 else { continue }
                let score = d - (sameNetwork ? 1000 : 0)
                if score < best?.score ?? .infinity { best = (i, score) }
            }
            if let best {
                stations[best.index].live = live
                taken.insert(best.index)
            }
        }
        return stations
    }
}

// MARK: - Live budget

/// Google bills per search after 1,000 a month. The project is capped at 32 a day
/// in Google Cloud; the app stays under that and reuses an area's counts for 3 minutes.
struct LiveBudget {
    static let perDay = 30
    static let reuseFor: TimeInterval = 3 * 60

    var defaults: UserDefaults = .standard
    private let key = "chargers.liveBudget"

    private struct Stored: Codable { var day: String; var used: Int }

    private func today(_ now: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: now)
        return "\(c.year!)-\(c.month!)-\(c.day!)"
    }

    func used(at now: Date = .now) -> Int {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.day == today(now) else { return 0 }
        return stored.used
    }

    func canSpend(at now: Date = .now) -> Bool { used(at: now) < Self.perDay }

    func spend(at now: Date = .now) {
        let stored = Stored(day: today(now), used: used(at: now) + 1)
        defaults.set(try? JSONEncoder().encode(stored), forKey: key)
    }
}

// MARK: - Keys

enum ChargerKeys {
    /// developer.nlr.gov key. DEMO_KEY works but allows only a few searches an hour.
    static var doe: String {
        (Bundle.main.object(forInfoDictionaryKey: "NLRApiKey") as? String)?.trimmed.nilIfEmpty ?? "DEMO_KEY"
    }
    /// Google Places key, restricted to this app. Empty: no live counts.
    static var places: String? {
        (Bundle.main.object(forInfoDictionaryKey: "PlacesApiKey") as? String)?.trimmed.nilIfEmpty
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

private extension Double {
    var nonZero: Double? { self > 0 ? self : nil }
}
