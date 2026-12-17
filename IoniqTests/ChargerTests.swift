import Foundation
import Testing
import MapKit
@testable import Ioniq

/// Charger parsing, merging, filters and the live-search budget. No network.
@Suite("Chargers")
struct ChargerTests {
    static let doeJSON = """
    {"fuel_stations": [
      {"id": 1, "station_name": "Harrison St", "ev_network": "Electrify America", "latitude": 37.7700,
       "longitude": -122.4100, "street_address": "1 Harrison St", "city": "San Francisco", "status_code": "E",
       "ev_pricing": "$0.56 per kWh", "date_last_confirmed": "2026-12-15",
       "ev_charging_units": [
         {"connectors": {"J1772COMBO": {"power_kw": 350.0, "port_count": 4}, "TESLA": {"power_kw": null, "port_count": 0}}},
         {"connectors": {"J1772COMBO": {"power_kw": 150.0, "port_count": 2}}}]},
      {"id": 2, "station_name": "Mall Supercharger", "ev_network": "Tesla", "latitude": 37.7800,
       "longitude": -122.4200, "status_code": "E",
       "ev_charging_units": [{"connectors": {"TESLA": {"power_kw": 250.0, "port_count": 12}}}]},
      {"id": 3, "station_name": "Old Lot", "ev_network": "eVgo Network", "latitude": 37.7600,
       "longitude": -122.4000, "status_code": "T", "ev_connector_types": ["CHADEMO", "J1772COMBO"], "ev_dc_fast_num": 2},
      {"id": 4, "station_name": "Hotel", "ev_network": "EVOLV_CHARGING", "latitude": 37.7500,
       "longitude": -122.3900, "status_code": "E",
       "ev_charging_units": [{"connectors": {"J1772": {"power_kw": 7.2, "port_count": 6}}}]}
    ]}
    """

    static let googleJSON = """
    {"places": [
      {"id": "ea", "displayName": {"text": "Electrify America Charging Station"},
       "location": {"latitude": 37.7705, "longitude": -122.4102},
       "evChargeOptions": {"connectorAggregation": [
         {"type": "EV_CONNECTOR_TYPE_CCS_COMBO_1", "maxChargeRateKw": 350, "count": 4, "availableCount": 1,
          "outOfServiceCount": 1, "availabilityLastUpdateTime": "2026-12-16T20:40:00Z"},
         {"type": "EV_CONNECTOR_TYPE_CHADEMO", "maxChargeRateKw": 50, "count": 1, "availableCount": 1,
          "availabilityLastUpdateTime": "2026-12-16T20:40:00Z"}]}},
      {"id": "tesla", "displayName": {"text": "Tesla Supercharger"},
       "location": {"latitude": 37.7801, "longitude": -122.4201},
       "evChargeOptions": {"connectorAggregation": [
         {"type": "EV_CONNECTOR_TYPE_TESLA", "maxChargeRateKw": 250, "count": 12, "availableCount": 5,
          "availabilityLastUpdateTime": "2026-12-16T20:45:00.123Z"},
         {"type": "EV_CONNECTOR_TYPE_NACS", "maxChargeRateKw": 250, "count": 12, "availableCount": 5,
          "availabilityLastUpdateTime": "2026-12-16T20:45:00Z"}]}},
      {"id": "evgo-next-door", "displayName": {"text": "EVgo Charging Station"},
       "location": {"latitude": 37.7801, "longitude": -122.4203},
       "evChargeOptions": {"connectorAggregation": [
         {"type": "EV_CONNECTOR_TYPE_CCS_COMBO_1", "maxChargeRateKw": 100, "count": 2, "availableCount": 0,
          "availabilityLastUpdateTime": "2026-12-16T20:45:00Z"}]}}
    ]}
    """

    let both: Set<PlugType> = [.ccs, .nacs]
    let now = GoogleChargers.date("2026-12-16T20:50:00Z")!

    func stations() throws -> [ChargerStation] { try DOEChargers.parse(Data(Self.doeJSON.utf8)) }
    func places() throws -> [GoogleChargers.Place] { try GoogleChargers.parse(Data(Self.googleJSON.utf8)) }

    @Test func parsesDOE() throws {
        let s = try stations()
        #expect(s.count == 4)
        let ea = s[0]
        #expect(ea.network == "Electrify America")
        #expect(ea.plugs == [ChargerPlug(type: .ccs, kw: 350, count: 6)])   // ports added up, top power kept
        #expect(ea.address == "1 Harrison St, San Francisco")
        #expect(ea.pricing == "$0.56 per kWh")
        #expect(s[1].plugs == [ChargerPlug(type: .nacs, kw: 250, count: 12)])
        #expect(s[2].temporarilyClosed)
        #expect(s[2].network == "EVgo")
        #expect(Set(s[2].plugs.map(\.type)) == [.ccs, .chademo])   // older record without units
        #expect(s[3].network == "Evolv")
    }

    @Test func networkNames() {
        #expect(DOEChargers.networkName("ChargePoint Network") == "ChargePoint")
        #expect(DOEChargers.networkName("Non-Networked") == "Independent")
        #expect(DOEChargers.networkName("SOME_NEW_NETWORK") == "Some New Network")
        #expect(DOEChargers.networkName(nil) == "Independent")
    }

    @Test func liveCountSkipsCHAdeMOAndDoubleListedTeslaStalls() throws {
        let p = try places()
        let ea = GoogleChargers.liveCount(p[0], usable: both)
        #expect(ea?.total == 4)
        #expect(ea?.available == 1)
        #expect(ea?.outOfService == 1)
        let tesla = GoogleChargers.liveCount(p[1], usable: both)
        #expect(tesla?.total == 12)    // not 24
        #expect(tesla?.available == 5)
        #expect(GoogleChargers.liveCount(p[1], usable: [.ccs]) == nil)
    }

    @Test func mergeMatchesTheRightStation() throws {
        let merged = GoogleChargers.merge(try stations(), with: try places(), usable: both)
        #expect(merged[0].live?.available == 1)
        // The Tesla site gets Tesla's counts, not the EVgo next door's.
        #expect(merged[1].live?.available == 5)
        #expect(merged[1].live?.total == 12)
        #expect(merged[2].live == nil)
    }

    @Test func availabilityAndFreshness() throws {
        let merged = GoogleChargers.merge(try stations(), with: try places(), usable: both)
        #expect(merged[0].availability(at: now) == .free(1, of: 4))
        #expect(merged[2].availability(at: now) == .closed)
        #expect(merged[3].availability(at: now) == .unknown)
        // An hour later the counts are too old to trust.
        #expect(merged[0].availability(at: now.addingTimeInterval(3600)) == .unknown)
        var busy = merged[0]
        busy.live = LiveCount(available: 0, outOfService: 1, total: 4, updatedAt: now)
        #expect(busy.availability(at: now) == .busy)
        busy.live = LiveCount(available: 0, outOfService: 4, total: 4, updatedAt: now)
        #expect(busy.availability(at: now) == .down)
    }

    @Test func filters() throws {
        let s = GoogleChargers.merge(try stations(), with: try places(), usable: both)
        var f = ChargerFilter()
        #expect(s.filter { f.shows($0, usable: both, now: now) }.map(\.id) == ["doe-1", "doe-2", "doe-3"])
        f.speed = .kw350
        #expect(s.filter { f.shows($0, usable: both, now: now) }.map(\.id) == ["doe-1"])
        f.speed = .fast
        #expect(!f.shows(s[1], usable: [.ccs], now: now))            // Supercharger without the Tesla plug
        f.freeNow = true
        #expect(s.filter { f.shows($0, usable: both, now: now) }.map(\.id) == ["doe-1", "doe-2"])
        f = ChargerFilter(hiddenNetworks: ["Tesla"])
        #expect(!f.shows(s[1], usable: both, now: now))
        f = ChargerFilter(speed: .any)
        #expect(f.shows(s[3], usable: [.ccs, .nacs, .j1772], now: now))
        #expect(!f.shows(s[3], usable: both, now: now))               // J1772 only, and the car can't use it
    }

    @Test func declutterKeepsTheBestPinAndTheCarClear() throws {
        let s = GoogleChargers.merge(try stations(), with: try places(), usable: both)
        let region = MKCoordinateRegion(center: .init(latitude: 37.77, longitude: -122.41),
                                        span: .init(latitudeDelta: 0.1, longitudeDelta: 0.1))
        // A slower, busy station right next to the free 350 kW one loses the spot.
        var twin = s[0]; twin.id = "twin"; twin.live = nil; twin.plugs = [ChargerPlug(type: .ccs, kw: 50, count: 1)]
        let kept = ChargerStore.declutter(s + [twin], in: region, usable: both, keepClear: nil, selectedID: nil, now: now)
        #expect(kept.contains { $0.id == "doe-1" })
        #expect(!kept.contains { $0.id == "twin" })
        // Nothing sits on the car.
        let car = CLLocationCoordinate2D(latitude: 37.7701, longitude: -122.4101)
        let clear = ChargerStore.declutter(s, in: region, usable: both, keepClear: car, selectedID: nil, now: now)
        #expect(!clear.contains { $0.id == "doe-1" })
        // …unless you picked it.
        let picked = ChargerStore.declutter(s, in: region, usable: both, keepClear: car, selectedID: "doe-1", now: now)
        #expect(picked.contains { $0.id == "doe-1" })
    }

    @Test func liveBudgetResetsDaily() {
        let defaults = UserDefaults(suiteName: "chargers.test.\(UUID())")!
        let budget = LiveBudget(defaults: defaults)
        for _ in 0..<LiveBudget.perDay { #expect(budget.canSpend(at: now)); budget.spend(at: now) }
        #expect(!budget.canSpend(at: now))
        #expect(budget.canSpend(at: now.addingTimeInterval(24 * 3600)))
        #expect(LiveBudget.perDay <= 32)   // stays under the Google Cloud quota
    }

    @Test func requestsAskForTheRightThings() throws {
        let center = CLLocationCoordinate2D(latitude: 37.77, longitude: -122.41)
        let doe = DOEChargers.request(near: center, radiusMiles: 8, fastOnly: true, key: "K")
        let url = try #require(doe.url?.absoluteString)
        #expect(url.hasPrefix("https://developer.nlr.gov/"))
        #expect(url.contains("ev_charging_level=dc_fast") && url.contains("access=public"))
        #expect(doe.value(forHTTPHeaderField: "X-Api-Key") == "K")

        let g = GoogleChargers.request(near: center, radiusMeters: 80_000, key: "G", bundleID: "com.x.ioniq")
        #expect(g.value(forHTTPHeaderField: "X-Ios-Bundle-Identifier") == "com.x.ioniq")
        #expect(g.value(forHTTPHeaderField: "X-Goog-FieldMask")?.contains("evChargeOptions") == true)
        let body = try #require(g.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        let circle = (body["locationBias"] as? [String: Any])?["circle"] as? [String: Any]
        #expect(circle?["radius"] as? Double == 50000)   // Google's maximum
        #expect((body["evOptions"] as? [String: Any])?["minimumChargingRateKw"] as? Int == 50)
    }

    @Test func bestPutsAFreeFastNearbyChargerFirst() throws {
        let s = GoogleChargers.merge(try stations(), with: try places(), usable: both)
        let car = CLLocationCoordinate2D(latitude: 37.77, longitude: -122.41)
        // Tesla: 5 of 12 free, 250 kW. EA: 1 of 4 free with one broken, 350 kW. eVgo: closed.
        // Plenty of open, working stalls beats a faster site down to its last one.
        let best = ChargerRank.sorted(s, by: .best, usable: both, from: car, now: now).map(\.id)
        #expect(best.prefix(2) == ["doe-2", "doe-1"])
        #expect(best.last == "doe-3")
        // A charger with no live feed ranks above one that's full.
        var full = s[0]; full.id = "full"; full.live = LiveCount(available: 0, outOfService: 0, total: 6, updatedAt: now)
        var dark = s[0]; dark.id = "dark"; dark.live = nil
        #expect(ChargerRank.sorted([full, dark], by: .best, usable: both, from: car, now: now).map(\.id) == ["dark", "full"])
        // Fastest and closest do what they say.
        #expect(ChargerRank.sorted(s, by: .fastest, usable: both, from: car, now: now).first?.id == "doe-1")
        let farCar = CLLocationCoordinate2D(latitude: 37.7801, longitude: -122.4201)
        #expect(ChargerRank.sorted(s, by: .closest, usable: both, from: farCar, now: now).first?.id == "doe-2")
    }
}
