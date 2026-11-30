import SwiftUI
import AppKit
import AVKit
import UniformTypeIdentifiers

/// Playback position changes many times a second. Keeping it out of Studio means a
/// tick redraws only the player and the follow logic, not the whole transcript.
@MainActor final class PlaybackClock: ObservableObject {
    @Published var time = 0.0
    @Published var isPlaying = false
    @Published var duration = 0.0
}

@MainActor final class Studio: ObservableObject {
    @Published var history: [Transcript] = []
    @Published var document: Transcript?
    @Published var source: URL?
    @Published var player: AVPlayer? {
        didSet {
            if let timeObserver { oldValue?.removeTimeObserver(timeObserver) }
            timeObserver = nil
            player?.volume = playbackVolume
            currentTime = 0; playbackDuration = 0; isPlaying = false
            guard startsTicker, let player else { return }
            // 10 Hz keeps the highlighted segment within a frame or two of the audio.
            timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
                MainActor.assumeIsolated { self?.playbackTicked(time.seconds) }
            }
        }
    }
    let clock = PlaybackClock()
    private var timeObserver: Any?
    var isPlaying: Bool {
        get { clock.isPlaying }
        set { if clock.isPlaying != newValue { clock.isPlaying = newValue } }
    }
    var playbackDuration: Double {
        get { clock.duration }
        set { if clock.duration != newValue { clock.duration = newValue } }
    }
    @Published var playbackVolume: Float = 1 {
        didSet { player?.volume = playbackVolume }
    }
    @Published var busy = false
    @Published var stage = "" {
        didSet {
            if stage != oldValue { processingFraction = nil; processingDetail = "" }
        }
    }
    @Published var processingFraction: Double?
    @Published var processingDetail = ""
    @Published var error: String?
    /// Why the last run produced nothing; stays in the controls until the next action.
    @Published var transcriptionFailure: String?
    @Published var count = 0 {
        didSet { persistPreferences() }
    }
    @Published var mode: TranscriptionMode = .accurate {
        didSet { persistPreferences() }
    }
    @Published var fastModel: RecognitionModel = .automatic {
        didSet { persistPreferences() }
    }
    @Published var accurateModel: RecognitionModel = .qwen {
        didSet { persistPreferences() }
    }
    @Published var voiceModel: VoiceModel = .automatic {
        didSet { persistPreferences() }
    }
    @Published var oneSpeakerPerSource = true {
        didSet { persistPreferences() }
    }
    @Published var vocabulary = "" {
        didSet { persistPreferences() }
    }
    @Published var cloudLanguage: CloudLanguage = .automatic {
        didSet { persistPreferences() }
    }
    @Published private(set) var hasCloudKey = false
    @Published var modelInfo = ""
    var recognitionModel: RecognitionModel {
        get { mode == .fast ? fastModel : accurateModel }
        set {
            switch mode {
            case .fast: fastModel = newValue
            case .accurate: accurateModel = newValue
            case .cloud: break
            }
        }
    }
    @Published var quickExport = false {
        didSet { persistPreferences() }
    }
    @Published var quickFormat = "md" {
        didSet { persistPreferences() }
    }
    /// Where automatic saves go; nil keeps them next to the source file.
    @Published var saveFolder: URL? {
        didSet { persistPreferences() }
    }
    @Published var savedExportURL: URL?
    /// Files still waiting in a batch, in processing order.
    @Published private(set) var queue: [URL] = []
    /// "File 3 of 10 · lesson.mov" while a batch runs.
    @Published private(set) var batchLabel = ""
    /// Every file of the running batch with its state, for the queue list.
    @Published private(set) var batchItems: [BatchItem] = []
    /// Outcome of the last finished or stopped batch.
    @Published var batchSummary: String?
    private var batch = BatchProgress()
    /// The file the running transcription works on; the window may show another transcript meanwhile.
    @Published private(set) var jobSource: URL?
    /// Set when another transcript is opened while a job runs, so the job stops updating the window.
    @Published private(set) var leftJob = false
    /// Transcript the running job refines; nil for a new file.
    private var jobDocumentID: UUID?
    private var jobAudioInfo = ""
    private var jobModelInfo = ""
    /// True while the window shows the running transcription.
    var isViewingJob: Bool { busy && !leftJob }
    /// "3 / 10" while a batch runs.
    var jobPosition: String? {
        guard let current = batchItems.firstIndex(where: { $0.state == .running }) else { return nil }
        return "\(current + 1) / \(batchItems.count)"
    }
    @Published var audioInfo = ""
    @Published var audioLayout = "automatic"
    @Published var sourceProgress = ""
    @Published var search = ""
    @Published var filter = "All"
    @Published var reviewOnly = false
    @Published var selected: UUID?
    var currentTime: Double {
        get { clock.time }
        set { if clock.time != newValue { clock.time = newValue } }
    }
    @Published var showExport = false
    @Published private(set) var speakerRemovalUndo: Transcript?
    private var transcriptionService: (any TranscriptionServicing)?
    private var task: Task<Void, Never>?
    private var ticker: Timer?
    /// Seeks still in flight. The player reports the old position until a seek
    /// lands, so playback sync must not overwrite the requested time meanwhile.
    private var pendingSeeks = 0
    private var isRestoringPreferences = true
    private let startsTicker: Bool
    private let repository: any TranscriptRepository
    private let preferences: any PreferencesStoring
    private let credentials: (any CredentialStoring)?
    private let makeTranscriptionService: @MainActor () -> any TranscriptionServicing

    init(repository: any TranscriptRepository,
         preferences: any PreferencesStoring,
         credentials: (any CredentialStoring)? = nil,
         startTicker: Bool = true,
         makeTranscriptionService: @escaping @MainActor () -> any TranscriptionServicing) {
        self.repository = repository
        self.preferences = preferences
        self.credentials = credentials
        self.makeTranscriptionService = makeTranscriptionService
        self.startsTicker = startTicker
        let settings = preferences.load()
        mode = settings.mode
        fastModel = settings.fastModel
        accurateModel = settings.accurateModel
        voiceModel = settings.voiceModel
        vocabulary = settings.vocabulary
        oneSpeakerPerSource = settings.oneSpeakerPerSource
        count = settings.speakerCount
        cloudLanguage = settings.cloudLanguage
        quickExport = settings.quickExport
        quickFormat = settings.quickFormat
        saveFolder = settings.saveFolder.map { URL(fileURLWithPath: $0, isDirectory: true) }
        hasCloudKey = credentials?.hasSecret ?? false
        isRestoringPreferences = false
        do { history = try repository.load() }
        catch { self.error = "Could not load the library: \(error.localizedDescription)" }
        guard startTicker else { return }
        ticker = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let playing = self.player?.timeControlStatus == .playing
                if self.isPlaying != playing { self.isPlaying = playing }
                let rawDuration = self.player?.currentItem?.duration.seconds ?? 0
                let duration = rawDuration.isFinite ? max(0, rawDuration) : 0
                if self.playbackDuration != duration { self.playbackDuration = duration }
                self.refreshStage()
            }
        }
    }
    deinit { ticker?.invalidate() }

    private func playbackTicked(_ rawTime: Double) {
        let time = rawTime.isFinite ? rawTime : 0
        guard pendingSeeks == 0, abs(currentTime - time) > 0.001 else { return }
        currentTime = time
        syncSelection(to: time)
    }

    func choose() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.movie, .audio]
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.message = "Choose one file, several files or a folder. Several files are transcribed one after another."
        p.begin { [weak self] response in
            let urls = p.urls
            if response == .OK, !urls.isEmpty { Task { @MainActor in self?.open(urls) } }
        }
    }
    func chooseSaveFolder() {
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true
        p.prompt = "Use Folder"
        p.directoryURL = saveFolder ?? source?.deletingLastPathComponent()
        p.begin { [weak self] response in
            if response == .OK, let url = p.url { Task { @MainActor in self?.saveFolder = url } }
        }
    }

    /// "next to the source file" or "in <folder>", for interface copy.
    var saveDestinationText: String {
        saveFolder.map { "in \($0.lastPathComponent)" } ?? "next to the source file"
    }

    /// One file opens as before; several files or a folder start a batch.
    func open(_ urls: [URL]) {
        guard !busy else { return }
        let media = MediaFiles.expand(urls)
        if media.isEmpty {
            error = "No audio or video files found. Choose MP4, MOV, M4A, MP3 or WAV files."
        } else if media.count == 1 && urls.count == 1 && !MediaFiles.isFolder(urls[0]) {
            load(media[0])
        } else {
            startBatch(media)
        }
    }

    /// Transcribes `files` one after another and saves each result automatically.
    /// Files that already have a saved transcript in the destination are skipped.
    func startBatch(_ files: [URL]) {
        guard !busy else { return }
        if mode == .cloud && !hasCloudKey {
            error = "Add your Deepgram API key before transcribing several files."
            return
        }
        let format = quickFormat
        let pending = files.filter { file in
            let folder = saveFolder ?? file.deletingLastPathComponent()
            let target = folder.appendingPathComponent(Transcript.savedName(for: file, format: format))
            return !FileManager.default.fileExists(atPath: target.path)
        }
        batch = BatchProgress(total: pending.count, skipped: files.count - pending.count)
        batchSummary = nil; error = nil; transcriptionFailure = nil
        queue = pending
        batchItems = pending.map { BatchItem(url: $0) }
        leftJob = false
        runNextInBatch()
    }

    private func runNextInBatch() {
        guard !queue.isEmpty else { finishBatch(stopped: false); return }
        let next = queue.removeFirst()
        batch.index += 1
        setBatchState(.running, at: batch.index - 1)
        batchLabel = "File \(batch.index) of \(batch.total) · \(next.lastPathComponent)"
        // A transcript opened meanwhile stays on screen; the queue moves on behind it.
        if !leftJob {
            source = next; player?.pause(); player = AVPlayer(url: next)
            document = nil; selected = nil; search = ""; filter = "All"; reviewOnly = false
            audioInfo = ""; audioLayout = "automatic"; modelInfo = ""
        }
        transcribe(file: next, quickExport: true, inBatch: true)
    }

    /// Returns the window to the running transcription.
    func showJob() {
        guard busy, let jobSource else { return }
        leftJob = false
        speakerRemovalUndo = nil; savedExportURL = nil
        source = jobSource; player?.pause(); player = AVPlayer(url: jobSource)
        document = jobDocumentID.flatMap { id in history.first { $0.id == id } }
        selected = nil; search = ""; filter = "All"; reviewOnly = false
        audioInfo = jobAudioInfo; modelInfo = jobModelInfo; audioLayout = "automatic"
    }

    /// Fixed mid-batch state for UI snapshots only; runs nothing. `browsing` opens
    /// the newest transcript as if the user had left the queue.
    func showSnapshotBatch(_ files: [URL], browsing: Bool = false) {
        batchItems = files.enumerated().map { i, url in
            BatchItem(url: url, state: i < 2 ? .saved : i == 2 ? .running : .waiting)
        }
        if let current = batchItems.first(where: { $0.state == .running }) { load(current.url); jobSource = current.url }
        busy = true; stage = "Transcribing with Deepgram…"; processingFraction = 0.4
        if browsing, let doc = history.first { open(doc) }
    }

    private func setBatchState(_ state: BatchItem.State, at index: Int) {
        guard batchItems.indices.contains(index) else { return }
        batchItems[index].state = state
    }

    private func finishBatch(stopped: Bool) {
        let remaining = queue.count
        queue = []; batchLabel = ""; batchItems = []
        var parts = ["Saved \(batch.saved) of \(batch.total + batch.skipped)"]
        if batch.skipped > 0 { parts.append("\(batch.skipped) already transcribed") }
        if !batch.failed.isEmpty { parts.append("\(batch.failed.count) failed: \(batch.failed.joined(separator: ", "))") }
        if stopped && remaining > 0 { parts.append("stopped with \(remaining) not started") }
        batchSummary = parts.joined(separator: " · ")
        // The summary lists failures; the last file's own message would repeat it.
        transcriptionFailure = nil
        batch = BatchProgress()
    }
    func load(_ url: URL) {
        guard !busy else { return }
        speakerRemovalUndo = nil
        source = url; player?.pause(); player = AVPlayer(url: url)
        document = nil; selected = nil; error = nil; transcriptionFailure = nil; search = ""; filter = "All"; reviewOnly = false
        savedExportURL = nil
        audioInfo = ""; audioLayout = "automatic"; modelInfo = ""
        if quickExport { transcribe(quickExport: true) }
    }
    /// Opens a saved transcript. While a job runs, the job keeps going in the
    /// background unless this is the transcript it refines.
    func open(_ doc: Transcript) {
        if busy { leftJob = doc.id != jobDocumentID }
        speakerRemovalUndo = nil
        savedExportURL = nil
        audioInfo = doc.audioLayout ?? ""; audioLayout = "automatic"
        modelInfo = doc.modelSummary ?? ""
        let sourceURL = URL(fileURLWithPath: doc.sourcePath)
        document = doc; source = sourceURL; transcriptionFailure = nil
        player?.pause(); player = AVPlayer(url: sourceURL); selected = nil; filter = "All"; search = ""
        reviewOnly = false
        if !FileManager.default.fileExists(atPath: doc.sourcePath) {
            error = "Source file is unavailable. You can edit and export the transcript. Restore the file to play it: \(doc.sourcePath)"
        } else { error = nil }
    }
    func newDocument() { guard !busy else { return }; player?.pause(); player = nil; source = nil; document = nil; error = nil; transcriptionFailure = nil; audioInfo = ""; audioLayout = "automatic"; modelInfo = "" }
    func save() {
        guard let doc = document else { return }
        store(doc)
    }
    private func store(_ doc: Transcript) {
        if let index = history.firstIndex(where: { $0.id == doc.id }) { history[index] = doc }
        else { history.insert(doc, at: 0) }
        persistHistory()
    }
    private func persistHistory() {
        do {
            try repository.save(history)
        } catch { self.error = "Could not save changes: \(error.localizedDescription)" }
    }
    /// Moves transcripts between Done and Settled.
    func setSettled(_ ids: Set<UUID>, _ settled: Bool) {
        var changed = false
        for i in history.indices where ids.contains(history[i].id) && history[i].isSettled != settled {
            history[i].settled = settled; changed = true
        }
        guard changed else { return }
        if let id = document?.id, ids.contains(id) { document?.settled = settled }
        persistHistory()
    }
    func settleAll() { setSettled(Set(history.filter { !$0.isSettled }.map(\.id)), true) }
    @discardableResult
    func clearLibrary() -> Bool {
        guard !busy, !history.isEmpty else { return false }
        do {
            // Persist first: a failed write must leave the library intact.
            try repository.save([])
        } catch {
            self.error = "Could not clear the library: \(error.localizedDescription)"
            return false
        }
        history = []
        newDocument()
        speakerRemovalUndo = nil
        savedExportURL = nil
        selected = nil
        search = ""; filter = "All"; reviewOnly = false
        currentTime = 0; stage = ""
        return true
    }
    func togglePlayback() {
        guard let player else { return }
        if player.timeControlStatus != .paused {
            player.pause(); isPlaying = false
        } else {
            if playbackDuration > 0, currentTime >= playbackDuration - 0.1 {
                player.seek(to: .zero)
            }
            player.play(); isPlaying = true
        }
    }
    func seekPlayback(to time: Double) {
        guard time.isFinite else { return }
        let target = min(max(0, time), playbackDuration)
        currentTime = target
        syncSelection(to: target)
        exactSeek(to: target)
    }
    func seek(_ segment: Utterance) {
        selected = segment.id
        currentTime = segment.start
        exactSeek(to: segment.start)
        player?.play()
        isPlaying = true
    }
    private func exactSeek(to time: Double) {
        guard let player else { return }
        pendingSeeks += 1
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.pendingSeeks -= 1 }
        }
    }
    /// The segment to highlight at `time`. Segments from separate tracks overlap, so
    /// the current selection wins while it still covers the time; otherwise the
    /// segment that started most recently does.
    func segment(at time: Double) -> Utterance? {
        let segments = document?.segments ?? []
        if let selected, let current = segments.first(where: { $0.id == selected }),
           time >= current.start, time < current.end { return current }
        return segments.filter { time >= $0.start && time < $0.end }.max { $0.start < $1.start }
    }
    func syncSelection(to time: Double) {
        if let segment = segment(at: time), segment.id != selected { selected = segment.id }
    }
    func rename(_ speaker: String, _ name: String) { speakerRemovalUndo = nil; document?.names[speaker] = name; save() }
    func update(_ id: UUID, text: String? = nil, speaker: String? = nil, reviewed: Bool = false) {
        speakerRemovalUndo = nil
        document?.updateSegment(id, text: text, speaker: speaker, reviewed: reviewed)
        save()
    }
    var reviewCount: Int { document?.reviewCount ?? 0 }
    func confirmAllReviews() {
        speakerRemovalUndo = nil
        document?.confirmAllReviews()
        save()
    }
    func addSpeaker() {
        guard var doc = document else { return }
        speakerRemovalUndo = nil
        var n = 1
        while speakers.contains("Speaker \(n)") { n += 1 }
        doc.names["Speaker \(n)"] = "Speaker \(n)"; document = doc; save()
    }
    func removeSpeaker(_ speaker: String) {
        guard !isViewingJob, var doc = document, !Transcript.isUnknown(speaker) else { return }
        speakerRemovalUndo = doc
        doc.removeSpeaker(speaker)
        document = doc
        if filter == speaker { filter = doc.speakers.contains("Unknown") ? "Unknown" : "All" }
        save()
    }
    func undoSpeakerRemoval() {
        guard let previous = speakerRemovalUndo, previous.id == document?.id else { return }
        document = previous
        speakerRemovalUndo = nil
        filter = "All"
        save()
    }
    var speakers: [String] { Array(Set((document?.speakers ?? []) + Array(document?.names.keys ?? Dictionary<String,String>().keys))).sorted() }
    var visible: [Utterance] {
        (document?.segments ?? []).filter {
            (filter == "All" || $0.speaker == filter) && (!reviewOnly || $0.needsReview) &&
            (search.isEmpty || $0.text.localizedCaseInsensitiveContains(search) || (document?.name($0.speaker) ?? "").localizedCaseInsensitiveContains(search))
        }
    }
    func color(_ speaker: String) -> Color { palette[(speakers.firstIndex(of: speaker) ?? 0) % palette.count] }
    private func persistPreferences() {
        guard !isRestoringPreferences else { return }
        preferences.save(TranscriptionPreferences(speakerCount: count, mode: mode,
            fastModel: fastModel, accurateModel: accurateModel, voiceModel: voiceModel,
            oneSpeakerPerSource: oneSpeakerPerSource, vocabulary: vocabulary, cloudLanguage: cloudLanguage,
            quickExport: quickExport, quickFormat: quickFormat, saveFolder: saveFolder?.path))
    }

    /// Returns false and sets `error` when the key could not be stored.
    @discardableResult
    func saveCloudKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let credentials, !trimmed.isEmpty else { return false }
        do { try credentials.save(trimmed); hasCloudKey = true; error = nil; return true }
        catch { self.error = "Could not save the Deepgram key: \(error.localizedDescription)"; return false }
    }

    func removeCloudKey() {
        guard let credentials else { return }
        do { try credentials.delete(); hasCloudKey = false }
        catch { self.error = "Could not remove the Deepgram key: \(error.localizedDescription)" }
    }

    func cancel() {
        batch.stopping = !batchLabel.isEmpty
        task?.cancel()
        transcriptionService?.cancel()
        stage = "Stopping…"
    }

    func refreshStage() {
        guard busy, task?.isCancelled != true else { return }
        transcriptionService?.refreshProgress()
    }

    private func apply(_ progress: TranscriptionProgress) {
        stage = progress.stage
        processingFraction = progress.fraction
        processingDetail = progress.detail
        jobAudioInfo = progress.audioInfo
        jobModelInfo = progress.modelInfo
        if !leftJob { audioInfo = progress.audioInfo; modelInfo = progress.modelInfo }
        sourceProgress = progress.sourceProgress
    }

    /// Transcribes `file`, or the open source. A batch passes each file and keeps
    /// going while the window shows another transcript.
    func transcribe(file: URL? = nil, quickExport: Bool = false, inBatch: Bool = false) {
        guard let source = file ?? source, !busy else { return }
        if !inBatch { leftJob = false }
        if !leftJob { speakerRemovalUndo = nil; savedExportURL = nil }
        let previous = inBatch ? nil : document
        let request = TranscriptionRequest(source: source, speakerCount: count, mode: mode,
            model: recognitionModel, voiceModel: voiceModel, vocabulary: vocabulary,
            audioLayout: inBatch ? "automatic" : audioLayout, oneSpeakerPerSource: oneSpeakerPerSource, cloudLanguage: cloudLanguage)
        let outputFormat = quickFormat
        let outputFolder = saveFolder
        let name = source.lastPathComponent
        let service = makeTranscriptionService()
        service.onProgress = { [weak self] progress in self?.apply(progress) }
        transcriptionService = service
        jobSource = source; jobDocumentID = previous?.id
        jobAudioInfo = ""; jobModelInfo = ""
        busy = true
        error = nil
        transcriptionFailure = nil
        stage = "Preparing audio…"
        processingFraction = nil
        processingDetail = ""
        if !leftJob { player?.pause() }
        task = Task {
            var outcome = BatchOutcome.failed
            do {
            defer {
                service.onProgress = nil
                transcriptionService = nil
                busy = false
                sourceProgress = ""
                processingFraction = nil
                processingDetail = ""
            }
            do {
                let refined = try await service.transcribe(request, previous: previous)
                try Task.checkCancellation()
                // New results wait in Done until the user settles them.
                var fresh = refined
                fresh.settled = false
                store(fresh)
                if !leftJob {
                    document = fresh
                    selected = nil
                    filter = "All"
                    reviewOnly = false
                }
                stage = refined.segments.isEmpty ? "No speech detected" : "Transcript ready"
                if quickExport {
                    stage = "Saving transcript…"
                    do {
                        let saved = try refined.writeTranscript(format: outputFormat, to: outputFolder)
                        if !leftJob { savedExportURL = saved }
                        stage = "Transcript saved"
                        outcome = .saved
                    } catch {
                        let place = outputFolder.map { "in \($0.path)" } ?? "next to the source file"
                        self.error = "Transcript ready, but it could not be saved \(place). Use Export to choose another folder. \(error.localizedDescription)"
                        stage = "Export failed"
                    }
                } else { outcome = .saved }
            } catch is CancellationError {
                outcome = .stopped
                stage = "Processing stopped"
                transcriptionFailure = "Transcription stopped. Nothing was saved."
            } catch {
                stage = "Could not process this file"
                transcriptionFailure = "Transcription failed. Nothing was saved. \(error.localizedDescription)"
            }
            }
            guard inBatch else { return }
            switch outcome {
            case .saved: batch.saved += 1
            case .failed: batch.failed.append(name)
            case .stopped: break
            }
            setBatchState(outcome == .saved ? .saved : outcome == .failed ? .failed : .waiting, at: batch.index - 1)
            if outcome == .stopped || batch.stopping { finishBatch(stopped: true) }
            else { runNextInBatch() }
        }
    }
    func export(_ format: String) {
        guard let doc = document else { return }
        let p = NSSavePanel()
        p.nameFieldStringValue = "\(doc.title).\(format)"
        p.directoryURL = URL(fileURLWithPath: doc.sourcePath).deletingLastPathComponent()
        p.isExtensionHidden = false
        p.begin { [weak self] response in
            guard response == .OK, let url = p.url else { return }
            do { try doc.exported(format).write(to: url, atomically: true, encoding: .utf8) }
            catch { Task { @MainActor in self?.error = error.localizedDescription } }
        }
    }
}


private enum BatchOutcome { case saved, failed, stopped }

struct BatchItem: Identifiable, Equatable {
    enum State { case waiting, running, saved, failed }
    let url: URL
    var state = State.waiting
    var id: URL { url }
}

private struct BatchProgress {
    var total = 0
    var skipped = 0
    var index = 0
    var saved = 0
    var failed: [String] = []
    var stopping = false
}

/// Resolves dropped or chosen items into media files; folders contribute their
/// top-level audio and video files in Finder name order.
enum MediaFiles {
    static func isFolder(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }
    static func isMedia(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .movie) || type.conforms(to: .audio)
    }
    static func expand(_ urls: [URL]) -> [URL] {
        var result: [URL] = []
        for url in urls {
            if isFolder(url) {
                let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles])) ?? []
                result += items.filter { !isFolder($0) && isMedia($0) }
                    .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            } else if isMedia(url) { result.append(url) }
        }
        var seen = Set<String>()
        return result.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }
}
