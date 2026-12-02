import Foundation

private let cwd = URL(fileURLWithPath: "/work", isDirectory: true)
private let existingFolders: Set<String> = ["/work/inbox", "/library/notes"]

private func job(_ arguments: [String], _ preferences: TranscriptionPreferences = .init()) -> CommandLineJob {
    guard case .transcribe(let job) = try! CommandLineOptions.parse(["transcribe"] + arguments, preferences: preferences,
        directory: cwd, isDirectory: { existingFolders.contains($0.path) }) else { fatalError("expected a job") }
    return job
}

private func rejects(_ arguments: [String]) -> Bool {
    (try? CommandLineOptions.parse(arguments, preferences: .init(), directory: cwd, isDirectory: { _ in false })) == nil
}

@main struct CommandLineTests {
    static func main() throws {
        // Defaults: Markdown beside the source, with the app's saved recognition settings.
        var saved = TranscriptionPreferences()
        saved.mode = .fast; saved.fastModel = .parakeet; saved.speakerCount = 2; saved.vocabulary = "VoiceScribe"
        let plain = job(["clip.mov"], saved)
        assert(plain.request.source.path == "/work/clip.mov")
        assert(plain.format == "md" && plain.destination == .folder(nil) && !plain.quiet)
        assert(plain.request.mode == .fast && plain.request.model == .parakeet)
        assert(plain.request.speakerCount == 2 && plain.request.vocabulary == "VoiceScribe")
        saved.saveFolder = "/library/notes"
        assert(job(["clip.mov"], saved).destination == .folder(URL(fileURLWithPath: "/library/notes", isDirectory: true)))

        // Output: an existing folder or a trailing slash is a folder; anything else is the exact file.
        assert(job(["clip.mov", "-o", "inbox"]).destination == .folder(URL(fileURLWithPath: "/work/inbox", isDirectory: true)))
        assert(job(["clip.mov", "-o", "new/"]).destination == .folder(URL(fileURLWithPath: "/work/new", isDirectory: true)))
        let file = job(["clip.mov", "-o", "../notes/talk.srt"])
        assert(file.destination == .file(URL(fileURLWithPath: "/notes/talk.srt")) && file.format == "srt")
        assert(job(["clip.mov", "-o", "talk.srt", "-f", "md"]).format == "md")
        assert(job(["clip.mov", "-o", "talk.notes"]).format == "md")

        // Overrides map to the request; the mode picks its own saved model unless one is given.
        let tuned = job(["--mode", "accurate", "clip.mov", "--speakers", "3", "--language", "en", "-q"], saved)
        assert(tuned.request.mode == .accurate && tuned.request.model == saved.accurateModel)
        assert(tuned.request.speakerCount == 3 && tuned.request.cloudLanguage == .english && tuned.quiet)
        assert(job(["clip.mov", "--model", "qwen-small"]).request.model == .qwenSmall)
        assert(job(["clip.mov", "--model", "auto"]).request.model == .automatic)
        assert(job(["clip.mov", "--mode", "deepgram", "--language", "multi"]).request.mode == .cloud)

        // "--" ends the options, so a file may start with "-".
        let dashed = job(["-q", "--", "-take.mov"])
        assert(dashed.request.source.path == "/work/-take.mov" && dashed.quiet)

        // Help and mistakes.
        for help in [[], ["help"], ["--help"], ["transcribe", "-h"]] {
            guard case .help = try CommandLineOptions.parse(help, preferences: .init()) else { fatalError("expected help") }
        }
        for bad in [["transcribe"], ["convert", "a.mov"], ["transcribe", "a.mov", "b.mov"], ["transcribe", "a.mov", "--mode", "slow"],
                    ["transcribe", "a.mov", "--speakers", "11"], ["transcribe", "a.mov", "-f", "pdf"], ["transcribe", "a.mov", "-o"],
                    ["transcribe", "a.mov", "--verbose"],
                    ["transcribe", "a.mov", "--mode", "cloud"], ["transcribe", "a.mov", "--model", "qwenSmall"],
                    ["transcribe", "a.mov", "-o", ""], ["transcribe", "a.mov", "-o", "--quiet"], ["transcribe", "a.mov", "-f", "-q"],
                    ["transcribe", "-"], ["transcribe", "--", "a.mov", "b.mov"]] {
            assert(rejects(bad), "accepted \(bad)")
        }

        // Writing: an exact file is replaced; a folder never overwrites.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("VoiceScribeCLITests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let transcript = Transcript(title: "talk-transcribed", sourcePath: "/media/talk.mov", duration: 3,
            segments: [Utterance(start: 0, end: 3, text: "Hello there", speaker: "Speaker 1", needsReview: false)])
        let exact = folder.appendingPathComponent("deep/out.md")
        try FileManager.default.createDirectory(at: exact.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "old".write(to: exact, atomically: false, encoding: .utf8)
        let replaced = try TranscriptDestination.file(exact).write(transcript, format: "md")
        let written = try String(contentsOf: exact, encoding: .utf8)
        assert(replaced == exact && written.contains("> Hello there") && !written.contains("old"))
        let first = try TranscriptDestination.folder(folder).write(transcript, format: "md")
        let second = try TranscriptDestination.folder(folder).write(transcript, format: "md")
        assert(first.lastPathComponent == "talk-transcribed.md" && second.lastPathComponent == "talk-transcribed-2.md")
        print("PASS: command-line options and transcript destinations")
    }
}
