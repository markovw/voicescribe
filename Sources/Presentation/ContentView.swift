import SwiftUI
import AppKit

private final class PlaybackInteraction: ObservableObject {
    @Published var following = false
    @Published var request = UUID()
    var lastFollowedSegment: UUID?
}

/// Observe user input rather than scroll offsets, which also change during scrollTo.
private struct ManualTranscriptScroll: NSViewRepresentable {
    var onScroll: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .keyDown]) { [weak view] event in
            guard let view, let scroll = view.enclosingScrollView, event.window === view.window else { return event }
            let point = scroll.convert(event.locationInWindow, from: nil)
            if event.type == .scrollWheel, scroll.bounds.contains(point), event.scrollingDeltaY != 0 {
                onScroll()
            } else if event.type == .leftMouseDown,
                      let scroller = scroll.verticalScroller, !scroller.isHidden,
                      scroller.bounds.contains(scroller.convert(event.locationInWindow, from: nil)) {
                onScroll()
            } else if event.type == .keyDown, [115, 119, 116, 121, 125, 126].contains(Int(event.keyCode)),
                      let focused = view.window?.firstResponder as? NSView,
                      focused === scroll || focused.isDescendant(of: scroll) {
                onScroll()
            }
            return event
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) { }
    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
        coordinator.monitor = nil
    }
    final class Coordinator {
        var monitor: Any?
    }
}

struct ContentView: View {
    @EnvironmentObject var s: Studio
    @StateObject private var playbackInteraction = PlaybackInteraction()
    @StateObject private var ui = ViewState()
    @StateObject private var pasteMonitor = MediaPasteMonitor()

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 248)
            VStack(spacing: 10) {
                if let error = s.error { errorBanner(error) }
                main.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .card(panel)
                    .clipShape(rounded(Radius.card))
            }.padding(.top, 12).padding(.trailing, 12).padding(.bottom, 12)
        }.background(ink).ignoresSafeArea(.container, edges: .top)
        .foregroundStyle(textColor).font(uiFont(14))
        .sheet(isPresented: $ui.showAdvanced) { AdvancedSettings().environmentObject(s) }
        .alert("Clear library?", isPresented: $ui.showClearLibrary) {
            Button("Cancel", role: .cancel) { }
            Button("Clear library", role: .destructive) { s.clearLibrary() }
        } message: {
            Text("All \(s.history.count) saved \(s.history.count == 1 ? "transcript" : "transcripts") will be removed, including speaker names and edits. Original recordings and exported files stay on your Mac.")
        }
        .onChange(of: s.document?.id) { _, _ in
            playbackInteraction.following = false
            playbackInteraction.lastFollowedSegment = nil
        }
        .onDrop(of: [.fileURL], isTargeted: $ui.dropTargeted) { providers in
            guard !s.busy, let provider = providers.first else { return false }
            FileDrop.read(provider) { result in
                Task { @MainActor in
                    switch result {
                    case .success(let url): s.load(url)
                    case .failure(let error): s.error = error.localizedDescription
                    }
                }
            }
            return true
        }
        .onAppear {
            pasteMonitor.start { url in
                guard !s.busy, !ui.showClearLibrary, !ui.showAdvanced else { return false }
                s.load(url)
                return true
            }
        }
        .onDisappear { pasteMonitor.stop() }
    }

    @ViewBuilder var main: some View {
        if s.source == nil { dropZone }
        else if s.document == nil { setup }
        else { documentView }
    }

    func errorBanner(_ error: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(accent)
            Text(error).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button { s.error = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(IconButtonStyle(size: 24)).help("Dismiss message")
        }.font(uiFont(12)).padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 10)
            .card(accent.opacity(0.10), radius: Radius.row)
    }

    // MARK: Sidebar

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("VoiceScribe").font(uiFont(15, weight: .semibold))
                Spacer()
                Button { ui.showAdvanced = true } label: { Image(systemName: "gearshape") }
                    .buttonStyle(IconButtonStyle(size: 28)).help("Advanced settings")
                    .accessibilityLabel("Advanced settings")
            }.padding(.leading, 20).padding(.trailing, 14).padding(.top, 44).padding(.bottom, 16)
            Button { s.newDocument() } label: {
                Label("New transcription", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(QuietButtonStyle()).disabled(s.busy).padding(.horizontal, 12)
                .keyboardShortcut("n")
            HStack {
                Text("Recent").font(uiFont(11, weight: .semibold)).foregroundStyle(muted)
                Spacer()
                if !s.history.isEmpty {
                    Button { ui.showClearLibrary = true } label: { Image(systemName: "trash") }
                        .buttonStyle(IconButtonStyle(size: 24)).disabled(s.busy)
                        .help("Clear library").accessibilityLabel("Clear library")
                }
            }.padding(.leading, 20).padding(.trailing, 12).padding(.top, 22).padding(.bottom, 4)
            ScrollView {
                LazyVStack(spacing: 2) { ForEach(s.history) { LibraryRow(doc: $0) } }
                    .padding(.horizontal, 12)
                if s.history.isEmpty {
                    Text("Transcripts you create appear here.").font(uiFont(12)).foregroundStyle(muted)
                        .padding(.horizontal, 20).padding(.top, 6).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack(spacing: 7) {
                Image(systemName: s.mode == .cloud ? "cloud" : "lock").font(.system(size: 10))
                Text(s.mode == .cloud ? "Audio is sent to Deepgram" : "Processed on this Mac")
            }.font(uiFont(11)).foregroundStyle(muted)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(panel, in: Capsule())
                .padding(12)
        }
    }

    // MARK: Empty state

    var dropZone: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(ui.dropTargeted ? accent.opacity(0.18) : raised).frame(width: 76, height: 76)
                Image(systemName: "waveform").font(.system(size: 28, weight: .medium))
                    .foregroundStyle(ui.dropTargeted ? accent : textColor)
            }
            VStack(spacing: 6) {
                Text("Drop a video or audio file").font(uiFont(22, weight: .semibold))
                Text(s.quickExport ? "It will be transcribed and saved next to the file." : "MP4, MOV, M4A, MP3 or WAV")
                    .font(uiFont(13)).foregroundStyle(muted)
            }
            Button { s.choose() } label: { Label("Choose file", systemImage: "folder") }
                .buttonStyle(QuietButtonStyle(primary: true))
        }.frame(maxWidth: 520).frame(height: 340).frame(maxWidth: .infinity)
            .background {
                rounded(28).strokeBorder(ui.dropTargeted ? accent : rule, style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
                    .background(ui.dropTargeted ? accent.opacity(0.04) : .clear, in: rounded(28))
                    .frame(maxWidth: 560)
            }
            .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.15), value: ui.dropTargeted)
    }

    // MARK: Setup

    var setup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                RecordingPlayer(height: 300)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Image(systemName: "doc").foregroundStyle(muted)
                        Text(s.source?.lastPathComponent ?? "").font(uiFont(14, weight: .medium)).lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        Button { s.choose() } label: { Text("Replace") }
                            .buttonStyle(QuietButtonStyle(compact: true)).disabled(s.busy)
                    }
                    TranscribeControls(showAdvanced: $ui.showAdvanced)
                }.card(raised, radius: Radius.card, padding: 20)
            }.frame(maxWidth: 640).padding(32).frame(maxWidth: .infinity)
        }
    }

    // MARK: Document

    var documentView: some View {
        VStack(spacing: 0) {
            header
            HStack(alignment: .top, spacing: 0) {
                mediaColumn.frame(width: 348)
                transcriptColumn
            }
        }
    }

    var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(s.document?.title ?? s.source?.lastPathComponent ?? "Transcript")
                    .font(uiFont(17, weight: .semibold)).lineLimit(1)
                    .help(s.document?.title ?? "")
                if let doc = s.document {
                    Text("\(stamp(doc.duration)) · \(doc.speakerCount) \(doc.speakerCount == 1 ? "speaker" : "speakers") · \(doc.segments.count) segments")
                        .font(uiFont(12)).foregroundStyle(muted)
                }
            }
            Spacer(minLength: 12)
            if let doc = s.document {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString((try? doc.exported("txt")) ?? "", forType: .string)
                    ui.copied = true
                    Task { try? await Task.sleep(for: .seconds(1.4)); ui.copied = false }
                } label: { Image(systemName: ui.copied ? "checkmark" : "doc.on.doc") }
                    .buttonStyle(IconButtonStyle(size: 34)).help("Copy transcript")
                    .accessibilityLabel("Copy transcript")
                ExportButton()
            }
        }.padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 16)
    }

    var mediaColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                RecordingPlayer(height: 170)
                TranscribeControls(showAdvanced: $ui.showAdvanced, compact: true)
                    .card(raised, radius: Radius.row + 4, padding: 12)
                if s.document != nil && !s.quickExport { speakersCard }
                detailsCard
            }.padding(.leading, 24).padding(.trailing, 12).padding(.bottom, 24)
        }
    }

    var speakersCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Speakers").font(uiFont(12, weight: .semibold)).foregroundStyle(muted)
                Spacer()
                Button { s.addSpeaker() } label: { Image(systemName: "plus") }
                    .buttonStyle(IconButtonStyle(size: 24)).help("Add speaker").accessibilityLabel("Add speaker")
            }.padding(.leading, 6).padding(.bottom, 2)
            ForEach(s.speakers, id: \.self) { speaker in
                HStack(spacing: 10) {
                    Circle().fill(s.color(speaker)).frame(width: 8, height: 8)
                    if Transcript.isUnknown(speaker) {
                        Text("Unknown speaker").font(uiFont(13)).foregroundStyle(muted)
                        Spacer()
                    } else {
                        TextField(speaker, text: Binding(get: { s.document?.name(speaker) ?? speaker },
                                                         set: { s.rename(speaker, $0) }))
                            .textFieldStyle(.plain).font(uiFont(13)).help("Speaker name")
                        Button { s.removeSpeaker(speaker) } label: { Image(systemName: "xmark") }
                            .buttonStyle(IconButtonStyle(size: 22)).disabled(s.busy)
                            .accessibilityLabel("Remove \(s.document?.name(speaker) ?? speaker)")
                            .help("Remove speaker. Their segments become Unknown speaker and need review.")
                    }
                }.padding(.horizontal, 10).padding(.vertical, 6)
                    .background(ink.opacity(0.5), in: rounded(10))
            }
            if s.speakerRemovalUndo != nil {
                HStack {
                    Text("Speaker removed").foregroundStyle(muted)
                    Spacer()
                    Button("Undo") { s.undoSpeakerRemoval() }.buttonStyle(QuietButtonStyle(compact: true))
                }.font(uiFont(12)).padding(.top, 6).padding(.leading, 6)
            }
        }.card(raised, radius: Radius.row + 4, padding: 12)
    }

    @ViewBuilder var detailsCard: some View {
        let elapsed = s.busy ? nil : s.document?.processingTimeLabel
        let warnings = s.document?.coverageWarnings ?? []
        if elapsed != nil || !s.audioInfo.isEmpty || !s.modelInfo.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    if !s.modelInfo.isEmpty { Text(s.modelInfo) }
                    if !s.audioInfo.isEmpty { Text(s.audioInfo) }
                    if !warnings.isEmpty {
                        Text("Transcript warnings · \(warnings.count) spans").foregroundStyle(accent)
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(warnings.enumerated()), id: \.offset) { _, w in
                                    Text(w).fixedSize(horizontal: false, vertical: true)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.frame(maxHeight: 150)
                    }
                }.fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.top, 8)
            } label: {
                Text(elapsed ?? "Processing details").font(uiFont(12, weight: .medium))
            }.font(uiFont(11)).foregroundStyle(muted)
                .card(raised, radius: Radius.row + 4, padding: 14)
        }
    }

    var transcriptColumn: some View {
        VStack(spacing: 0) {
            if s.quickExport, let saved = s.savedExportURL {
                savedCard(saved)
            } else if let doc = s.document {
                transcriptToolbar(doc)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(s.visible) { segment in SegmentRow(segment: segment).id(segment.id) }
                            if s.visible.isEmpty {
                                Text(doc.segments.isEmpty ? "No speech detected" : (s.reviewOnly && s.reviewCount == 0 ? "All segments reviewed. Turn off the review filter to see the transcript." : "No matching segments"))
                                    .font(uiFont(14)).foregroundStyle(muted).padding(40)
                            }
                        }.background(ManualTranscriptScroll { playbackInteraction.following = false })
                            .padding(.leading, 12).padding(.trailing, 24).padding(.bottom, 24)
                    }
                    .onChange(of: playbackInteraction.request) { _, _ in followPlayback(proxy, force: true) }
                    .onChange(of: s.currentTime) { _, time in
                        if let segment = doc.segments.first(where: { time >= $0.start && time < $0.end }), segment.id != s.selected {
                            s.selected = segment.id
                        }
                        followPlayback(proxy)
                    }
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    func transcriptToolbar(_ doc: Transcript) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(muted)
                    TextField("Search", text: $s.search).textFieldStyle(.plain).font(uiFont(13))
                    if !s.search.isEmpty {
                        Button { s.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(muted).accessibilityLabel("Clear search")
                    }
                }.padding(.horizontal, 14).padding(.vertical, 8)
                    .background(soft, in: Capsule())
                ChoicePill(symbol: "person.2", title: s.filter == "All" ? "All speakers" : doc.name(s.filter),
                           heading: "Show", choices: [Choice(value: "All", title: "All speakers")] +
                            s.speakers.map { Choice(value: $0, title: doc.name($0)) },
                           selection: $s.filter, width: 220)
            }
            if !doc.segments.isEmpty {
                HStack(spacing: 8) {
                    if s.reviewCount > 0 || s.reviewOnly {
                        toggleChip(s.reviewCount == 1 ? "1 to review" : "\(s.reviewCount) to review",
                                   symbol: "exclamationmark.circle", on: s.reviewOnly, tint: accent) { s.reviewOnly.toggle() }
                            .help(s.reviewOnly ? "Show all segments" : "Show only segments that need review")
                        if s.reviewCount > 0 {
                            toggleChip("Confirm all", symbol: "checkmark", on: false) { s.confirmAllReviews() }
                                .help("Accept every speaker assignment in this transcript, including hidden segments.")
                        }
                    }
                    Spacer(minLength: 8)
                    toggleChip(playbackInteraction.following ? "Following" : "Follow playback", symbol: "scope",
                               on: playbackInteraction.following) {
                        playbackInteraction.following.toggle()
                        if playbackInteraction.following { playbackInteraction.request = UUID() }
                    }.help("Jump to the current segment and follow playback. Scroll manually to stop.")
                }
            }
        }.padding(.leading, 12).padding(.trailing, 24).padding(.bottom, 12)
    }

    func toggleChip(_ title: String, symbol: String, on: Bool, tint: Color = textColor,
                    action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(uiFont(12, weight: .medium))
                .padding(.horizontal, 11).padding(.vertical, 6)
                .foregroundStyle(on ? ink : (tint == textColor ? muted : tint))
                .background(on ? tint : soft, in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityValue(on ? "On" : "Off")
    }

    func savedCard(_ saved: URL) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 40)).foregroundStyle(palette[1])
            Text("Transcript saved").font(uiFont(22, weight: .semibold))
            VStack(spacing: 4) {
                Text(saved.lastPathComponent).font(uiFont(14)).textSelection(.enabled)
                Text(saved.deletingLastPathComponent().path).font(uiFont(12)).foregroundStyle(muted)
                    .textSelection(.enabled).multilineTextAlignment(.center)
            }
            HStack(spacing: 10) {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([saved]) }
                    .buttonStyle(QuietButtonStyle(primary: true))
                Button("View transcript") { s.quickExport = false }.buttonStyle(QuietButtonStyle())
            }.padding(.top, 4)
        }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func followPlayback(_ proxy: ScrollViewProxy, force: Bool = false) {
        guard playbackInteraction.following, let doc = s.document else { return }
        let segment = doc.segments.first(where: { s.currentTime >= $0.start && s.currentTime < $0.end })
            ?? doc.segments.last(where: { $0.start <= s.currentTime }) ?? doc.segments.first
        guard let segment, s.visible.contains(where: { $0.id == segment.id }) else { return }
        guard force || playbackInteraction.lastFollowedSegment != segment.id else { return }
        playbackInteraction.lastFollowedSegment = segment.id
        withAnimation(.easeInOut(duration: 0.55)) { proxy.scrollTo(segment.id, anchor: .center) }
    }
}

private struct LibraryRow: View {
    @EnvironmentObject var s: Studio
    let doc: Transcript
    @StateObject private var ui = ViewState()

    var body: some View {
        let selected = s.document?.id == doc.id
        Button { s.open(doc) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(doc.title).font(uiFont(13, weight: selected ? .medium : .regular)).lineLimit(1)
                    .foregroundStyle(textColor)
                Text("\(stamp(doc.duration)) · \(doc.created.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Locale(identifier: "en_US"))))")
                    .font(uiFont(11)).foregroundStyle(muted).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).padding(.vertical, 8)
                .background(selected ? raised : (ui.hovered ? panel : .clear), in: rounded(Radius.control))
                .contentShape(rounded(Radius.control))
        }.buttonStyle(.plain).disabled(s.busy).help(doc.title).onHover { ui.hovered = $0 }
    }
}
