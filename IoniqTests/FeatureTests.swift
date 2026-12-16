import Foundation
import Testing
import BetterBlueKit
@testable import Ioniq

@Suite("Widget buttons")
struct WidgetButtonTests {
    private let december = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 9))!
    private let july = Calendar.current.date(from: DateComponents(year: 2026, month: 7, day: 16, hour: 9))!

    @Test func aLockedCarOffersUnlockThatOnlyOpensTheApp() {
        let buttons = WidgetButton.resolve(for: Fixtures.car(locked: true, reportedAt: december),
                                           small: false, now: december)
        #expect(buttons.first?.kind == .openCar)
        #expect(buttons.first?.title == "Unlock")
    }

    @Test func anUnlockedCarOffersLock() {
        let buttons = WidgetButton.resolve(for: Fixtures.car(locked: false, reportedAt: december),
                                           small: false, now: december)
        #expect(buttons.first?.kind == .run(.lock))
    }

    @Test func mediumShowsBothPresetsWithTheirTemperatures() {
        let buttons = WidgetButton.resolve(for: Fixtures.car(reportedAt: december), small: false, now: december)
        #expect(buttons.map(\.kind) == [.openCar, .run(.warmUp), .run(.coolDown)])
        #expect(buttons[1].title == "72°")
        #expect(buttons[2].title == "68°")
    }

    @Test func smallPicksThePresetForTheSeason() {
        let winter = WidgetButton.resolve(for: Fixtures.car(reportedAt: december), small: true, now: december)
        #expect(winter.map(\.kind) == [.openCar, .run(.warmUp)])
        let summer = WidgetButton.resolve(for: Fixtures.car(reportedAt: july), small: true, now: july)
        #expect(summer.map(\.kind) == [.openCar, .run(.coolDown)])
    }

    @Test func climateOnOffersStop() {
        let buttons = WidgetButton.resolve(for: Fixtures.car(climateOn: true, reportedAt: december.addingTimeInterval(-300)),
                                           small: true, now: december)
        #expect(buttons.last?.kind == .run(.stopClimate))
    }

    @Test func anOldClimateOnIsTreatedAsFinished() {
        let buttons = WidgetButton.resolve(for: Fixtures.car(climateOn: true, reportedAt: december.addingTimeInterval(-3600)),
                                           small: false, now: december)
        #expect(!buttons.contains { $0.kind == .run(.stopClimate) })
    }

    @Test func widgetActionsMapToCommands() {
        #expect(WidgetCarAction.lock.command == .lock)
        #expect(WidgetCarAction.warmUp.command == .climateStart)
        #expect(WidgetCarAction.coolDown.command == .climateStart)
        #expect(WidgetCarAction.stopClimate.command == .climateStop)
    }
}

@Suite("Status and settings")
@MainActor
struct StatusTests {
    @Test func snapshotIsBuiltFromHyundaisStatus() {
        let status = DemoData.status
        let car = CarSnapshot(status: status, model: "IONIQ 5", isDemo: true)
        #expect(car.percent == 84)
        #expect(car.rangeMiles == 169)
        #expect(car.locked)
        #expect(car.charging)
        #expect(car.limit == 90)
        #expect(car.statusDate == status.lastUpdated)
        // 48 minutes left, counted from when the car reported.
        #expect(car.chargeDone == status.lastUpdated.addingTimeInterval(48 * 60))
    }

    @Test func snapshotPrefersTheCarsReportTime() {
        var status = DemoData.status
        let reported = Date.now.addingTimeInterval(-600)
        status.syncDate = reported
        #expect(CarSnapshot(status: status, model: nil, isDemo: false).statusDate == reported)
    }

    @Test func snapshotsFromOlderAppVersionsStillDecode() throws {
        // Saved before the widget got preset temperatures.
        let old = #"{"model":"IONIQ 5","percent":80,"rangeMiles":160,"locked":true,"charging":false,"pluggedIn":false,"chargeKW":0,"climateOn":false,"statusDate":0,"isDemo":false}"#
        let car = try JSONDecoder().decode(CarSnapshot.self, from: Data(old.utf8))
        #expect(car.percent == 80)
        #expect(car.warmUpF == nil)
    }

    @Test func climatePresetBecomesHyundaiOptions() {
        let preset = ClimatePreset(name: "Winter", temperatureF: 72, minutes: 15, frontDefrost: true,
                                   rearDefrost: true, driverSeatHeat: 2, passengerSeatHeat: 1)
        let options = VehicleStore.climateOptions(for: preset)
        #expect(options.temperature.value == 72)
        #expect(options.temperature.units == .fahrenheit)
        #expect(options.duration == 15)
        #expect(options.defrost)
        #expect(options.rearDefrost == true)
        #expect(options.frontLeftSeat == 2)
        #expect(options.frontRightSeat == 1)
        #expect(options.steeringWheel == 0)
    }
}

@Suite("Drive score")
struct DriveScoreTests {
    @Test func anAverageTripScoresAroundTheMiddle() {
        let trip = Fixtures.trip(miles: 10, kwh: 10 / 3.5, regenShare: 0, maxSpeed: 95)
        let score = DriveScore.make(trip, baseline: 3.5)
        #expect(score.efficiency == 40)
        #expect(score.regen == 0)
        #expect(score.speed == 0)
        #expect(score.total == 40)
    }

    @Test func aGreatTripMaxesOut() {
        let trip = Fixtures.trip(miles: 10, kwh: 10 / 5.0, regenShare: 0.3, maxSpeed: 60)
        let score = DriveScore.make(trip, baseline: 3.5)
        #expect(score.efficiency == 60)
        #expect(score.regen == 25)
        #expect(score.speed == 15)
        #expect(score.total == 100)
        #expect(score.tip == "Smooth, efficient drive. Nicely done.")
    }

    @Test func scoresNeverGoBelowZero() {
        let trip = Fixtures.trip(miles: 1, kwh: 5, regenShare: 0, maxSpeed: 120)
        let score = DriveScore.make(trip, baseline: 4)
        #expect(score.total >= 0)
        #expect(score.efficiency == 0)
    }

    @Test func theTipPointsAtTheBiggestGap() {
        let fastTrip = Fixtures.trip(miles: 10, kwh: 10 / 4.6, regenShare: 0.3, maxSpeed: 95)
        #expect(DriveScore.make(fastTrip, baseline: 3.5).tip.contains("75 mph"))
    }

    @Test func baselineIsTheMedianOfRealTrips() {
        let trips = [3.0, 4.0, 5.0].map { Fixtures.trip(miles: 10, kwh: 10 / $0) }
            + [Fixtures.trip(miles: 0.3, kwh: 1)]   // too short to count
        #expect(abs(DriveScore.baseline(trips) - 4.0) < 0.001)
        #expect(DriveScore.baseline([]) == 3.5)
    }
}

@Suite("Monthly recap")
struct MonthlyRecapTests {
    private let cal = Calendar.current
    private func day(_ month: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    @Test func totalsCountOnlyTheMonthsTrips() {
        let trips = [
            Fixtures.trip(miles: 20, kwh: 5, start: day(12, 2)),
            Fixtures.trip(miles: 10, kwh: 3, start: day(12, 9)),
            Fixtures.trip(miles: 99, kwh: 30, start: day(11, 20)),
        ]
        let recap = MonthRecap.make(month: day(12, 1), all: trips, price: 0.2)
        #expect(recap.trips.count == 2)
        #expect(abs(recap.miles - 30) < 0.001)
        #expect(abs(recap.kwh - 8) < 0.001)
        #expect(abs(recap.cost - 1.6) < 0.001)
        #expect(abs(recap.efficiency - 30.0 / 8) < 0.001)
        #expect(recap.previousEfficiency.map { abs($0 - 3.3) < 0.001 } == true)
        #expect(recap.longest?.distance.length == 20)
    }

    @Test func savingsVsGasAreNeverNegative() {
        let recap = MonthRecap.make(month: day(12, 1), all: [Fixtures.trip(miles: 1, kwh: 50, start: day(12, 3))],
                                    price: 1)
        #expect(recap.gasSaved == 0)
        #expect(recap.co2AvoidedKg == 0)
    }

    @Test func anEmptyMonthIsAllZeros() {
        let recap = MonthRecap.make(month: day(6, 1), all: [], price: 0.17)
        #expect(recap.miles == 0)
        #expect(recap.trips.isEmpty)
        #expect(recap.best == nil)
    }
}
