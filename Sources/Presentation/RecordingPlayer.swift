import SwiftUI
import AVKit

private final class PlayerInteraction: ObservableObject {
    @Published var hovering = false
    @Published var scrubbing = false
    @Published var scrubTime = 0.0
}

struct RecordingPlayer: View {
    @EnvironmentObject var s: Studio
    @EnvironmentObject var clock: PlaybackClock
    var height: CGFloat = 170
    @StateObject private var interaction = PlayerInteraction()

    var body: some View {
        VStack(spacing: 0) {
            NativeVideoPlayer(player: s.player).frame(height: height).background(Color.black).allowsHitTesting(false)
                .overlay {
                    Button { s.togglePlayback() } label: {
                        ZStack {
                            Color.clear
                            if !clock.isPlaying || interaction.hovering {
                                Image(systemName: clock.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 22, weight: .medium)).foregroundStyle(.white)
                                    .frame(width: 52, height: 52)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .environment(\.colorScheme, .dark)
                            }
                        }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel(clock.isPlaying ? "Pause video" : "Play video")
                        .help("Click the video to play or pause")
                        .onHover { interaction.hovering = $0 }
                }
            VStack(spacing: 6) {
                Slider(value: Binding(
                    get: { interaction.scrubbing ? interaction.scrubTime : min(clock.time, clock.duration) },
                    set: { interaction.scrubTime = $0 }),
                    in: 0...max(0.01, clock.duration),
                    onEditingChanged: { editing in
                        if editing { interaction.scrubTime = clock.time }
                        interaction.scrubbing = editing
                        if !editing { s.seekPlayback(to: interaction.scrubTime) }
                    })
                    .controlSize(.mini).disabled(clock.duration <= 0)
                    .accessibilityLabel("Playback position")
                HStack(spacing: 10) {
                    Button { s.togglePlayback() } label: {
                        Image(systemName: clock.isPlaying ? "pause.fill" : "play.fill")
                            .frame(width: 22, height: 22)
                    }.buttonStyle(.plain).foregroundStyle(textColor)
                        .help(clock.isPlaying ? "Pause" : "Play")
                        .accessibilityLabel(clock.isPlaying ? "Pause" : "Play")
                    Text("\(stamp(interaction.scrubbing ? interaction.scrubTime : clock.time)) / \(stamp(clock.duration))")
                        .font(uiFont(11)).monospacedDigit().foregroundStyle(muted)
                    Spacer(minLength: 0)
                    Button { s.playbackVolume = s.playbackVolume == 0 ? 1 : 0 } label: {
                        Image(systemName: s.playbackVolume == 0 ? "speaker.slash" : "speaker.wave.2")
                            .frame(width: 20, height: 22)
                    }.buttonStyle(.plain).foregroundStyle(muted)
                        .help(s.playbackVolume == 0 ? "Unmute" : "Mute")
                        .accessibilityLabel(s.playbackVolume == 0 ? "Unmute" : "Mute")
                    Slider(value: $s.playbackVolume, in: 0...1).controlSize(.mini).tint(muted)
                        .frame(width: 42).accessibilityLabel("Volume")
                }
            }.padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 8).background(raised)
        }.clipShape(rounded(Radius.card)).overlay(rounded(Radius.card).strokeBorder(rule, lineWidth: 1))
            .onChange(of: s.source) { _, _ in interaction.scrubbing = false; interaction.hovering = false }
    }
}

