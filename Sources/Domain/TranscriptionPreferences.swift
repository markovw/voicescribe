import Foundation

struct TranscriptionPreferences {
    var speakerCount = 0
    var mode: TranscriptionMode = .accurate
    var fastModel: RecognitionModel = .automatic
    var accurateModel: RecognitionModel = .qwen
    var voiceModel: VoiceModel = .automatic
    /// Applies only to files with several audio tracks.
    var oneSpeakerPerSource = true
    var vocabulary = ""
    var cloudLanguage = CloudLanguage.automatic
    /// Transcribe new files right away and save the result next to the source.
    var quickExport = false
    var quickFormat = "md"
    /// Folder for automatically saved transcripts; nil saves next to the source file.
    var saveFolder: String?
    static let exportFormats: Set<String> = ["md", "txt", "srt", "vtt", "json"]
}

