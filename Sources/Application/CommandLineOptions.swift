import Foundation

/// Where the CLI writes the finished transcript.
enum TranscriptDestination: Equatable {
    /// An exact file, replaced if it exists.
    case file(URL)
    /// A folder (nil: beside the source), with a "-2" style suffix instead of overwriting.
    case folder(URL?)

    func write(_ transcript: Transcript, format: String) throws -> URL {
        switch self {
        case .file(let url):
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(transcript.exported(format).utf8).write(to: url, options: .atomic)
            return url
        case .folder(let folder):
            if let folder { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
            return try transcript.writeTranscript(format: format, to: folder)
        }
    }
}

struct CommandLineJob {
    var request: TranscriptionRequest
    var format: String
    var destination: TranscriptDestination
    var quiet: Bool
}

enum CommandLineCommand {
    case help
    case transcribe(CommandLineJob)
}

struct CommandLineError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum CommandLineOptions {
    /// Command-line names, matching the app's labels: Fast, Accurate, Deepgram, Auto.
    static let modes: KeyValuePairs<String, TranscriptionMode> = ["fast": .fast, "accurate": .accurate, "deepgram": .cloud]
    static let models: KeyValuePairs<String, RecognitionModel> = ["auto": .automatic, "parakeet": .parakeet,
        "qwen-small": .qwenSmall, "qwen": .qwen, "moss": .moss]
    static let languages: KeyValuePairs<String, CloudLanguage> = ["auto": .automatic, "en": .english,
        "ru": .russian, "multi": .multilingual]

    static let usage = """
    Usage: voicescribe transcribe <file> [options]

    Transcribes one audio or video file and prints the path of the saved transcript.
    Progress and errors go to stderr. Options you leave out take the app's saved settings.

    Options:
      -o, --output <path>     Output file. A folder if it exists or ends with "/".
                              Without it, the app's save folder or the source's folder.
      -f, --format <format>   md, txt, srt, vtt or json. Default md, or the output file's extension.
          --mode <mode>       fast, accurate or deepgram. Fast and accurate run on this Mac.
          --model <model>     auto, parakeet, qwen-small, qwen or moss. Fast and accurate only.
          --speakers <n>      Number of speakers, 0 to 10. 0 detects them.
          --language <code>   auto, en, ru or multi. Deepgram only.
          --vocabulary <text> Names and terms the model should prefer.
      -q, --quiet             No progress output.
      -h, --help              Show this help.
      --                      Ends the options. Put it last, before a file that starts with "-".

    Exit status: 0 saved, 1 failed, 2 invalid arguments, 130 stopped.
    """

    /// Parses `arguments` (without the executable). Relative paths resolve against `directory`.
    static func parse(_ arguments: [String], preferences: TranscriptionPreferences,
                      directory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true),
                      isDirectory: (URL) -> Bool = { var dir: ObjCBool = false; return FileManager.default.fileExists(atPath: $0.path, isDirectory: &dir) && dir.boolValue }
    ) throws -> CommandLineCommand {
        var rest = arguments[...]
        guard let command = rest.popFirst(), command != "help", command != "-h", command != "--help" else { return .help }
        guard command == "transcribe" else { throw CommandLineError("Unknown command \"\(command)\".") }
        func url(_ path: String) -> URL {
            URL(fileURLWithPath: (path as NSString).expandingTildeInPath, relativeTo: directory).standardizedFileURL
        }
        var source: URL?
        var output: String?
        var format: String?
        var mode = preferences.mode
        var model: RecognitionModel?
        var speakers = preferences.speakerCount
        var language = preferences.cloudLanguage
        var vocabulary = preferences.vocabulary
        var quiet = false
        var optionsEnded = false
        while let argument = rest.popFirst() {
            /// A missing value, or another option in its place (`-o -q`), is a mistake, not a file name.
            func value() throws -> String {
                guard let next = rest.popFirst(), !next.isEmpty, !(next.hasPrefix("-") && next.count > 1) else {
                    throw CommandLineError("\(argument) needs a value.")
                }
                return next
            }
            func choice<T>(_ names: KeyValuePairs<String, T>) throws -> T {
                let raw = try value()
                guard let parsed = names.first(where: { $0.key == raw })?.value else {
                    throw CommandLineError("Unknown \(argument) value \"\(raw)\". Use \(names.dropLast().map(\.key).joined(separator: ", ")) or \(names.last!.key).")
                }
                return parsed
            }
            if optionsEnded || !argument.hasPrefix("-") {
                guard source == nil else { throw CommandLineError("Give one input file.") }
                source = url(argument)
                continue
            }
            switch argument {
            case "--": optionsEnded = true
            case "-": throw CommandLineError("Reading from stdin is not supported. Give a file path.")
            case "-h", "--help": return .help
            case "-o", "--output": output = try value()
            case "-f", "--format": format = try value()
            case "--mode": mode = try choice(modes)
            case "--model": model = try choice(models)
            case "--language": language = try choice(languages)
            case "--vocabulary": vocabulary = try value()
            case "-q", "--quiet": quiet = true
            case "--speakers":
                let raw = try value()
                guard let count = Int(raw), (0...10).contains(count) else { throw CommandLineError("--speakers must be 0 to 10.") }
                speakers = count
            default: throw CommandLineError("Unknown option \(argument).")
            }
        }
        guard let source else { throw CommandLineError("Missing input file.") }
        var destination = TranscriptDestination.folder(preferences.saveFolder.map { URL(fileURLWithPath: $0, isDirectory: true) })
        if let output {
            let target = url(output)
            if output.hasSuffix("/") || isDirectory(target) {
                destination = .folder(URL(fileURLWithPath: target.path, isDirectory: true))
            } else {
                destination = .file(target)
                let ext = target.pathExtension.lowercased()
                if format == nil, TranscriptionPreferences.exportFormats.contains(ext) { format = ext }
            }
        }
        let resolvedFormat = (format ?? "md").lowercased()
        guard TranscriptionPreferences.exportFormats.contains(resolvedFormat) else {
            throw CommandLineError("Unknown format \"\(resolvedFormat)\". Use md, txt, srt, vtt or json.")
        }
        let request = TranscriptionRequest(source: source, speakerCount: speakers, mode: mode,
            model: model ?? (mode == .fast ? preferences.fastModel : preferences.accurateModel),
            voiceModel: preferences.voiceModel, vocabulary: vocabulary, audioLayout: "automatic",
            oneSpeakerPerSource: preferences.oneSpeakerPerSource, cloudLanguage: language)
        return .transcribe(CommandLineJob(request: request, format: resolvedFormat, destination: destination, quiet: quiet))
    }
}
