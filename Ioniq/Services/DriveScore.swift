import SwiftUI
import BetterBlueKit

/// 0–100 for one trip, judged against your own driving, not an EPA number.
///   Efficiency  60 pts: mi/kWh vs. your median trip (median ≈ 40, +30% ≈ 60)
///   Regen       25 pts: share of energy won back by regen (25%+ = full marks)
///   Speed       15 pts: full under 75 mph top speed, none by 90
struct DriveScore {
    let total: Int
    let efficiency: Int
    let regen: Int
    let speed: Int

    static func make(_ trip: EVTripSummary, baseline: Double) -> DriveScore {
        let miles = trip.distance.units.convert(trip.distance.length, to: .miles)
        let kwh = max(Double(trip.totalEnergyUsed) / 1000, 0.01)
        let ratio = baseline > 0 ? (miles / kwh) / baseline : 1
        let eff = clamp(40 + (ratio - 1) * 100, 0, 60)
        let regenShare = Double(trip.regenEnergy) / Double(max(trip.totalEnergyUsed, 1))
        let regen = clamp(regenShare / 0.25, 0, 1) * 25
        let speed = clamp((90 - trip.maxSpeed) / 15, 0, 1) * 15
        return DriveScore(total: Int((eff + regen + speed).rounded()),
                          efficiency: Int(eff.rounded()), regen: Int(regen.rounded()), speed: Int(speed.rounded()))
    }

    /// Your median mi/kWh over trips of a mile or more.
    static func baseline(_ trips: [EVTripSummary]) -> Double {
        let effs = trips.compactMap { t -> Double? in
            let miles = t.distance.units.convert(t.distance.length, to: .miles)
            guard miles >= 1, t.totalEnergyUsed > 0 else { return nil }
            return miles / (Double(t.totalEnergyUsed) / 1000)
        }.sorted()
        return effs.isEmpty ? 3.5 : effs[effs.count / 2]
    }

    var tint: Color { total >= 80 ? Theme.accent : total >= 60 ? .white : Theme.warm }

    /// One line on what would have helped most.
    var tip: String {
        let gaps = [(60 - efficiency, "Gentler starts and steadier speeds would stretch your range most."),
                    (25 - regen, "Lift off earlier before stops to let regen do the braking."),
                    (15 - speed, "Your top speed cost you; efficiency drops fast above 75 mph.")]
        guard let worst = gaps.max(by: { $0.0 < $1.0 }), worst.0 > 4 else { return "Smooth, efficient drive. Nicely done." }
        return worst.1
    }

    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(max(v, lo), hi) }
}

/// The small ring with the score, for trip rows.
struct ScoreRing: View {
    let score: DriveScore
    var size: CGFloat = 34

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.08), lineWidth: 3)
            Circle().trim(from: 0, to: Double(score.total) / 100)
                .stroke(score.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(score.total)")
                .font(.system(size: size * 0.36, weight: .semibold)).monospacedDigit()
        }
        .frame(width: size, height: size)
    }
}
