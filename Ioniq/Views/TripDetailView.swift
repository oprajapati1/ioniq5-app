import SwiftUI
import BetterBlueKit

/// One trip: distance, efficiency, and where the battery went.
/// Hyundai's trip data has no GPS route, so there's no map line here.
struct TripDetailView: View {
    let trip: EVTripSummary
    let score: DriveScore
    @Environment(\.dismiss) private var dismiss

    private var miles: Double { trip.distance.units.convert(trip.distance.length, to: .miles) }
    private var kwh: Double { Double(trip.totalEnergyUsed) / 1000 }

    private var parts: [(name: String, wh: Int, color: Color)] {
        [("Driving", trip.drivetrainEnergy, Theme.accent),
         ("Climate", trip.climateEnergy, Theme.warm),
         ("Accessories", trip.accessoriesEnergy, Theme.cool),
         ("Battery care", trip.batteryCareEnergy, Color(white: 0.45))]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(trip.startDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(.system(size: 22, weight: .semibold))
                        Text("\(trip.startDate.formatted(date: .omitted, time: .shortened)) · \(trip.formattedDuration)")
                            .font(.system(size: 14)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                            .frame(width: 30, height: 30).background(Theme.card, in: Circle())
                    }
                    .foregroundStyle(Theme.secondary)
                }
                .padding(.top, 22)

                // headline numbers
                HStack(alignment: .lastTextBaseline) {
                    big(miles.formatted(.number.precision(.fractionLength(1))), "mi")
                    Spacer()
                    big(trip.efficiency(in: .miles).formatted(.number.precision(.fractionLength(1))), "mi/kWh", tint: Theme.accent)
                }
                .padding(.top, 28)

                scoreTile.padding(.top, 24)

                // where the energy went
                Tile {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Caption("Energy used")
                            Spacer()
                            Text("\(kwh.formatted(.number.precision(.fractionLength(1)))) kWh")
                                .font(.system(size: 15, weight: .medium))
                        }
                        GeometryReader { geo in
                            let total = Double(max(parts.reduce(0) { $0 + $1.wh }, 1))
                            HStack(spacing: 2) {
                                ForEach(parts, id: \.name) { part in
                                    Capsule().fill(part.color)
                                        .frame(width: max(geo.size.width * Double(part.wh) / total - 2, 0))
                                }
                            }
                        }
                        .frame(height: 8)
                        VStack(spacing: 0) {
                            ForEach(parts, id: \.name) { part in
                                HStack {
                                    Circle().fill(part.color).frame(width: 8, height: 8)
                                    Text(part.name)
                                    Spacer()
                                    Text(energy(part.wh)).foregroundStyle(Theme.secondary).monospacedDigit()
                                }
                                .font(.system(size: 15))
                                .padding(.vertical, 9)
                            }
                        }
                    }
                }
                .padding(.top, 26)

                // regen + speed
                HStack(spacing: 10) {
                    smallTile("Regen recovered", energy(trip.regenEnergy), Theme.accent)
                    smallTile("Avg speed", "\(Int(trip.avgSpeed)) mph", .white)
                    smallTile("Top speed", "\(Int(trip.maxSpeed)) mph", .white)
                }
                .padding(.top, 10)

                Text("Hyundai shares energy and speed for each trip, but not the route you drove.")
                    .font(.system(size: 12)).foregroundStyle(Color(white: 0.4))
                    .padding(.top, 18)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
    }

    private var scoreTile: some View {
        Tile {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    ScoreRing(score: score, size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Drive score").font(.system(size: 17, weight: .semibold))
                        Text(score.tip).font(.system(size: 13)).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                part("Efficiency", score.efficiency, of: 60, note: "vs. your usual trip")
                part("Regen", score.regen, of: 25, note: "energy won back")
                part("Speed", score.speed, of: 15, note: "top \(Int(trip.maxSpeed)) mph")
            }
        }
    }

    private func part(_ name: String, _ value: Int, of max: Int, note: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(name).font(.system(size: 14))
                Text(note).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                Spacer()
                Text("\(value)/\(max)").font(.system(size: 13)).foregroundStyle(Theme.secondary).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule().fill(score.tint).frame(width: geo.size.width * Double(value) / Double(max))
                }
            }
            .frame(height: 4)
        }
    }

    private func energy(_ wh: Int) -> String {
        wh >= 1000 ? "\((Double(wh) / 1000).formatted(.number.precision(.fractionLength(1)))) kWh" : "\(wh) Wh"
    }

    private func big(_ value: String, _ unit: String, tint: Color = .white) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 5) {
            Text(value).font(.system(size: 44, weight: .light)).foregroundStyle(tint)
            Text(unit).font(.system(size: 15)).foregroundStyle(Theme.secondary)
        }
    }

    private func smallTile(_ label: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(size: 17, weight: .regular)).foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
