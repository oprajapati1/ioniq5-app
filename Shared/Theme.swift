import SwiftUI

enum Theme {
    static let background = Color(red: 0.035, green: 0.045, blue: 0.075)  // deep navy-black, like the screenshot
    static let card = Color(red: 0.075, green: 0.09, blue: 0.125)
    static let cardHighlight = Color(red: 0.07, green: 0.23, blue: 0.20)
    static let accent = Color(red: 0.37, green: 0.83, blue: 0.73)        // teal
    static let warm = Color(red: 0.94, green: 0.64, blue: 0.37)
    static let cool = Color(red: 0.42, green: 0.77, blue: 1.0)
    static let secondary = Color(white: 0.55)
    static let hairline = Color(white: 1, opacity: 0.07)
}

/// Rounded dark tile used across tabs.
struct Tile<Content: View>: View {
    var highlighted = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(highlighted ? Theme.cardHighlight : Theme.card,
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Small uppercase label ("ODOMETER", "RANGE").
struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .medium))
            .tracking(1.2)
            .foregroundStyle(Theme.secondary)
    }
}

/// Thin progress bar with an optional limit marker.
struct LevelBar: View {
    let value: Double          // 0...1
    var limit: Double? = nil   // 0...1
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 1, opacity: 0.1))
                Capsule().fill(Theme.accent).frame(width: geo.size.width * min(max(value, 0), 1))
                if let limit {
                    Rectangle().fill(.white)
                        .frame(width: 2, height: height + 8)
                        .offset(x: geo.size.width * limit - 1)
                }
            }
        }
        .frame(height: height)
    }
}
