import SwiftUI
import Charts
import BetterBlueKit

/// Everything under "This week" on the Charge tab, built from Hyundai's trip summaries.
struct EnergyTrends: View {
    @Environment(VehicleStore.self) private var store

    var body: some View {
        let weeks = WeekBucket.make(from: store.trips, count: 8)
        VStack(spacing: 14) {
            RecapBanner()
            if weeks.contains(where: { $0.kwh > 0 }) {
                EfficiencyChart(weeks: weeks)
                MonthlyEnergy(weeks: weeks, trips: store.trips, price: store.settings.pricePerKWh)
            }
            if !store.trips.isEmpty { TripRecords(trips: store.trips) }
        }
    }
}

/// One week of driving.
struct WeekBucket: Identifiable {
    let start: Date
    var miles = 0.0
    var kwh = 0.0
    var regenKwh = 0.0
    var id: Date { start }
    var efficiency: Double? { kwh > 0.5 ? miles / kwh : nil }

    static func make(from trips: [EVTripSummary], count: Int) -> [WeekBucket] {
        let cal = Calendar.current
        guard let thisWeek = cal.dateInterval(of: .weekOfYear, for: .now)?.start else { return [] }
        var buckets = (0..<count).reversed().compactMap { i in
            cal.date(byAdding: .weekOfYear, value: -i, to: thisWeek).map { WeekBucket(start: $0) }
        }
        for trip in trips {
            guard let start = cal.dateInterval(of: .weekOfYear, for: trip.startDate)?.start,
                  let i = buckets.firstIndex(where: { $0.start == start }) else { continue }
            buckets[i].miles += trip.distance.units.convert(trip.distance.length, to: .miles)
            buckets[i].kwh += Double(trip.totalEnergyUsed) / 1000
            buckets[i].regenKwh += Double(trip.regenEnergy) / 1000
        }
        return buckets
    }
}

/// mi/kWh per week, last 8 weeks.
private struct EfficiencyChart: View {
    let weeks: [WeekBucket]

    var body: some View {
        let points = weeks.compactMap { w in w.efficiency.map { (w.start, $0) } }
        let avg = points.isEmpty ? 0 : points.map(\.1).reduce(0, +) / Double(points.count)
        Tile {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Caption("Efficiency")
                    Spacer()
                    Text("8 weeks").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(avg.formatted(.number.precision(.fractionLength(1))))
                        .font(.system(size: 30, weight: .light))
                    Text("mi/kWh avg").font(.system(size: 13)).foregroundStyle(Theme.secondary)
                }
                Chart {
                    ForEach(points, id: \.0) { week, value in
                        BarMark(x: .value("Week", week, unit: .weekOfYear),
                                y: .value("mi/kWh", value), width: .ratio(0.55))
                            .foregroundStyle(week == points.last?.0 ? Theme.accent : Theme.accent.opacity(0.35))
                            .clipShape(Capsule())
                    }
                    RuleMark(y: .value("Average", avg))
                        .foregroundStyle(Color(white: 1, opacity: 0.25))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(Theme.hairline)
                        AxisValueLabel().foregroundStyle(Theme.secondary).font(.system(size: 10))
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            .foregroundStyle(Theme.secondary).font(.system(size: 10))
                    }
                }
                .frame(height: 130)
            }
        }
    }
}

/// kWh and estimated cost, this month vs. last.
private struct MonthlyEnergy: View {
    let weeks: [WeekBucket]
    let trips: [EVTripSummary]
    let price: Double

    var body: some View {
        let cal = Calendar.current
        let rest = weeks.filter { !cal.isDate($0.start, equalTo: .now, toGranularity: .month) }
        // Count this month's trips themselves, so it matches the recap (weeks straddle months).
        let month = MonthRecap.make(month: .now, all: trips, price: price)
        let kwh = month.kwh
        let miles = month.miles
        let regen = weeks.reduce(0) { $0 + $1.regenKwh }
        let restWeeks = max(rest.filter { $0.kwh > 0 }.count, 1)
        let typicalWeek = rest.reduce(0) { $0 + $1.kwh } / Double(restWeeks)

        Tile {
            VStack(alignment: .leading, spacing: 16) {
                Caption(Date.now.formatted(.dateTime.month(.wide)))
                HStack {
                    stat(Int(miles).formatted(), "miles")
                    Spacer()
                    stat(Int(kwh).formatted(), "kWh")
                    Spacer()
                    stat((kwh * price).formatted(.currency(code: "USD").precision(.fractionLength(0))), "est. cost")
                }
                Divider().overlay(Theme.hairline)
                row("Typical week", "\(Int(typicalWeek)) kWh · \((typicalWeek * price).formatted(.currency(code: "USD").precision(.fractionLength(0))))")
                row("Regen recovered", "\(regen.formatted(.number.precision(.fractionLength(1)))) kWh · 8 weeks")
                row("vs. gas car", gasSaving(miles: miles, kwh: kwh))
            }
        }
    }

    /// What the same miles would have cost at 28 mpg and $3.60/gal.
    private func gasSaving(miles: Double, kwh: Double) -> String {
        let gas = miles / 28 * 3.60
        let saved = gas - kwh * price
        return saved > 0 ? "saved ~\(saved.formatted(.currency(code: "USD").precision(.fractionLength(0))))" : "—"
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 24, weight: .light))
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Theme.secondary)
            Spacer()
            Text(value)
        }
        .font(.system(size: 14))
    }
}

/// Best/longest trips in the history Hyundai keeps.
private struct TripRecords: View {
    let trips: [EVTripSummary]

    var body: some View {
        let real = trips.filter { $0.distance.length > 1 && $0.totalEnergyUsed > 0 }
        let best = real.max { eff($0) < eff($1) }
        let longest = trips.max { miles($0) < miles($1) }
        let avgTrip = trips.isEmpty ? 0 : trips.reduce(0) { $0 + miles($1) } / Double(trips.count)

        Tile {
            VStack(alignment: .leading, spacing: 12) {
                Caption("Records")
                if let best { record("leaf.fill", "Most efficient", "\(eff(best).formatted(.number.precision(.fractionLength(1)))) mi/kWh", best.startDate) }
                if let longest { record("road.lanes", "Longest trip", "\(miles(longest).formatted(.number.precision(.fractionLength(1)))) mi", longest.startDate) }
                record("point.topleft.down.to.point.bottomright.curvepath", "Average trip",
                       "\(avgTrip.formatted(.number.precision(.fractionLength(1)))) mi", nil)
            }
        }
    }

    private func miles(_ t: EVTripSummary) -> Double { t.distance.units.convert(t.distance.length, to: .miles) }
    private func eff(_ t: EVTripSummary) -> Double { miles(t) / max(Double(t.totalEnergyUsed) / 1000, 0.01) }

    private func record(_ icon: String, _ title: String, _ value: String, _ date: Date?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(Theme.accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 14))
                if let date {
                    Text(date.formatted(.dateTime.month(.abbreviated).day()))
                        .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
            }
            Spacer()
            Text(value).font(.system(size: 15, weight: .medium))
        }
    }
}
