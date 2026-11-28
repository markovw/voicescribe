import SwiftUI

private final class RowInteraction: ObservableObject {
    @Published var hovered = false
}

struct SegmentRow: View {
    @EnvironmentObject var s: Studio
    let segment: Utterance
    @StateObject private var interaction = RowInteraction()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Circle().fill(s.color(segment.speaker)).frame(width: 7, height: 7).allowsHitTesting(false)
                Menu {
                    ForEach(s.speakers.filter { !Transcript.isUnknown($0) }, id: \.self) { speaker in
                        Button(s.document?.name(speaker) ?? speaker) { s.update(segment.id, speaker: speaker, reviewed: true) }
                    }
                    Divider()
                    Button("Unknown speaker") { s.update(segment.id, speaker: "Unknown") }
                } label: {
                    Text(s.document?.name(segment.speaker) ?? segment.speaker)
                        .font(uiFont(12, weight: .medium)).foregroundStyle(s.color(segment.speaker)).lineLimit(1)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Change speaker")
                Text(stamp(segment.start)).font(uiFont(11)).monospacedDigit().foregroundStyle(muted).allowsHitTesting(false)
                Spacer()
                if segment.needsReview {
                    Button { s.update(segment.id, reviewed: true) } label: {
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
                Button { s.seek(segment) } label: {
                    rounded(Radius.row).fill(s.selected == segment.id ? soft : (interaction.hovered ? raised : .clear))
                        .contentShape(rounded(Radius.row))
                }.buttonStyle(.plain)
                    .accessibilityLabel("Play segment at \(stamp(segment.start))")
                    .help("Click to play this segment")
            }
            .onHover { interaction.hovered = $0 }
            .overlay {
                if s.selected == segment.id {
                    rounded(Radius.row).strokeBorder(s.color(segment.speaker).opacity(0.45), lineWidth: 1).allowsHitTesting(false)
                }
            }
    }
}
