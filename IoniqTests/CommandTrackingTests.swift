import Foundation
import Testing
import BetterBlueKit
@testable import Ioniq

@Suite("Following a command to the car", .serialized)
@MainActor
final class CommandTrackingTests {
    // Tests run inside the app, so leave nothing behind for it.
    init() { Fixtures.resetDefaults() }
    deinit { Fixtures.resetDefaults() }

    // MARK: Which status counts as confirmation

    @Test func lockIsConfirmedByALockedReportAfterTheCommand() {
        let sent = Date.now
        let progress = CommandProgress(command: .lock, phase: .waiting, at: sent)
        #expect(progress.isConfirmed(by: Fixtures.car(locked: true, reportedAt: sent.addingTimeInterval(20))))
    }

    @Test func aReportThatStillShowsTheOldStateIsNotConfirmation() {
        let progress = CommandProgress(command: .lock, phase: .waiting)
        #expect(!progress.isConfirmed(by: Fixtures.car(locked: false, reportedAt: .now)))
    }

    @Test func aReportFromBeforeTheCommandIsNotConfirmation() {
        // The car said "locked" an hour ago; that says nothing about this command.
        let progress = CommandProgress(command: .lock, phase: .waiting)
        #expect(!progress.isConfirmed(by: Fixtures.car(locked: true, reportedAt: .now.addingTimeInterval(-3600))))
    }

    @Test func aSmallClockDifferenceIsTolerated() {
        let progress = CommandProgress(command: .lock, phase: .waiting)
        #expect(progress.isConfirmed(by: Fixtures.car(locked: true, reportedAt: .now.addingTimeInterval(-30))))
    }

    @Test(arguments: [
        (CarCommand.unlock, Fixtures.car(locked: false), true),
        (.climateStart, Fixtures.car(climateOn: true), true),
        (.climateStart, Fixtures.car(climateOn: false), false),
        (.climateStop, Fixtures.car(climateOn: false), true),
        (.chargeStart, Fixtures.car(charging: true), true),
        (.chargeStop, Fixtures.car(charging: true), false),
    ])
    func eachCommandChecksItsOwnResult(command: CarCommand, car: CarSnapshot, confirmed: Bool) {
        #expect(CommandProgress(command: command, phase: .waiting).isConfirmed(by: car) == confirmed)
    }

    @Test func limitsAndScheduleCanNotBeConfirmedFromStatus() {
        #expect(!CarCommand.limits.canConfirm)
        #expect(!CarCommand.schedule.canConfirm)
        #expect(CarCommand.lock.canConfirm)
        #expect(CarCommand.limits.isDone(in: Fixtures.car()) == nil)
    }

    // MARK: Phases over time

    @Test func aCommandLeftInFlightTooLongIsLost() {
        let progress = CommandProgress(command: .lock, phase: .waiting, at: .now.addingTimeInterval(-200))
        #expect(progress.isLost(at: .now))
        #expect(progress.title() == "Sent · open the app to check")
        #expect(progress.shortTitle() == "Check app")
    }

    @Test func resolvingSettlesConfirmedAndLostCommandsOnly() {
        let waiting = CommandProgress(command: .lock, phase: .waiting)
        #expect(waiting.resolved(with: Fixtures.car(locked: true)).phase == .confirmed)
        #expect(waiting.resolved(with: Fixtures.car(locked: false)) == waiting)
        #expect(waiting.resolved(with: nil) == waiting)

        let old = CommandProgress(command: .lock, phase: .waiting, at: .now.addingTimeInterval(-300))
        #expect(old.resolved(with: Fixtures.car(locked: false)).phase == .unconfirmed)

        let done = CommandProgress(command: .lock, phase: .failed)
        #expect(done.resolved(with: Fixtures.car(locked: true)) == done)
    }

    @Test func finishedResultsHideAfterAFewMinutes() {
        var progress = CommandProgress(command: .lock, phase: .confirmed)
        #expect(progress.isVisible(at: .now))
        progress.updatedAt = .now.addingTimeInterval(-CommandProgress.showResultFor - 1)
        #expect(!progress.isVisible(at: .now))
        #expect(CommandProgress(command: .lock, phase: .waiting, at: .distantPast).isVisible(at: .now))
    }

    @Test func widgetRedrawsWhenTheCommandWouldBeLostOrHidden() {
        let now = Date.now
        let waiting = CommandProgress(command: .lock, phase: .waiting, at: now)
        #expect(waiting.nextChange(after: now) == now.addingTimeInterval(CommandProgress.giveUpAfter + 1))
        let done = CommandProgress(command: .lock, phase: .confirmed, at: now)
        #expect(done.nextChange(after: now) == now.addingTimeInterval(CommandProgress.showResultFor))
        #expect(done.nextChange(after: now.addingTimeInterval(9999)) == nil)
    }

    @Test func titlesReadNaturally() {
        #expect(CommandProgress(command: .lock).title() == "Sending to car…")
        #expect(CommandProgress(command: .lock, phase: .waiting).title() == "Waiting for car…")
        #expect(CommandProgress(command: .lock, phase: .confirmed).title() == "Locked · confirmed")
        #expect(CommandProgress(command: .climateStart, phase: .confirmed).title() == "Climate on · confirmed")
        #expect(CommandProgress(command: .limits, phase: .accepted).title() == "Limits saved")
        var failed = CommandProgress(command: .lock, phase: .failed)
        failed.message = "PIN needed"
        #expect(failed.title() == "Didn't go through · PIN needed")
    }

    @Test func theSharedLogRoundTrips() {
        let progress = CommandProgress(command: .unlock, phase: .waiting)
        CommandLog.save(progress)
        #expect(CommandLog.load() == progress)
        CommandLog.clear()
        #expect(CommandLog.load() == nil)
    }

    // MARK: The runner, against a pretend car

    @Test func runnerConfirmsWhenTheCarReportsBack() async throws {
        var service = DemoData.status
        service.lockStatus = .unlocked
        let car = FakeService(service)
        var phases: [CommandProgress.Phase] = []
        var confirmedStatus: VehicleStatus?
        let result = try await CommandRunner.run(.lock, as: .lock, service: car, isDemo: true,
                                                 onProgress: { phases.append($0.phase) },
                                                 onStatus: { confirmedStatus = $0 })
        #expect(result.phase == .confirmed)
        #expect(phases == [.sending, .waiting, .confirmed])
        #expect(confirmedStatus?.lockStatus == .locked)
        #expect(CommandLog.load()?.phase == .confirmed)
    }

    @Test func runnerNeverWakesTheCarWhileWaiting() async throws {
        let car = FakeService()
        try await CommandRunner.run(.lock, as: .lock, service: car, isDemo: true)
        #expect(car.liveReads == 0)
        #expect(car.cachedReads >= 1)
    }

    @Test func runnerReportsFailure() async {
        let car = FakeService()
        car.sendError = APIError(message: "Server is down", apiName: "test")
        var last: CommandProgress?
        await #expect(throws: (any Error).self) {
            try await CommandRunner.run(.lock, as: .lock, service: car, isDemo: true, onProgress: { last = $0 })
        }
        #expect(last?.phase == .failed)
    }

    @Test func runnerGivesUpAsUnconfirmedWhenTheCarStaysQuiet() async throws {
        let car = FakeService()
        car.current.lockStatus = .unlocked
        car.reportsBack = false
        let result = try await CommandRunner.run(.lock, as: .lock, service: car, isDemo: true)
        #expect(result.phase == .unconfirmed)
    }

    @Test func shortWatchesStayWaitingForTheAppToSettle() async throws {
        let car = FakeService()
        car.current.lockStatus = .unlocked
        car.reportsBack = false
        let result = try await CommandRunner.run(.lock, as: .lock, service: car, isDemo: true, watchFor: 0)
        #expect(result.phase == .waiting)
        // Later the app reads a status where the car did lock: settled.
        var later = car.current
        later.lockStatus = .locked
        later.syncDate = .now
        #expect(CommandRunner.resolve(with: later, isDemo: true)?.phase == .confirmed)
    }

    @Test func limitsAreAcceptedWithoutWaiting() async throws {
        let car = FakeService()
        let result = try await CommandRunner.run(.setTargetSOC(acLevel: 80, dcLevel: 80), as: .limits,
                                                 service: car, isDemo: true)
        #expect(result.phase == .accepted)
        #expect(car.cachedReads == 0)
    }

    @Test func aNewerCommandTakesOver() async throws {
        let car = FakeService()
        car.current.lockStatus = .unlocked
        car.reportsBack = false
        async let first = CommandRunner.run(.lock, as: .lock, service: car, isDemo: true)
        try await Task.sleep(for: .milliseconds(300))
        CommandLog.save(CommandProgress(command: .climateStart, phase: .waiting))
        let result = try await first
        #expect(result.phase == .waiting)   // stopped following, didn't overwrite
        #expect(CommandLog.load()?.command == .climateStart)
    }
}
