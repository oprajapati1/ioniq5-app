import Foundation
import Testing
import BetterBlueKit
@testable import Ioniq

/// The rules that protect the 12V battery and the Bluelink PIN.
@Suite("12V and PIN safety", .serialized)
@MainActor
final class SafetyTests {
    // Tests run inside the app, so leave nothing behind for it.
    init() { Fixtures.resetDefaults() }
    deinit { Fixtures.resetDefaults() }

    // MARK: Waking the car

    @Test func wakingIsAllowedWhenNothingWokeTheCarRecently() {
        #expect(LiveReads.allowed())
        LiveReads.record(at: .now.addingTimeInterval(-LiveReads.cooldown - 1))
        #expect(LiveReads.allowed())
    }

    @Test func wakingIsBlockedForFifteenMinutesAfterAnyAttempt() {
        LiveReads.record(at: .now.addingTimeInterval(-60))
        #expect(!LiveReads.allowed())
        #expect(LiveReads.cooldown == 15 * 60)
    }

    @Test func theCooldownSurvivesRestartingTheApp() {
        LiveReads.record(at: .now.addingTimeInterval(-120))
        let freshStore = VehicleStore()   // a new launch reads the saved time
        #expect(!freshStore.canRefreshFromCar)
        #expect(freshStore.nextLiveRefreshAllowed > .now)
    }

    @Test func aTimedOutRefreshStillCountsTowardTheCooldown() async {
        let store = VehicleStore()
        await store.startDemo()
        #expect(store.canRefreshFromCar)
        await store.refreshFromCar()
        #expect(!store.canRefreshFromCar)
        #expect(LiveReads.last != nil)
    }

    @Test func twelveVoltLowThreshold() {
        var status = DemoData.status
        status.battery12V = 59
        #expect(TwelveVolt.isLow(status))
        status.battery12V = 60
        #expect(!TwelveVolt.isLow(status))
        status.battery12V = 0          // "not reported", not "empty"
        #expect(!TwelveVolt.isLow(status))
        status.battery12V = nil
        #expect(!TwelveVolt.isLow(status))
        #expect(!TwelveVolt.isLow(nil))
    }

    // MARK: Left-open reminder

    @Test func reminderListsEverythingLeftOpen() {
        var status = DemoData.status
        #expect(UnlockReminder.problems(status).isEmpty)
        status.lockStatus = .unlocked
        status.trunkOpen = true
        status.doorOpen = .init(frontLeft: false, frontRight: true, backLeft: false, backRight: false)
        status.hoodOpen = true
        #expect(UnlockReminder.problems(status) ==
                ["is unlocked", "has a door open", "has the trunk open", "has the hood open"])
    }

    @Test func reminderUsesTheSavedStatusInsteadOfWakingWhenTheCarAlreadyReported() async {
        var parked = DemoData.status
        parked.lockStatus = .unlocked
        parked.syncDate = .now.addingTimeInterval(-20 * 60)
        UnlockReminder.sync(parked, minutes: 10)
        let car = FakeService(parked)
        car.current.lockStatus = .locked
        car.current.syncDate = .now      // you locked it from the app since
        let fresh = await UnlockReminder.verifyIfDue(service: car, status: parked, minutes: 10)
        #expect(fresh?.lockStatus == .locked)
        #expect(car.liveReads == 0)
    }

    @Test func reminderWakesTheCarAtMostOncePerStop() async {
        var parked = DemoData.status
        parked.lockStatus = .unlocked
        parked.syncDate = .now.addingTimeInterval(-20 * 60)
        UnlockReminder.sync(parked, minutes: 10)
        let car = FakeService(parked)   // never reports anything newer
        _ = await UnlockReminder.verifyIfDue(service: car, status: parked, minutes: 10)
        #expect(car.liveReads == 1)
        LiveReads.record(at: .distantPast)   // even with the cooldown over…
        _ = await UnlockReminder.verifyIfDue(service: car, status: parked, minutes: 10)
        #expect(car.liveReads == 1)         // …the same stop is never checked twice
    }

    @Test func reminderNeverWakesTheCarOnALow12V() async {
        var parked = DemoData.status
        parked.lockStatus = .unlocked
        parked.battery12V = 50
        parked.syncDate = .now.addingTimeInterval(-20 * 60)
        UnlockReminder.sync(parked, minutes: 10)
        let car = FakeService(parked)
        #expect(await UnlockReminder.verifyIfDue(service: car, status: parked, minutes: 10) == nil)
        #expect(car.liveReads == 0)
    }

    @Test func reminderRespectsTheWakeCooldown() async {
        var parked = DemoData.status
        parked.lockStatus = .unlocked
        parked.syncDate = .now.addingTimeInterval(-20 * 60)
        UnlockReminder.sync(parked, minutes: 10)
        LiveReads.record(at: .now)   // you just pressed Refresh from car
        let car = FakeService(parked)
        #expect(await UnlockReminder.verifyIfDue(service: car, status: parked, minutes: 10) == nil)
        #expect(car.liveReads == 0)
    }

    // MARK: PIN guard

    @Test func aWrongPinBlocksEveryLaterCommand() throws {
        try PinGuard.check()
        let error = PinGuard.record(APIError.invalidPin("Invalid PIN, 2 attempts remaining"))
        #expect(error is PinError)
        #expect(throws: PinError.self) { try PinGuard.check() }
        PinGuard.clear()
        try PinGuard.check()
    }

    @Test func aLockedPinRemembersWhenItUnlocks() {
        let error = PinGuard.record(APIError(message: "Authentication expired: ID-M_PIN_603", apiName: "test"))
        #expect(error is PinError)
        let until = try? #require(PinGuard.lockedUntil)
        #expect(until.map { $0 > .now.addingTimeInterval(4 * 60) } == true)
    }

    @Test func otherErrorsPassThroughUntouched() throws {
        let error = PinGuard.record(APIError(message: "Server error", apiName: "test"))
        #expect(!(error is PinError))
        try PinGuard.check()
    }

    @Test func blockedCommandsNeverReachHyundai() async {
        _ = PinGuard.record(APIError.invalidPin("Invalid PIN"))
        let car = FakeService()
        await #expect(throws: PinError.self) {
            try await CommandRunner.run(.lock, as: .lock, service: LiveGuarded(car), isDemo: true)
        }
        #expect(car.sent == 0)
    }
}

/// Like the live service: checks the PIN guard before sending.
@MainActor
private struct LiveGuarded: VehicleService {
    let inner: FakeService
    init(_ inner: FakeService) { self.inner = inner }
    func signIn() async throws -> Vehicle { try await inner.signIn() }
    func status(cached: Bool) async throws -> VehicleStatus { try await inner.status(cached: cached) }
    func send(_ command: VehicleCommand) async throws {
        try PinGuard.check()
        try await inner.send(command)
    }
    func trips() async throws -> [EVTripSummary] { [] }
}
