import SwiftUI
import WidgetKit
import Testing
@testable import Ioniq

/// Renders the Home Screen widgets in their real sizes, so the design can be
/// checked without adding them to a phone. Writes PNGs only when run with
/// TEST_RUNNER_WIDGET_SHOTS=/some/folder; otherwise just checks they render.
@Suite("Widget rendering")
@MainActor
struct WidgetRenderTests {
    static let small = CGSize(width: 170, height: 170)
    static let medium = CGSize(width: 364, height: 170)

    static var states: [(String, CarSnapshot, CommandProgress?)] {
        var unlocked = Fixtures.car(locked: false)
        unlocked.percent = 62; unlocked.rangeMiles = 124
        return [
            ("locked", Fixtures.car(), nil),
            ("unlocked", unlocked, nil),
            ("climate-on", Fixtures.car(climateOn: true), nil),
            ("waiting", Fixtures.car(), CommandProgress(command: .climateStart, phase: .waiting)),
            ("confirmed", Fixtures.car(), CommandProgress(command: .lock, phase: .confirmed)),
        ]
    }

    @Test func everyStateRenders() throws {
        let folder = ProcessInfo.processInfo.environment["WIDGET_SHOTS"].map { URL(fileURLWithPath: $0) }
        for (name, car, command) in Self.states {
            for (family, size) in [(WidgetFamily.systemSmall, Self.small), (.systemMedium, Self.medium)] {
                let view = CarWidgetView(car: car, command: command, familyOverride: family)
                    .padding(16)
                    .frame(width: size.width, height: size.height)
                    .background(LinearGradient(colors: [Color(red: 0.06, green: 0.075, blue: 0.11), Theme.background],
                                               startPoint: .top, endPoint: .bottom))
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .environment(\.colorScheme, .dark)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                let image = try #require(renderer.uiImage, "\(name) \(family) didn't render")
                if let folder, let png = image.pngData() {
                    let label = family == .systemSmall ? "small" : "medium"
                    try png.write(to: folder.appendingPathComponent("widget-\(label)-\(name).png"))
                }
            }
        }
    }
}
