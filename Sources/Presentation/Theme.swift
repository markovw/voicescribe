import SwiftUI

let ink = Color(red: 14/255, green: 14/255, blue: 16/255)
let panel = Color(red: 22/255, green: 22/255, blue: 25/255)
let raised = Color(red: 30/255, green: 30/255, blue: 34/255)
let soft = Color(red: 38/255, green: 38/255, blue: 43/255)
let hover = Color(red: 48/255, green: 48/255, blue: 54/255)
let rule = Color.white.opacity(0.07)
let textColor = Color(red: 236/255, green: 236/255, blue: 240/255)
let muted = Color(red: 150/255, green: 150/255, blue: 158/255)
let accent = Color(red: 224/255, green: 140/255, blue: 118/255)
let palette: [Color] = [accent, Color(red: 150/255, green: 210/255, blue: 160/255),
    Color(red: 150/255, green: 185/255, blue: 230/255), Color(red: 220/255, green: 190/255, blue: 140/255)]

enum Radius {
    static let card: CGFloat = 22
    static let row: CGFloat = 14
    static let control: CGFloat = 12
}

func uiFont(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
    Font.system(size: size, weight: weight, design: .rounded)
}

func rounded(_ radius: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }

extension View {
    /// Raised surface with a soft hairline, used for every card in the window.
    func card(_ fill: Color = panel, radius: CGFloat = Radius.card, padding: CGFloat = 0) -> some View {
        self.padding(padding)
            .background(fill, in: rounded(radius))
            .overlay(rounded(radius).strokeBorder(rule, lineWidth: 1))
    }
}

/// Tracks hover for button styles, which cannot hold state themselves.
private struct Hoverable<Content: View>: View {
    @StateObject private var ui = ViewState()
    let content: (Bool) -> Content
    var body: some View { content(ui.hovered).onHover { ui.hovered = $0 } }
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
    @Published var keyDraft = ""
}

/// Capsule button. `primary` is the single filled call to action on a screen.
struct QuietButtonStyle: ButtonStyle {
    var primary = false
    var compact = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        Hoverable { hovered in
            configuration.label.font(uiFont(compact ? 12 : 13, weight: .medium))
                .padding(.horizontal, compact ? 12 : 18).padding(.vertical, compact ? 7 : 10)
                .foregroundStyle(primary ? ink : textColor)
                .background(primary ? textColor.opacity(hovered && enabled ? 0.88 : 1)
                                    : (configuration.isPressed || (hovered && enabled) ? hover : soft), in: Capsule())
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .opacity(enabled ? 1 : 0.4)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// Round icon-only button.
struct IconButtonStyle: ButtonStyle {
    var size: CGFloat = 30
    /// Gives the icon a resting circle so it sits alongside pills.
    var filled = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        Hoverable { hovered in
            configuration.label.font(.system(size: 12, weight: .medium))
                .frame(width: size, height: size)
                .foregroundStyle(hovered && enabled ? textColor : muted)
                .background(configuration.isPressed || (hovered && enabled) ? (filled ? hover : soft) : (filled ? soft : .clear), in: Circle())
                .contentShape(Circle())
                .opacity(enabled ? 1 : 0.4)
        }
    }
}

/// Pill that opens a menu; shows a label and value.
struct PillLabel: View {
    let symbol: String
    let title: String
    var tint: Color = textColor
    /// Stretch to the available width, keeping the chevron at the trailing edge.
    var fill = false
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(tint)
            Text(title).font(uiFont(12, weight: .medium)).lineLimit(1).fixedSize()
            if fill { Spacer(minLength: 4) }
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(muted)
        }.padding(.horizontal, 12).frame(height: 32)
            .frame(maxWidth: fill ? .infinity : nil)
            .foregroundStyle(textColor)
            .background(soft, in: Capsule())
            .contentShape(Capsule())
    }
}
