import AppKit
import SwiftUI

enum Palette {
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let useDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let value = useDark ? dark : light
            return NSColor(
                srgbRed: Double((value >> 16) & 255) / 255,
                green: Double((value >> 8) & 255) / 255,
                blue: Double(value & 255) / 255,
                alpha: 1
            )
        })
    }

    // Pure Apple-native macOS semantic system colors
    static let canvas = Color(nsColor: .windowBackgroundColor)
    static let surface = Color(nsColor: .controlBackgroundColor)
    static let ink = Color.primary
    static let secondary = Color.secondary
    static let accent = Color.accentColor
    static let accentText = Color.accentColor
    static let danger = Color.red
    static let border = Color(nsColor: .separatorColor)

    static func habit(_ token: String) -> Color {
        switch token {
        case "ink": .primary
        case "clay": .orange
        case "ochre": .yellow
        case "indigo": .indigo
        case "rose": .pink
        default: .accentColor
        }
    }
}

extension View {
    func hibiGlass(cornerRadius: CGFloat = 16, interactive: Bool = false) -> some View {
        self
            .glassEffect(interactive ? .regular.interactive() : .regular, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(Palette.border.opacity(0.6))
            }
    }
}

struct Page<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            let horizontalInset: CGFloat = proxy.size.width < 640 ? 16 : 28
            ScrollView {
                VStack(alignment: .leading, spacing: 24) { content }
                    .frame(maxWidth: 940, alignment: .leading)
                    .padding(.horizontal, horizontalInset)
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity)
            }
        }
        .background(Palette.canvas)
        .foregroundStyle(Palette.ink)
    }
}

struct CheckRow: View {
    let habit: HabitRecord
    let completed: Bool
    let toggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { toggle() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: completed ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(completed ? Palette.accentText : Palette.secondary)
                    .frame(width: 40, height: 40)
                Image(systemName: habit.symbol)
                    .foregroundStyle(Palette.habit(habit.colorToken))
                    .frame(width: 22)
                Text(habit.name)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
            }
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(habit.name)
        .accessibilityValue(completed ? "Complete" : "Incomplete")
        .accessibilityHint(completed ? "Marks the habit incomplete" : "Marks the habit complete")
        .accessibilityIdentifier("habit.toggle.\(habit.id.uuidString.lowercased())")
    }
}
