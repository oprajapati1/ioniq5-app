import SwiftUI
import BetterBlueKit

// MARK: - Numbers

/// One month of driving, from Hyundai's trip summaries.
struct MonthRecap {
    let month: Date
    let trips: [EVTripSummary]
    let miles: Double
    let kwh: Double
    let regenKwh: Double
    let hours: Double
    let efficiency: Double
    let previousEfficiency: Double?
    let averageScore: Int
    let best: (trip: EVTripSummary, score: DriveScore)?
    let longest: EVTripSummary?
    let busiestDay: String?
    let price: Double

    var cost: Double { kwh * price }
    /// Same miles at 28 mpg and $3.60/gal.
    var gasSaved: Double { max(miles / 28 * 3.60 - cost, 0) }
    /// 8.89 kg CO₂ per gallon of gas vs. ~0.37 kg per kWh on the US grid.
    var co2AvoidedKg: Double { max(miles / 28 * 8.89 - kwh * 0.37, 0) }
    var regenMiles: Double { regenKwh * efficiency }
    var title: String { month.formatted(.dateTime.month(.wide)) }
    var isCurrent: Bool { Calendar.current.isDate(month, equalTo: .now, toGranularity: .month) }

    static func miles(_ t: EVTripSummary) -> Double { t.distance.units.convert(t.distance.length, to: .miles) }

    static func make(month: Date, all: [EVTripSummary], price: Double) -> MonthRecap {
        let cal = Calendar.current
        let inMonth = all.filter { cal.isDate($0.startDate, equalTo: month, toGranularity: .month) }
        let prevMonth = cal.date(byAdding: .month, value: -1, to: month)!
        let prev = all.filter { cal.isDate($0.startDate, equalTo: prevMonth, toGranularity: .month) }
        func eff(_ ts: [EVTripSummary]) -> Double? {
            let kwh = ts.reduce(0) { $0 + Double($1.totalEnergyUsed) / 1000 }
            return kwh > 0.5 ? ts.reduce(0) { $0 + miles($1) } / kwh : nil
        }
        let baseline = DriveScore.baseline(all)
        let scored = inMonth.filter { miles($0) >= 1 }.map { ($0, DriveScore.make($0, baseline: baseline)) }
        let weekdays = Dictionary(grouping: inMonth) { cal.component(.weekday, from: $0.startDate) }
        let busiest = weekdays.max { $0.value.count < $1.value.count }?.key
        return MonthRecap(
            month: cal.dateInterval(of: .month, for: month)!.start,
            trips: inMonth,
            miles: inMonth.reduce(0) { $0 + miles($1) },
            kwh: inMonth.reduce(0) { $0 + Double($1.totalEnergyUsed) / 1000 },
            regenKwh: inMonth.reduce(0) { $0 + Double($1.regenEnergy) / 1000 },
            hours: inMonth.reduce(0) { $0 + Double($1.duration.components.seconds) / 3600 },
            efficiency: eff(inMonth) ?? 0,
            previousEfficiency: eff(prev),
            averageScore: scored.isEmpty ? 0 : scored.reduce(0) { $0 + $1.1.total } / scored.count,
            best: scored.max { $0.1.total < $1.1.total }.map { (trip: $0.0, score: $0.1) },
            longest: inMonth.max { miles($0) < miles($1) },
            busiestDay: busiest.map { cal.weekdaySymbols[$0 - 1] + "s" },
            price: price
        )
    }

    /// Months that have trips, newest first.
    static func months(_ all: [EVTripSummary]) -> [Date] {
        let cal = Calendar.current
        let starts = Set(all.compactMap { cal.dateInterval(of: .month, for: $0.startDate)?.start })
        return starts.sorted(by: >)
    }

    /// Last month during the first week of a new one, otherwise this month so far.
    static func featured(_ all: [EVTripSummary]) -> Date? {
        let list = months(all)
        guard let newest = list.first else { return nil }
        let cal = Calendar.current
        if cal.component(.day, from: .now) <= 7, list.count > 1,
           cal.isDate(newest, equalTo: .now, toGranularity: .month) { return list[1] }
        return newest
    }
}

// MARK: - Banner (Charge tab)

struct RecapBanner: View {
    @Environment(VehicleStore.self) private var store
    @State private var open = false

    var body: some View {
        if let month = MonthRecap.featured(store.trips) {
            let recap = MonthRecap.make(month: month, all: store.trips, price: store.settings.pricePerKWh)
            Button { open = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 40, height: 40)
                        .background(Theme.accent.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(recap.isCurrent ? "\(recap.title) so far" : "Your \(recap.title) recap")
                            .font(.system(size: 16, weight: .semibold))
                        Text("\(Int(recap.miles).formatted()) mi · \(recap.efficiency.formatted(.number.precision(.fractionLength(1)))) mi/kWh · saved \(recap.gasSaved.formatted(.currency(code: "USD").precision(.fractionLength(0))))")
                            .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(white: 0.3))
                }
                .padding(16)
                .background(
                    LinearGradient(colors: [Theme.cardHighlight.opacity(0.55), Theme.card],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: 22))
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $open) {
                RecapView(start: month)
                    .presentationBackground(Theme.background)
            }
        }
    }
}

// MARK: - Recap screen

struct RecapView: View {
    @Environment(VehicleStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var start: Date

    var body: some View {
        let months = MonthRecap.months(store.trips)
        let r = MonthRecap.make(month: start, all: store.trips, price: store.settings.pricePerKWh)
        ScrollView {
            VStack(spacing: 14) {
                header(r, months: months)
                hero(r)
                HStack(spacing: 14) {
                    card("Energy", "\(Int(r.kwh))", "kWh", "~\(r.cost.formatted(.currency(code: "USD").precision(.fractionLength(0)))) to charge")
                    card("vs. gas car", r.gasSaved.formatted(.currency(code: "USD").precision(.fractionLength(0))), "saved",
                         "\(Int(r.co2AvoidedKg)) kg CO₂ avoided")
                }
                efficiency(r)
                regen(r)
                if let best = r.best { bestDrive(best.trip, best.score, average: r.averageScore) }
                HStack(spacing: 14) {
                    if let longest = r.longest {
                        card("Longest drive", MonthRecap.miles(longest).formatted(.number.precision(.fractionLength(0))), "mi",
                             longest.startDate.formatted(.dateTime.month(.abbreviated).day()))
                    }
                    if let day = r.busiestDay {
                        card("You drive most on", day, "", "\(r.trips.count) trips this month")
                    }
                }
                ShareLink(item: shareImage(r), preview: SharePreview("\(r.title) recap", image: shareImage(r))) {
                    Label("Share recap", systemImage: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Theme.card, in: .capsule)
                }
                .foregroundStyle(.white)
                .padding(.top, 6)
                Text("Estimates use your electricity price, a 28 mpg gas car at $3.60/gal, and the US average grid.")
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
    }

    // MARK: pieces

    private func header(_ r: MonthRecap, months: [Date]) -> some View {
        let i = months.firstIndex(of: r.month)
        return VStack(spacing: 4) {
            HStack {
                Button { if let i, i + 1 < months.count { start = months[i + 1] } } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(i.map { $0 + 1 >= months.count } ?? true)
                .opacity((i.map { $0 + 1 >= months.count } ?? true) ? 0.25 : 1)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                        .frame(width: 30, height: 30).background(Theme.card, in: Circle())
                }
                .foregroundStyle(Theme.secondary)
                Spacer()
                Button { if let i, i > 0 { start = months[i - 1] } } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled((i ?? 0) == 0)
                .opacity((i ?? 0) == 0 ? 0.25 : 1)
            }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.top, 20)

            Text(r.isCurrent ? "SO FAR" : "RECAP")
                .font(.system(size: 12, weight: .semibold)).tracking(2)
                .foregroundStyle(Theme.accent)
                .padding(.top, 10)
            Text(r.title).font(.system(size: 40, weight: .bold))
            Image("IONIQ5").resizable().scaledToFit().frame(height: 110).padding(.top, 4)
        }
    }

    private func hero(_ r: MonthRecap) -> some View {
        Tile {
            VStack(spacing: 4) {
                Text(Int(r.miles).formatted())
                    .font(.system(size: 64, weight: .light)).monospacedDigit()
                Text("miles driven").foregroundStyle(Theme.secondary)
                Text("\(r.trips.count) trips · \(r.hours.formatted(.number.precision(.fractionLength(0)))) hours behind the wheel")
                    .font(.system(size: 13)).foregroundStyle(Theme.secondary).padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func efficiency(_ r: MonthRecap) -> some View {
        Tile {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Caption("Efficiency")
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(r.efficiency.formatted(.number.precision(.fractionLength(1))))
                            .font(.system(size: 34, weight: .light))
                        Text("mi/kWh").foregroundStyle(Theme.secondary)
                    }
                }
                Spacer()
                if let prev = r.previousEfficiency, r.efficiency > 0 {
                    let change = (r.efficiency / prev - 1) * 100
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(change >= 0 ? "+" : "")\(Int(change.rounded()))%")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(change >= 0 ? Theme.accent : Theme.warm)
                        Text("vs. last month").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                    }
                }
            }
        }
    }

    private func regen(_ r: MonthRecap) -> some View {
        Tile {
            HStack(spacing: 14) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 22)).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Regen gave you \(Int(r.regenMiles)) free miles")
                        .font(.system(size: 16, weight: .semibold))
                    Text("\(r.regenKwh.formatted(.number.precision(.fractionLength(1)))) kWh won back from braking")
                        .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                }
                Spacer()
            }
        }
    }

    private func bestDrive(_ trip: EVTripSummary, _ score: DriveScore, average: Int) -> some View {
        Tile {
            HStack(spacing: 14) {
                ScoreRing(score: score, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Best drive").font(.system(size: 16, weight: .semibold))
                    Text("\(trip.startDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())) · \(MonthRecap.miles(trip).formatted(.number.precision(.fractionLength(1)))) mi at \(trip.efficiency(in: .miles).formatted(.number.precision(.fractionLength(1)))) mi/kWh")
                        .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                    Text("Your average score: \(average)")
                        .font(.system(size: 13)).foregroundStyle(Theme.secondary)
                }
                Spacer()
            }
        }
    }

    private func card(_ title: String, _ value: String, _ unit: String, _ note: String) -> some View {
        Tile {
            VStack(alignment: .leading, spacing: 4) {
                Caption(title)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value).font(.system(size: 26, weight: .light)).lineLimit(1).minimumScaleFactor(0.6)
                    if !unit.isEmpty { Text(unit).foregroundStyle(Theme.secondary) }
                }
                Text(note).font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func shareImage(_ r: MonthRecap) -> Image {
        let renderer = ImageRenderer(content: ShareCard(recap: r, model: store.vehicle?.model ?? "IONIQ 5"))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) } ?? Image(systemName: "car")
    }
}

/// The image you share: one square card.
private struct ShareCard: View {
    let recap: MonthRecap
    let model: String

    var body: some View {
        VStack(spacing: 10) {
            Text("\(model.uppercased()) · \(recap.title.uppercased())")
                .font(.system(size: 11, weight: .semibold)).tracking(2)
                .foregroundStyle(Theme.accent)
            Image("IONIQ5").resizable().scaledToFit().frame(height: 90)
            Text(Int(recap.miles).formatted()).font(.system(size: 52, weight: .light))
            Text("miles driven").font(.system(size: 13)).foregroundStyle(Theme.secondary)
            HStack(spacing: 22) {
                stat(recap.efficiency.formatted(.number.precision(.fractionLength(1))), "mi/kWh")
                stat(recap.gasSaved.formatted(.currency(code: "USD").precision(.fractionLength(0))), "saved vs gas")
                stat("\(Int(recap.regenMiles))", "regen miles")
            }
            .padding(.top, 8)
        }
        .padding(28)
        .frame(width: 360, height: 360)
        .background(Theme.background)
        .foregroundStyle(.white)
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.system(size: 20, weight: .medium))
            Text(l).font(.system(size: 11)).foregroundStyle(Theme.secondary)
        }
    }
}
