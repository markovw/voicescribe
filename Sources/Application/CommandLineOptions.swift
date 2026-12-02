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
    static let usage = """
    Usage: voicescribe transcribe <file> [options]

    Transcribes an audio or video file locally and prints the saved transcript path.
    Progress goes to stderr. Unset options use the app's saved settings.

    Options:
      -o, --output <path>     Output file, or folder when it exists or ends with "/".
                              Default: the app's save folder, or beside the source.
      -f, --format <format>   md, txt, srt, vtt or json. Default: md, or the output file's extension.
          --mode <mode>       fast, accurate or cloud.
          --model <model>     automatic, parakeet, qwenSmall, qwen or moss.
          --speakers <n>      Known speaker count, 0 for automatic.
          --language <code>   Cloud only: auto, en, ru or multi.
          --vocabulary <text> Names and terms to prefer.
      -q, --quiet             No progress output.
      -h, --help              Show this help.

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
        while let argument = rest.popFirst() {
            func value() throws -> String {
                guard let next = rest.popFirst() else { throw CommandLineError("\(argument) needs a value.") }
                return next
            }
            func choice<T: RawRepresentable>(_ type: T.Type) throws -> T where T.RawValue == String {
                let raw = try value()
                guard let parsed = T(rawValue: raw) else { throw CommandLineError("Unknown \(argument) value \"\(raw)\".") }
                return parsed
            }
            switch argument {
            case "-h", "--help": return .help
            case "-o", "--output": output = try value()
            case "-f", "--format": format = try value()
            case "--mode": mode = try choice(TranscriptionMode.self)
            case "--model": model = try choice(RecognitionModel.self)
            case "--language": language = try choice(CloudLanguage.self)
            case "--vocabulary": vocabulary = try value()
            case "-q", "--quiet": quiet = true
            case "--speakers":
                let raw = try value()
                guard let count = Int(raw), (0...10).contains(count) else { throw CommandLineError("--speakers must be 0 to 10.") }
                speakers = count
            default:
                guard !argument.hasPrefix("-") || argument == "-" else { throw CommandLineError("Unknown option \(argument).") }
                guard source == nil else { throw CommandLineError("Give one input file.") }
                source = url(argument)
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
