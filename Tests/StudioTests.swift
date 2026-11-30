import Foundation

private final class MemoryRepository: TranscriptRepository {
    var records: [Transcript] = []
    var failWrites = false
    func load() throws -> [Transcript] { records }
    func save(_ transcripts: [Transcript]) throws {
        if failWrites { throw CocoaError(.fileWriteNoPermission) }
        records = transcripts
    }
}

private final class MemoryPreferences: PreferencesStoring {
    var value = TranscriptionPreferences()
    var saveCount = 0
    func load() -> TranscriptionPreferences { value }
    func save(_ preferences: TranscriptionPreferences) { saveCount += 1; value = preferences }
}

@MainActor private final class ControlledTranscription: TranscriptionServicing {
    var onProgress: ((TranscriptionProgress) -> Void)?
    var request: TranscriptionRequest?
    var previous: Transcript?
    var cancelled = false
    var waitForCancellation = false
    var failure: Error?
    var result = Transcript(title: "Synthetic", sourcePath: "/tmp/synthetic.wav", duration: 2,
        segments: [Utterance(start: 0, end: 2, text: "Test", speaker: "Speaker 1", needsReview: false)])

    func transcribe(_ request: TranscriptionRequest, previous: Transcript?) async throws -> Transcript {
        self.request = request
        self.previous = previous
        onProgress?(TranscriptionProgress(stage: "Working", fraction: 0.5, detail: "Synthetic"))
        if waitForCancellation { try await Task.sleep(nanoseconds: 30_000_000_000) }
        if let failure { throw failure }
        return result
    }
    func refreshProgress() { }
    func cancel() { cancelled = true }
}

/// Echoes the requested file so automatic saves use its name; fails for "bad" files.
@MainActor private final class EchoTranscription: TranscriptionServicing {
    var onProgress: ((TranscriptionProgress) -> Void)?
    var requested: [String] = []
    func transcribe(_ request: TranscriptionRequest, previous: Transcript?) async throws -> Transcript {
        requested.append(request.source.lastPathComponent)
        if request.source.lastPathComponent.hasPrefix("bad") { throw CocoaError(.fileReadCorruptFile) }
        return Transcript(title: request.source.lastPathComponent, sourcePath: request.source.path, duration: 1,
            segments: [Utterance(start: 0, end: 1, text: "Hi", speaker: "Speaker 1", needsReview: false)])
    }
    func refreshProgress() { }
    func cancel() { }
}

/// Finishes files only when the test releases them.
@MainActor private final class GatedTranscription: TranscriptionServicing {
    var onProgress: ((TranscriptionProgress) -> Void)?
    var started = 0
    var released = 0
    func transcribe(_ request: TranscriptionRequest, previous: Transcript?) async throws -> Transcript {
        started += 1
        let turn = started
        while released < turn { try await Task.sleep(nanoseconds: 5_000_000) }
        return Transcript(title: request.source.lastPathComponent, sourcePath: request.source.path, duration: 1,
            segments: [Utterance(start: 0, end: 1, text: "Hi", speaker: "Speaker 1", needsReview: false)])
    }
    func refreshProgress() { }
    func cancel() { }
}

@main struct StudioTests {
    @MainActor static func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        preconditionFailure("Condition was not met")
    }

    @MainActor static func waitUntilIdle(_ studio: Studio) async throws {
        for _ in 0..<500 {
            if !studio.busy { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        preconditionFailure("View model did not finish")
    }

    @MainActor static func main() async throws {
        let repository = MemoryRepository()
        let preferences = MemoryPreferences()
        preferences.value = TranscriptionPreferences(speakerCount: 3, mode: .fast, fastModel: .parakeet,
            accurateModel: .qwenSmall, voiceModel: .community, oneSpeakerPerSource: true, vocabulary: "Swift")
        let service = ControlledTranscription()
        let studio = Studio(repository: repository, preferences: preferences, startTicker: false) { service }
        assert(studio.count == 3 && studio.mode == .fast && studio.accurateModel == .qwenSmall)
        assert(studio.voiceModel == .community && studio.oneSpeakerPerSource && studio.vocabulary == "Swift")
        assert(preferences.saveCount == 0)
        let quickPreferences = MemoryPreferences()
        quickPreferences.value.quickExport = true; quickPreferences.value.quickFormat = "srt"
        let quick = Studio(repository: MemoryRepository(), preferences: quickPreferences, startTicker: false) { ControlledTranscription() }
        assert(quick.quickExport && quick.quickFormat == "srt" && quickPreferences.saveCount == 0)
        quick.quickExport = false
        assert(!quickPreferences.value.quickExport && quickPreferences.value.quickFormat == "srt")
        studio.source = URL(fileURLWithPath: "/tmp/synthetic.wav")
        studio.count = 2
        studio.mode = .fast
        studio.fastModel = .parakeet
        studio.oneSpeakerPerSource = true
        studio.vocabulary = "SwiftUI"
        assert(preferences.value.oneSpeakerPerSource && preferences.value.vocabulary == "SwiftUI")
        studio.transcribe()
        assert(studio.busy)
        // Changes after Start must not mutate the request already submitted.
        studio.count = 4
        try await waitUntilIdle(studio)
        assert(service.request?.speakerCount == 2 && service.request?.oneSpeakerPerSource == true)
        assert(service.request?.model == .parakeet)
        assert(studio.document?.id == service.result.id && repository.records.count == 1)
        assert(studio.stage == "Transcript ready" && service.onProgress == nil)
        assert(studio.processingFraction == nil && studio.processingDetail.isEmpty)
        studio.rename("Speaker 1", "Voice")
        studio.removeSpeaker("Speaker 1")
        assert(studio.document?.segments[0].speaker == "Unknown")
        studio.undoSpeakerRemoval()
        assert(studio.document?.names["Speaker 1"] == "Voice")
        assert(repository.records[0].segments[0].speaker == "Speaker 1")

        repository.failWrites = true
        let currentID = studio.document?.id
        assert(!studio.clearLibrary())
        assert(studio.document?.id == currentID && studio.history.count == 1)
        assert(repository.records.count == 1 && studio.error != nil)
        repository.failWrites = false

        service.waitForCancellation = true
        studio.transcribe()
        await Task.yield()
        studio.cancel()
        assert(studio.stage == "Stopping…")
        try await waitUntilIdle(studio)
        assert(service.cancelled && studio.stage == "Processing stopped" && studio.transcriptionFailure != nil)
        assert(studio.document?.id == currentID && repository.records.count == 1)
        service.waitForCancellation = false
        service.failure = CocoaError(.fileReadCorruptFile)
        studio.transcribe()
        try await waitUntilIdle(studio)
        assert(studio.stage == "Could not process this file" && studio.transcriptionFailure?.contains("Nothing was saved") == true)
        assert(studio.document?.id == currentID && repository.records.count == 1)
        studio.transcriptionFailure = "stale"
        studio.open(studio.document!)
        assert(studio.transcriptionFailure == nil)
        assert(studio.clearLibrary())
        assert(repository.records.isEmpty && studio.document == nil && studio.history.isEmpty)
        print("PASS: request snapshots, editing/undo, failed clear, cancellation, errors and service cleanup")

        // Overlapping segments from separate tracks: a clicked segment stays selected
        // while it covers the time, otherwise the most recently started one wins.
        let overlap = Studio(repository: MemoryRepository(), preferences: MemoryPreferences(), startTicker: false) { ControlledTranscription() }
        let a = Utterance(start: 41, end: 46, text: "A", speaker: "Source 1", needsReview: false)
        let b = Utterance(start: 44, end: 45, text: "B", speaker: "Source 2", needsReview: false)
        let c = Utterance(start: 46, end: 50, text: "C", speaker: "Source 1", needsReview: false)
        overlap.document = Transcript(title: "Overlap", sourcePath: "/tmp/overlap.wav", duration: 50, segments: [a, b, c])
        overlap.syncSelection(to: 44.2)
        assert(overlap.selected == b.id)
        overlap.seek(c)
        assert(overlap.selected == c.id && overlap.currentTime == 46)
        overlap.seek(b)
        overlap.syncSelection(to: 44.5)
        assert(overlap.selected == b.id)
        overlap.selected = a.id
        overlap.syncSelection(to: 44.5)
        assert(overlap.selected == a.id)
        overlap.syncSelection(to: 47)
        assert(overlap.selected == c.id && overlap.segment(at: 60) == nil)
        print("PASS: segment selection with overlapping tracks and clicked segments")

        // Batch: a folder expands to its media files in name order, existing
        // transcripts in the save folder are skipped, failures do not stop the queue.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("voicescribe-batch-\(UUID().uuidString)")
        let lessons = root.appendingPathComponent("lessons"), saved = root.appendingPathComponent("transcripts")
        try FileManager.default.createDirectory(at: lessons, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["lesson-10.mov", "lesson-2.mov", "lesson-1.mp4", "bad-3.mov", "notes.txt"] {
            try Data().write(to: lessons.appendingPathComponent(name))
        }
        try Data("old".utf8).write(to: saved.appendingPathComponent("lesson-1-transcribed.md"))
        let batchPreferences = MemoryPreferences()
        let echo = EchoTranscription()
        let batchStudio = Studio(repository: MemoryRepository(), preferences: batchPreferences, startTicker: false) { echo }
        batchStudio.saveFolder = saved
        assert(batchPreferences.value.saveFolder == saved.path)
        batchStudio.open([lessons])
        for _ in 0..<500 where batchStudio.batchSummary == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        assert(echo.requested == ["bad-3.mov", "lesson-2.mov", "lesson-10.mov"], "\(echo.requested)")
        let files = try FileManager.default.contentsOfDirectory(atPath: saved.path).sorted()
        assert(files == ["lesson-1-transcribed.md", "lesson-10-transcribed.md", "lesson-2-transcribed.md"], "\(files)")
        let kept = try String(contentsOf: saved.appendingPathComponent("lesson-1-transcribed.md"), encoding: .utf8)
        assert(kept == "old")
        let summary = batchStudio.batchSummary ?? ""
        assert(summary.contains("Saved 2 of 4") && summary.contains("1 already transcribed") && summary.contains("bad-3.mov"), summary)
        assert(!batchStudio.busy && batchStudio.queue.isEmpty && batchStudio.batchLabel.isEmpty && batchStudio.batchItems.isEmpty)
        assert(batchStudio.history.count == 2)
        batchStudio.saveFolder = nil
        assert(batchPreferences.value.saveFolder == nil)
        print("PASS: batch transcription, save folder, skipping and failures")

        // Browsing during a batch: an opened transcript stays on screen while files
        // finish behind it; results land in Done; the job can be shown again.
        let browseRoot = root.appendingPathComponent("browse")
        try FileManager.default.createDirectory(at: browseRoot, withIntermediateDirectories: true)
        let first = browseRoot.appendingPathComponent("a.mov"), second = browseRoot.appendingPathComponent("b.mov")
        for file in [first, second] { try Data().write(to: file) }
        let browseRepository = MemoryRepository()
        var old = Transcript(title: "old", sourcePath: "/tmp/old.wav", duration: 3,
            segments: [Utterance(start: 0, end: 3, text: "Old", speaker: "Speaker 1", needsReview: false)])
        old.settled = true
        browseRepository.records = [old]
        let gated = GatedTranscription()
        let browse = Studio(repository: browseRepository, preferences: MemoryPreferences(), startTicker: false) { gated }
        browse.saveFolder = saved
        browse.open([first, second])
        try await waitFor { gated.started == 1 }
        assert(browse.isViewingJob && browse.source == first && browse.jobSource == first && browse.jobPosition == "1 / 2")
        browse.open(old)
        assert(browse.busy && !browse.isViewingJob && browse.document?.id == old.id)
        gated.released = 1
        try await waitFor { gated.started == 2 }
        assert(browse.document?.id == old.id && browse.source?.path == old.sourcePath && browse.savedExportURL == nil)
        assert(browse.history.count == 2 && browse.history[0].title == "a.mov" && browse.history[0].settled == false)
        assert(browse.jobSource == second && browse.jobPosition == "2 / 2")
        browse.showJob()
        assert(browse.isViewingJob && browse.source == second && browse.document == nil)
        gated.released = 2
        try await waitFor { browse.batchSummary != nil }
        assert(browse.document?.title == "b.mov" && browse.document?.settled == false)
        assert(browseRepository.records.filter { !$0.isSettled }.count == 2)
        browse.setSettled([browse.document!.id], true)
        assert(browse.document?.isSettled == true && browseRepository.records.filter { !$0.isSettled }.count == 1)
        browse.settleAll()
        assert(browseRepository.records.allSatisfy(\.isSettled))
        browse.setSettled([old.id], false)
        assert(browse.history.first { $0.id == old.id }?.settled == false && browseRepository.records.filter { !$0.isSettled }.count == 1)
        print("PASS: browsing during a batch, Done and Settled")
    }
}
