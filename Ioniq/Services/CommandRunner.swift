import Foundation
import WidgetKit
import BetterBlueKit

/// Sends a command and follows it through: "Sending to car…" → "Waiting for car…"
/// → "Locked · confirmed". Used by the app, the widget buttons, Siri and the
/// notification's Lock button, so they all tell the same story.
///
/// 12V: following up only re-reads Hyundai's *saved* status (cached: true). It
/// never wakes the car; it waits for the report the car sends after the command.
@MainActor
enum CommandRunner {
    /// Seconds between re-reads of the saved status while waiting for the car.
    static let checkDelays: [Double] = [4, 6, 8, 10, 12, 15, 20, 25]

    /// - Parameters:
    ///   - watchFor: how long to keep waiting for the car's report. Widgets and Siri
    ///     get only a few seconds of background time, so they pass less; the app
    ///     finishes the job next time it reads the status (see `resolve`).
    ///   - onProgress: each step, for the app's banner.
    ///   - onStatus: Hyundai's fresh status once it confirms.
    /// - Returns: the final progress. Throws when the command itself fails.
    @discardableResult
    static func run(_ command: VehicleCommand, as kind: CarCommand, service: VehicleService,
                    isDemo: Bool, watchFor: TimeInterval = 100,
                    onProgress: (CommandProgress) -> Void = { _ in },
                    onStatus: (VehicleStatus) -> Void = { _ in }) async throws -> CommandProgress {
        var progress = CommandProgress(command: kind)
        func update(_ phase: CommandProgress.Phase, message: String? = nil) {
            progress.phase = phase
            progress.message = message
            progress.updatedAt = .now
            publish(progress)
            onProgress(progress)
        }
        publish(progress)
        onProgress(progress)

        do {
            try await service.send(command)
        } catch {
            update(.failed, message: (error as? PinError) != nil ? "PIN needed" : nil)
            throw error
        }

        guard kind.canConfirm else {
            update(.accepted)
            return progress
        }
        update(.waiting)

        let deadline = Date.now.addingTimeInterval(watchFor)
        for delay in checkDelays {
            let wait = isDemo ? 1 : delay
            guard Date.now.addingTimeInterval(wait) <= deadline else { break }
            try? await Task.sleep(for: .seconds(wait))
            // A newer command took over the banner: stop following this one.
            guard CommandLog.load()?.id == progress.id else { return progress }
            guard let fresh = try? await service.status(cached: true) else { continue }
            let car = CarSnapshot(status: fresh, model: nil, isDemo: isDemo)
            if progress.isConfirmed(by: car) {
                onStatus(fresh)
                update(.confirmed)
                return progress
            }
        }
        // Out of time. Long waits end as "not confirmed"; short ones (widget, Siri)
        // stay "waiting" for the app to settle later.
        if watchFor >= 90 { update(.unconfirmed) }
        return progress
    }

    /// Settles a command left waiting (by a widget, Siri, or a closed app) using a
    /// status just read from Hyundai. Call only with Hyundai's own status.
    @discardableResult
    static func resolve(with status: VehicleStatus?, isDemo: Bool) -> CommandProgress? {
        guard let current = CommandLog.load() else { return nil }
        let car = status.map { CarSnapshot(status: $0, model: nil, isDemo: isDemo) }
        let next = current.resolved(with: car)
        if next != current { publish(next) }
        return next
    }

    private static func publish(_ progress: CommandProgress) {
        CommandLog.save(progress)
        WidgetCenter.shared.reloadTimelines(ofKind: "CarWidget")
    }
}
