import SwiftUI
import AppKit

/// `@State` needs SwiftUI macros, which the command-line build does not load.
private final class RowInteraction: ObservableObject {
    @Published var hovered = false
}

struct SpeakerOption: Equatable {
    let id: String
    let name: String
}

/// A transcript row takes plain values instead of observing Studio, so playback ticks
/// and edits elsewhere do not redraw every row; `Equatable` lets SwiftUI skip unchanged rows.
struct SegmentRow: View, Equatable {
    let segment: Utterance
    let name: String
    let color: Color
    let isSelected: Bool
    let speakerOptions: [SpeakerOption]
    let studio: Studio
    @StateObject private var interaction = RowInteraction()

    static func == (a: SegmentRow, b: SegmentRow) -> Bool {
        a.segment == b.segment && a.name == b.name && a.color == b.color
            && a.isSelected == b.isSelected && a.speakerOptions == b.speakerOptions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Circle().fill(color).frame(width: 7, height: 7).allowsHitTesting(false)
                // A plain button with an AppKit menu: a SwiftUI Menu per row is expensive to create while scrolling.
                Button(action: showSpeakerMenu) {
                    Text(name).font(uiFont(12, weight: .medium)).foregroundStyle(color).lineLimit(1)
                }.buttonStyle(.plain).fixedSize().help("Change speaker")
                Text(stamp(segment.start)).font(uiFont(11)).monospacedDigit().foregroundStyle(muted).allowsHitTesting(false)
                Spacer()
                if segment.needsReview {
                    Button { studio.update(segment.id, reviewed: true) } label: {
                        Label("Confirm", systemImage: "checkmark").font(uiFont(11, weight: .medium)).foregroundStyle(warning)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(warning.opacity(0.14), in: Capsule())
                    }.buttonStyle(.plain).help("Uncertain speaker assignment. Click to confirm this segment.")
                }
            }
            Text(segment.text)
                .font(.system(size: 14)).lineSpacing(4).foregroundStyle(textColor)
                .frame(maxWidth: .infinity, alignment: .leading).allowsHitTesting(false)
        }.padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
            .background {
                Button { studio.seek(segment) } label: {
                    rounded(Radius.row).fill(isSelected ? soft : (interaction.hovered ? raised : .clear))
                        .contentShape(rounded(Radius.row))
                }.buttonStyle(.plain)
                    .accessibilityLabel("Play segment at \(stamp(segment.start))")
                    .help("Click to play this segment")
            }
            .onHover { interaction.hovered = $0 }
            .overlay {
                if isSelected {
                    rounded(Radius.row).strokeBorder(color.opacity(0.45), lineWidth: 1).allowsHitTesting(false)
                }
            }
    }

    private func showSpeakerMenu() {
        let menu = NSMenu()
        let id = segment.id
        for option in speakerOptions {
            let item = ActionMenuItem(option.name) { [studio] in studio.update(id, speaker: option.id, reviewed: true) }
            item.state = option.id == segment.speaker ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("Unknown speaker") { [studio] in studio.update(id, speaker: "Unknown") })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

private final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    @objc private func fire() { handler() }
}
