import Foundation
import Testing
import BetterBlueKit
@testable import Ioniq

/// Warming (orange) / cooling (blue) / holding (teal), and what the screen says.
@Suite("Climate mode")
struct ClimateModeTests {
    private func status(on: Bool = true, tempF: Double = 72, defrost: Bool = false,
                        wheel: Bool = false) -> VehicleStatus {
        var s = DemoData.status
        s.climateStatus = .init(defrostOn: defrost, airControlOn: on, steeringWheelHeatingOn: wheel,
                                temperature: Temperature(value: tempF, units: .fahrenheit))
        return s
    }

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func thresholds() {
        #expect(ClimateMode.guess(targetF: 72, heaters: false) == .warming)
        #expect(ClimateMode.guess(targetF: 80, heaters: false) == .warming)
        #expect(ClimateMode.guess(targetF: 68, heaters: false) == .cooling)
        #expect(ClimateMode.guess(targetF: 62, heaters: true) == .cooling)
        #expect(ClimateMode.guess(targetF: 70, heaters: false) == .holding)
        #expect(ClimateMode.guess(targetF: 70, heaters: true) == .warming)
        #expect(ClimateMode.guess(targetF: nil, heaters: false) == .holding)
    }

    @Test func offIsNil() {
        #expect(ClimateState.current(status(on: false), session: nil, reportedAt: start, now: start) == nil)
        #expect(ClimateState.current(nil, session: nil, reportedAt: nil) == nil)
    }

    @Test func presetModeWinsOverTemperature() {
        // A "Cool down" preset set to 72° is still cooling.
        let preset = ClimatePreset(name: "Cool", temperatureF: 72, minutes: 10)
        let session = ClimateSession(preset: preset, mode: .cooling, startedAt: start)
        let state = ClimateState.current(status(tempF: 72), session: session, reportedAt: start,
                                         now: start.addingTimeInterval(120))
        #expect(state?.mode == .cooling)
        #expect(state?.title == "Cooling to 72°")
        #expect(state?.detail(at: start.addingTimeInterval(120)) == "8 min left")
    }

    @Test func seatsShowAndWarm() {
        var preset = ClimatePreset(name: "Custom", temperatureF: 70, minutes: 15)
        preset.driverSeatHeat = 2
        let session = ClimateSession(preset: preset, startedAt: start)
        #expect(session.mode == .warming)
        let state = ClimateState.current(status(tempF: 70), session: session, reportedAt: start, now: start)
        #expect(state?.title == "Warming to 70°")
        #expect(state?.detail(at: start) == "15 min left · Seats")
    }

    @Test func startedElsewhereUsesTheSetTemperature() {
        let ours = ClimateSession(preset: ClimatePreset(name: "Warm", temperatureF: 76, minutes: 10),
                                  mode: .warming, startedAt: start)
        // Car says 66°: someone else started it, so it's not our run.
        let state = ClimateState.current(status(tempF: 66), session: ours, reportedAt: start, now: start)
        #expect(state?.mode == .cooling)
        #expect(state?.endsAt == nil)
        #expect(ClimateState.current(status(tempF: 70, defrost: true), session: nil,
                                     reportedAt: start, now: start)?.mode == .warming)
        #expect(ClimateState.current(status(tempF: 70), session: nil, reportedAt: start, now: start)?.title
                == "Holding 70°")
    }

    @Test func endedRunShowsOffEvenIfTheLastReportSaysOn() {
        let session = ClimateSession(preset: ClimatePreset(name: "Warm", temperatureF: 74, minutes: 10),
                                     mode: .warming, startedAt: start)
        let after = start.addingTimeInterval(11 * 60)
        #expect(ClimateState.current(status(tempF: 74), session: session, reportedAt: start, now: after) == nil)
        // …but a report from after the end that still says on is believed.
        let late = ClimateState.current(status(tempF: 74), session: session,
                                        reportedAt: start.addingTimeInterval(10.5 * 60), now: after)
        #expect(late?.mode == .warming)
        #expect(late?.detail(at: after) == nil)
    }

    @Test @MainActor func onlyTheTappedPresetSpins() async {
        Fixtures.resetDefaults()
        let wasDemo = UserDefaults.standard.bool(forKey: "demoMode")
        defer {
            Fixtures.resetDefaults()
            UserDefaults.standard.set(wasDemo, forKey: "demoMode")
        }
        let store = VehicleStore()
        await store.startDemo()
        var seen: Set<ClimateMode> = []
        let task = Task { await store.startClimate(ClimatePreset(name: "Cool", temperatureF: 68, minutes: 10),
                                                   mode: .cooling) }
        for _ in 0..<50 {
            if let m = store.startingClimate { seen.insert(m) }
            try? await Task.sleep(for: .milliseconds(20))
        }
        await task.value
        #expect(!seen.contains(.warming))
        #expect(store.climateSession?.mode == .cooling)
        #expect(store.climate()?.mode == .cooling)
        await store.stopClimate()
        #expect(store.climateSession == nil)
    }
}
