import SwiftUI
import AppKit

// Semantic system colors so the window follows the macOS appearance, accent and
// contrast settings instead of a fixed dark palette.
let ink = Color(nsColor: .windowBackgroundColor)
let panel = Color(nsColor: .controlBackgroundColor)
let raised = Color.primary.opacity(0.045)
let soft = Color.primary.opacity(0.08)
let hover = Color.primary.opacity(0.12)
let rule = Color(nsColor: .separatorColor)
let textColor = Color.primary
let muted = Color.secondary
let accent = Color.accentColor
let warning = Color(nsColor: .systemOrange)
let palette: [Color] = [Color(nsColor: .systemOrange), Color(nsColor: .systemGreen),
    Color(nsColor: .systemBlue), Color(nsColor: .systemPurple), Color(nsColor: .systemPink), Color(nsColor: .systemTeal)]

enum Radius {
    static let card: CGFloat = 10
    static let row: CGFloat = 8
    static let control: CGFloat = 6
}

func uiFont(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
    Font.system(size: size, weight: weight)
}

func rounded(_ radius: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }

extension View {
    /// Grouped surface with a hairline, used for the cards in the detail view.
    func card(_ fill: Color = raised, radius: CGFloat = Radius.card, padding: CGFloat = 0) -> some View {
        self.padding(padding)
            .background(fill, in: rounded(radius))
            .overlay(rounded(radius).strokeBorder(rule.opacity(0.6), lineWidth: 1))
    }

    /// Standard push buttons. `primary` is the single default action on a screen.
    @ViewBuilder func pushButton(primary: Bool = false, size: ControlSize = .regular) -> some View {
        if primary { self.buttonStyle(.borderedProminent).controlSize(size) }
        else { self.buttonStyle(.bordered).controlSize(size) }
    }
}

/// Local view state. The command-line toolchain lacks the SwiftUI macro plugin
/// that `@State` needs, so views keep state in an observable object instead.
final class ViewState: ObservableObject {
    @Published var hovered = false
    @Published var open = false
    @Published var showAdvanced = false
    @Published var showClearLibrary = false
    @Published var dropTargeted = false
    @Published var copied = false
    @Published var detailsOpen = false
    @Published var keyDraft = ""
    @Published var jobOpen = true
}
