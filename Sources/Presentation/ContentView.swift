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

/// Keeps scrolled content from showing through the title bar and under the window controls.
private struct SolidToolbar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.scrollEdgeEffectStyle(.hard, for: .top)
                .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        } else if #available(macOS 15, *) {
            content.toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        } else {
            content
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var s: Studio
    @StateObject private var playbackInteraction = PlaybackInteraction()
    @StateObject private var ui = ViewState()
    @StateObject private var pasteMonitor = MediaPasteMonitor()
    @AppStorage("sidebarSettledOpen") private var settledOpen = false

    var body: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 340)
        } detail: {
            detail
        }
        .font(uiFont(13))
        .modifier(SolidToolbar())
        .sheet(isPresented: $ui.showAdvanced) { AdvancedSettings().environmentObject(s) }
        .alert("Clear library?", isPresented: $ui.showClearLibrary) {
            Button("Cancel", role: .cancel) { }
            Button("Clear Library", role: .destructive) { s.clearLibrary() }
        } message: {
            Text("All \(s.history.count) saved \(s.history.count == 1 ? "transcript" : "transcripts") will be removed, including speaker names and edits. Original recordings and exported files stay on your Mac.")
        }
        .onChange(of: s.document?.id) { _, _ in
            playbackInteraction.following = false
            playbackInteraction.lastFollowedSegment = nil
        }
        .onDrop(of: [.fileURL], isTargeted: $ui.dropTargeted) { providers in
            guard !s.busy, !providers.isEmpty else { return false }
            FileDrop.readAll(providers) { urls, failure in
                Task { @MainActor in
                    if !urls.isEmpty { s.open(urls) }
                    else if let failure { s.error = failure.localizedDescription }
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

    // MARK: Sidebar

    var librarySelection: Binding<UUID?> {
        Binding(get: { s.isViewingJob ? nil : s.document?.id },
                set: { id in if let id, let doc = s.history.first(where: { $0.id == id }) { s.open(doc) } })
    }

    /// Done fills the top; the running job and Settled are pinned at the bottom.
    /// Settled expands in place, so it always stays below everything else.
    var sidebar: some View {
        let done = s.history.filter { !$0.isSettled }
        let settled = s.history.filter(\.isSettled)
        return GeometryReader { geo in
            VStack(spacing: 0) {
                List(selection: librarySelection) {
                    if !done.isEmpty {
                        Section {
                            ForEach(done) { doc in libraryRow(doc) }
                        } header: {
                            HStack {
                                Text("Done")
                                Spacer()
                                Button("Settle All") { s.settleAll() }.buttonStyle(.borderless).font(uiFont(11))
                                    .help("Move every transcript in Done to Settled")
                            }.padding(.trailing, 8)
                        }
                    }
                }
                .listStyle(.sidebar)
                .overlay {
                    if s.history.isEmpty && !s.busy {
                        Text("Transcripts you create appear here.").font(uiFont(12)).foregroundStyle(muted)
                            .multilineTextAlignment(.center).padding(24)
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    if s.busy, let file = s.jobSource { jobPanel(file) }
                    if !settled.isEmpty {
                        settledHeader(settled.count)
                        if settledOpen {
                            List(selection: librarySelection) {
                                ForEach(settled) { doc in libraryRow(doc) }
                            }
                            .listStyle(.sidebar).scrollContentBackground(.hidden)
                            .frame(height: min(CGFloat(settled.count) * 44 + 12,
                                               geo.size.height * (done.isEmpty ? 0.7 : 0.5)))
                        }
                    }
                    Divider()
                    Label(s.mode == .cloud ? "Audio is sent to Deepgram" : "Processed on this Mac",
                          systemImage: s.mode == .cloud ? "cloud" : "lock")
                        .font(uiFont(11)).foregroundStyle(muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Sidebar.textInset).padding(.vertical, 10)
                }
            }
        }
        .toolbar {
            ToolbarItem {
                Button { s.newDocument() } label: { Label("New Transcription", systemImage: "square.and.pencil") }
                    .disabled(s.busy).help("New transcription (⌘N)")
            }
        }
    }

    func libraryRow(_ doc: Transcript) -> some View {
        LibraryRow(doc: doc).tag(doc.id)
            .contextMenu {
                if doc.isSettled {
                    Button("Move to Done") { s.setSettled([doc.id], false) }
                } else {
                    Button("Settle") { s.setSettled([doc.id], true) }
                }
                Button("Show Recording in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: doc.sourcePath)])
                }
                Divider()
                Button("Clear Library…", role: .destructive) { ui.showClearLibrary = true }.disabled(s.busy)
            }
    }

    func settledHeader(_ count: Int) -> some View {
        HStack(spacing: 6) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { settledOpen.toggle() } } label: {
                HStack(spacing: 6) {
                    Text("Settled").font(uiFont(11, weight: .semibold)).foregroundStyle(muted)
                    Spacer(minLength: 8)
                    Text("\(count)").font(uiFont(12).monospacedDigit()).foregroundStyle(muted)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(muted)
                        .rotationEffect(.degrees(settledOpen ? -90 : 0))
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityValue(settledOpen ? "Expanded" : "Collapsed")
                .help(settledOpen ? "Hide settled transcripts" : "Show settled transcripts")
            if settledOpen {
                Button { ui.showClearLibrary = true } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).foregroundStyle(muted).disabled(s.busy)
                    .help("Clear library").accessibilityLabel("Clear library")
            }
        }.padding(.horizontal, Sidebar.textInset).padding(.vertical, 10)
    }

    /// The running transcription, pinned above Settled. The row returns to it.
    func jobPanel(_ file: URL) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { ui.jobOpen.toggle() } } label: {
                HStack(spacing: 6) {
                    Text("Transcribing").font(uiFont(11, weight: .semibold)).foregroundStyle(muted)
                    Spacer(minLength: 8)
                    if let position = s.jobPosition {
                        Text(position).font(uiFont(11).monospacedDigit()).foregroundStyle(muted)
                    }
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(muted)
                        .rotationEffect(.degrees(ui.jobOpen ? 0 : -90))
                }.padding(.horizontal, Sidebar.textInset - Sidebar.cardInset).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityValue(ui.jobOpen ? "Expanded" : "Collapsed")
            if ui.jobOpen {
                Button { s.showJob() } label: {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.deletingPathExtension().lastPathComponent).font(uiFont(13, weight: .medium))
                                .lineLimit(1).truncationMode(.middle)
                            Text(s.stage).font(uiFont(11)).foregroundStyle(muted).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        ProgressView().controlSize(.small)
                    }.padding(.horizontal, Sidebar.textInset - Sidebar.cardInset).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(s.isViewingJob ? hover : soft, in: rounded(Radius.row))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .help(s.isViewingJob ? file.lastPathComponent : "Show the running transcription")
                    .contextMenu { Button("Stop") { s.cancel() } }
            }
        }.padding(.horizontal, Sidebar.cardInset).padding(.top, 10)
    }

    // MARK: Detail

    var detail: some View {
        main
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(ink)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let error = s.error { errorBanner(error).padding(.horizontal, 20).padding(.top, 12) }
            }
            .navigationTitle(s.document?.title ?? s.source?.deletingPathExtension().lastPathComponent ?? "VoiceScribe")
            .navigationSubtitle(subtitle)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if let doc = s.document {
                        if !doc.isSettled && !s.isViewingJob {
                            Button { s.setSettled([doc.id], true) } label: { Label("Settle", systemImage: "checkmark.circle") }
                                .help("Move this transcript from Done to Settled")
                        }
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString((try? doc.exported("txt")) ?? "", forType: .string)
                            ui.copied = true
                            Task { try? await Task.sleep(for: .seconds(1.4)); ui.copied = false }
                        } label: { Label("Copy", systemImage: ui.copied ? "checkmark" : "doc.on.doc") }
                            .help("Copy transcript")
                        ExportButton()
                    }
                    Button { ui.showAdvanced = true } label: { Label("Settings", systemImage: "gearshape") }
                        .help("Advanced settings")
                }
            }
    }

    var subtitle: String {
        guard let doc = s.document else { return "" }
        return "\(stamp(doc.duration)) · \(doc.speakerCount) \(doc.speakerCount == 1 ? "speaker" : "speakers") · \(doc.segments.count) segments"
    }

    @ViewBuilder var main: some View {
        if s.source == nil { dropZone }
        else if s.document == nil { setup }
        else { documentView }
    }

    func errorBanner(_ error: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(warning)
            Text(error).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button { s.error = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless).help("Dismiss message").accessibilityLabel("Dismiss message")
        }.font(uiFont(12)).padding(.horizontal, 12).padding(.vertical, 10)
            .card(warning.opacity(0.12), radius: Radius.row)
    }

    // MARK: Empty state

    var dropZone: some View {
        VStack(spacing: 14) {
            Image(systemName: "waveform").font(.system(size: 34, weight: .regular))
                .foregroundStyle(ui.dropTargeted ? accent : muted)
            VStack(spacing: 4) {
                Text("Drop Video or Audio Files").font(.title2.weight(.semibold))
                Text(s.quickExport ? "Each file will be transcribed and saved \(s.saveDestinationText)." : "MP4, MOV, M4A, MP3 or WAV. Drop several files or a folder to transcribe them one after another.")
                    .font(uiFont(13)).foregroundStyle(muted).multilineTextAlignment(.center)
            }
            Button { s.choose() } label: { Text("Choose Files…") }.pushButton(primary: true, size: .large)
        }.padding(40).frame(maxWidth: 520).frame(minHeight: 280)
            .background {
                rounded(14).strokeBorder(ui.dropTargeted ? accent : rule, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .background(ui.dropTargeted ? accent.opacity(0.06) : .clear, in: rounded(14))
            }
            .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.15), value: ui.dropTargeted)
    }

    // MARK: Setup

    var setup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                RecordingPlayer(height: 320)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Image(systemName: "doc").foregroundStyle(muted)
                        Text(s.source?.lastPathComponent ?? "").font(uiFont(13, weight: .medium)).lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        Button("Replace…") { s.choose() }.pushButton(size: .small).disabled(s.busy)
                    }
                    Divider()
                    TranscribeControls(showAdvanced: $ui.showAdvanced)
                }.card(padding: 16)
            }.frame(maxWidth: 680).padding(24).frame(maxWidth: .infinity)
        }
    }

    // MARK: Document

    var documentView: some View {
        HStack(alignment: .top, spacing: 0) {
            mediaColumn.frame(width: 340)
            Divider()
            transcriptColumn
        }.searchable(text: $s.search, placement: .toolbar, prompt: "Search transcript")
    }

    var mediaColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                RecordingPlayer(height: 180)
                TranscribeControls(showAdvanced: $ui.showAdvanced, compact: true).card(padding: 12)
                if s.document != nil { speakersCard }
                detailsCard
            }.padding(16)
        }
    }

    var speakersCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Speakers").font(uiFont(12, weight: .semibold)).foregroundStyle(muted)
                Spacer()
                Button { s.addSpeaker() } label: { Image(systemName: "plus") }
                    .buttonStyle(.borderless).help("Add speaker").accessibilityLabel("Add speaker")
            }.padding(.leading, 4).padding(.bottom, 4)
            ForEach(s.speakers, id: \.self) { speaker in
                HStack(spacing: 10) {
                    Circle().fill(s.color(speaker)).frame(width: 8, height: 8)
                    if Transcript.isUnknown(speaker) {
                        Text("Unknown speaker").foregroundStyle(muted)
                        Spacer()
                    } else {
                        TextField(speaker, text: Binding(get: { s.document?.name(speaker) ?? speaker },
                                                         set: { s.rename(speaker, $0) }))
                            .textFieldStyle(.plain).help("Speaker name")
                        Button { s.removeSpeaker(speaker) } label: { Image(systemName: "xmark") }
                            .buttonStyle(.borderless).foregroundStyle(muted).disabled(s.isViewingJob)
                            .accessibilityLabel("Remove \(s.document?.name(speaker) ?? speaker)")
                            .help("Remove speaker. Their segments become Unknown speaker and need review.")
                    }
                }.padding(.horizontal, 10).padding(.vertical, 6)
                    .background(soft, in: rounded(Radius.control))
            }
            if s.speakerRemovalUndo != nil {
                HStack {
                    Text("Speaker removed").foregroundStyle(muted)
                    Spacer()
                    Button("Undo") { s.undoSpeakerRemoval() }.pushButton(size: .small)
                }.font(uiFont(12)).padding(.top, 6).padding(.leading, 4)
            }
        }.card(padding: 12)
    }

    @ViewBuilder var detailsCard: some View {
        let elapsed = s.isViewingJob ? nil : s.document?.processingTimeLabel
        let warnings = s.document?.coverageWarnings ?? []
        if elapsed != nil || !s.audioInfo.isEmpty || !s.modelInfo.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                // The whole header row toggles; the chevron sits trailing and turns like a native disclosure.
                Button { withAnimation(.easeInOut(duration: 0.2)) { ui.detailsOpen.toggle() } } label: {
                    HStack {
                        Text(elapsed ?? "Processing details").font(uiFont(12, weight: .medium))
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                            .rotationEffect(.degrees(ui.detailsOpen ? 90 : 0))
                    }.padding(12).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityValue(ui.detailsOpen ? "Expanded" : "Collapsed")
                    .help(ui.detailsOpen ? "Hide processing details" : "Show processing details")
                if ui.detailsOpen {
                VStack(alignment: .leading, spacing: 8) {
                    if !s.modelInfo.isEmpty { Text(s.modelInfo) }
                    if !s.audioInfo.isEmpty { Text(s.audioInfo) }
                    if !warnings.isEmpty {
                        Text("Transcript warnings · \(warnings.count) spans").foregroundStyle(warning)
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(warnings.enumerated()), id: \.offset) { _, w in
                                    Text(w).fixedSize(horizontal: false, vertical: true)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.frame(maxHeight: 150)
                    }
                }.fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.bottom, 12)
                }
            }.font(uiFont(11)).foregroundStyle(muted).clipped()
                .card()
        }
    }

    var transcriptColumn: some View {
        VStack(spacing: 0) {
            if let saved = s.savedExportURL { savedBanner(saved) }
            if let doc = s.document {
                transcriptToolbar(doc)
                Divider()
                let visible = s.visible
                let speakers = s.speakers
                let colors = Dictionary(uniqueKeysWithValues: speakers.enumerated().map { ($1, palette[$0 % palette.count]) })
                let options = speakers.filter { !Transcript.isUnknown($0) }.map { SpeakerOption(id: $0, name: doc.name($0)) }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(visible) { segment in
                                SegmentRow(segment: segment, name: doc.name(segment.speaker),
                                           color: colors[segment.speaker] ?? palette[0],
                                           isSelected: s.selected == segment.id, speakerOptions: options, studio: s)
                                    .equatable().id(segment.id)
                            }
                            if visible.isEmpty {
                                Text(doc.segments.isEmpty ? "No speech detected" : (s.reviewOnly && s.reviewCount == 0 ? "All segments reviewed. Turn off the review filter to see the transcript." : "No matching segments"))
                                    .foregroundStyle(muted).padding(40)
                            }
                        }.background(ManualTranscriptScroll { playbackInteraction.following = false })
                            .padding(.horizontal, 12).padding(.vertical, 8)
                    }
                    .onChange(of: playbackInteraction.request) { _, _ in followPlayback(proxy, force: true) }
                    .background(PlaybackTick { followPlayback(proxy) })
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Full labels when they fit; otherwise the secondary toggles collapse to icons.
    func transcriptToolbar(_ doc: Transcript) -> some View {
        ViewThatFits(in: .horizontal) {
            transcriptControls(doc, density: .full)
            transcriptControls(doc, density: .reviewLabel)
            transcriptControls(doc, density: .icons)
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }

    func transcriptControls(_ doc: Transcript, density: ToolbarDensity) -> some View {
        HStack(spacing: 10) {
            Picker("Speaker", selection: $s.filter) {
                Text("All Speakers").tag("All")
                Divider()
                ForEach(s.speakers, id: \.self) { Text(doc.name($0)).tag($0) }
            }.labelsHidden().pickerStyle(.menu).fixedSize().help("Show segments from one speaker")
            if !doc.segments.isEmpty {
                if s.reviewCount > 0 || s.reviewOnly {
                    Toggle(isOn: $s.reviewOnly) {
                        Label(density == .icons ? "\(s.reviewCount)" : (s.reviewCount == 1 ? "1 to Review" : "\(s.reviewCount) to Review"),
                              systemImage: "exclamationmark.circle").labelStyle(.titleAndIcon)
                    }.toggleStyle(.button).tint(warning).fixedSize()
                        .help(s.reviewOnly ? "Show all segments" : "Show only segments that need review")
                    if s.reviewCount > 0 {
                        Button { s.confirmAllReviews() } label: { Label("Confirm All", systemImage: "checkmark") }
                            .pushButton().fixedSize()
                            .help("Accept every speaker assignment in this transcript, including hidden segments.")
                    }
                }
                Spacer(minLength: 0)
                Toggle(isOn: Binding(get: { playbackInteraction.following }, set: { on in
                    playbackInteraction.following = on
                    if on { playbackInteraction.request = UUID() }
                })) { Label("Follow Playback", systemImage: "scope") }
                    .toggleStyle(.button).fixedSize()
                    .help("Jump to the current segment and follow playback. Scroll manually to stop.")
            } else { Spacer() }
        }.labelStyle(TitleOrIcon(iconOnly: density != .full))
    }

    func savedBanner(_ saved: URL) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(Color(nsColor: .systemGreen))
            VStack(alignment: .leading, spacing: 2) {
                Text("Saved \(saved.lastPathComponent)").font(uiFont(13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(saved.deletingLastPathComponent().path).font(uiFont(11)).foregroundStyle(muted)
                    .lineLimit(1).truncationMode(.middle).help(saved.path)
            }
            Spacer(minLength: 8)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([saved]) }.pushButton()
            Button { s.savedExportURL = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless).help("Dismiss").accessibilityLabel("Dismiss")
        }.padding(12).card(Color(nsColor: .systemGreen).opacity(0.10))
            .padding(.horizontal, 16).padding(.top, 12)
    }

    private func followPlayback(_ proxy: ScrollViewProxy, force: Bool = false) {
        guard playbackInteraction.following, let doc = s.document else { return }
        let time = s.currentTime
        let segment = s.segment(at: time)
            ?? doc.segments.last(where: { $0.start <= time }) ?? doc.segments.first
        guard let segment, force || playbackInteraction.lastFollowedSegment != segment.id else { return }
        let visible = s.visible
        guard let target = visible.firstIndex(where: { $0.id == segment.id }) else { return }
        let previous = playbackInteraction.lastFollowedSegment.flatMap { id in visible.firstIndex { $0.id == id } }
        playbackInteraction.lastFollowedSegment = segment.id
        // Lazy rows far away have estimated heights, so an animated scroll there lands
        // short and then jumps. Animate only short steps; jump straight to distant rows.
        if let previous, abs(target - previous) <= 3 {
            withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(segment.id, anchor: .center) }
        } else {
            proxy.scrollTo(segment.id, anchor: .center)
        }
    }
}

/// Observes only the playback clock, so ticks do not redraw the transcript.
private struct PlaybackTick: View {
    @EnvironmentObject var clock: PlaybackClock
    let action: () -> Void
    var body: some View {
        Color.clear.onChange(of: clock.time) { _, _ in action() }
    }
}

private struct LibraryRow: View {
    let doc: Transcript

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(doc.title).lineLimit(1)
            Text("\(stamp(doc.duration)) · \(doc.created.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Locale(identifier: "en_US"))))")
                .font(uiFont(11)).foregroundStyle(muted).lineLimit(1)
        }.padding(.vertical, 2).help(doc.title)
    }
}

/// Shared sidebar insets: text lines up with the native list rows, cards with their highlight.
private enum Sidebar {
    static let textInset: CGFloat = 16
    static let cardInset: CGFloat = 10
}

/// Steps the transcript controls take, widest first, so they shrink instead of clipping.
enum ToolbarDensity { case full, reviewLabel, icons }

private struct TitleOrIcon: LabelStyle {
    let iconOnly: Bool
    func makeBody(configuration: Configuration) -> some View {
        if iconOnly { configuration.icon } else { Label(configuration) }
    }
}
