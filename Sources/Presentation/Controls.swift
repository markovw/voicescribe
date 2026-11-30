import SwiftUI
import AppKit

/// The basic controls: engine, language and the transcribe action.
/// Everything else lives in Advanced settings.
struct TranscribeControls: View {
    @EnvironmentObject var s: Studio
    @Binding var showAdvanced: Bool
    var compact = false
    @StateObject private var ui = ViewState()

    static let engineHelp: [TranscriptionMode: String] = [
        .accurate: "Best quality on this Mac. Any language, works offline.",
        .fast: "Quicker local pass for clear speech.",
        .cloud: "Nova-3 in the cloud with your API key. Fastest on long files."
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if s.isViewingJob { progress } else {
                if let summary = s.batchSummary { batchNote(summary) }
                if let failure = s.transcriptionFailure { failureNote(failure) }
                pills
                if s.mode == .cloud && !s.hasCloudKey { keyField }
            }
        }
    }

    /// Wide panels keep one row; the narrow media column stacks the pickers
    /// above a full-width action.
    @ViewBuilder var pills: some View {
        if compact {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) { choosers }
                transcribeButton.frame(maxWidth: .infinity)
            }
        } else {
            // Falls back to the stacked layout when one row would not fit.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { choosers; Spacer(minLength: 8); transcribeButton.fixedSize() }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) { choosers; Spacer(minLength: 0) }
                    transcribeButton.frame(maxWidth: .infinity)
                }
            }
        }
    }

    @ViewBuilder var choosers: some View {
        Picker("Model", selection: $s.mode) {
            ForEach(TranscriptionMode.allCases) { Text($0.title).tag($0) }
        }.labelsHidden().pickerStyle(.menu).fixedSize()
            .help(Self.engineHelp[s.mode] ?? "Speech recognition model")
        if s.mode == .cloud {
            Picker("Language", selection: $s.cloudLanguage) {
                ForEach(CloudLanguage.allCases) { Text($0.title).tag($0) }
            }.labelsHidden().pickerStyle(.menu).fixedSize().help("Spoken language")
        } else if !compact {
            Label("Auto-detect language", systemImage: "globe").lineLimit(1).fixedSize().font(uiFont(12)).foregroundStyle(muted)
                .help("Local models detect the spoken language automatically, including mixed languages.")
        }
        if compact { Spacer(minLength: 0) }
        Button { showAdvanced = true } label: { Image(systemName: "slider.horizontal.3") }
            .buttonStyle(.borderless).help("Advanced settings")
            .accessibilityLabel("Advanced settings")
    }

    var transcribeButton: some View {
        Button { s.transcribe(quickExport: s.quickExport) } label: {
            Label(s.quickExport ? "Transcribe & Save" : (s.document == nil ? "Transcribe" : "Transcribe Again"),
                  systemImage: "waveform")
                .frame(maxWidth: compact ? .infinity : nil)
        }.pushButton(primary: s.document == nil, size: .large)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(s.busy || s.source == nil || (s.mode == .cloud && !s.hasCloudKey))
            .help(s.document == nil ? "Transcribe and identify speakers (⌘↩)" : "Create a new version with the current settings (⌘↩)")
    }

    var keyField: some View {
        HStack(spacing: 8) {
            SecureField("Deepgram API key", text: $ui.keyDraft, prompt: Text("Paste your Deepgram API key"))
                .textFieldStyle(.roundedBorder)
                .onSubmit { if s.saveCloudKey(ui.keyDraft) { ui.keyDraft = "" } }
            Button("Save") { if s.saveCloudKey(ui.keyDraft) { ui.keyDraft = "" } }
                .pushButton()
                .disabled(ui.keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    func failureNote(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(warning)
            Text(text).font(uiFont(12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button { s.transcriptionFailure = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless).help("Dismiss message").accessibilityLabel("Dismiss message")
        }.padding(.horizontal, 10).padding(.vertical, 8)
            .card(warning.opacity(0.12), radius: Radius.row)
    }

    func batchNote(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checklist").foregroundStyle(accent)
            Text(text).font(uiFont(12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let folder = s.saveFolder {
                Button("Show Folder") { NSWorkspace.shared.open(folder) }.pushButton(size: .small)
            }
            Button { s.batchSummary = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless).help("Dismiss message").accessibilityLabel("Dismiss message")
        }.padding(.horizontal, 10).padding(.vertical, 8)
            .card(accent.opacity(0.10), radius: Radius.row)
    }

    var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !s.batchItems.isEmpty { BatchQueue(items: s.batchItems) }
            HStack(spacing: 10) {
                Text(s.stage).font(uiFont(13, weight: .medium)).lineLimit(2)
                Spacer(minLength: 8)
                Button("Stop") { s.cancel() }.pushButton(size: .small)
            }
            ProgressView(value: s.processingFraction).progressViewStyle(.linear)
                .accessibilityLabel(s.stage)
            let detail = s.processingDetail.isEmpty ? s.sourceProgress : s.processingDetail
            if !detail.isEmpty {
                Text(detail).font(uiFont(11)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Compact queue: overall count and bar, then one quiet row per file with the
/// current one highlighted. Long batches scroll and keep the current file in view.
struct BatchQueue: View {
    let items: [BatchItem]

    var body: some View {
        let finished = items.filter { $0.state == .saved || $0.state == .failed }.count
        let current = items.firstIndex { $0.state == .running }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Queue").font(uiFont(11, weight: .semibold)).foregroundStyle(muted)
                Spacer()
                Text("\((current ?? finished) + (current == nil ? 0 : 1)) of \(items.count)")
                    .font(uiFont(11).monospacedDigit()).foregroundStyle(muted)
            }
            ProgressView(value: Double(finished), total: Double(max(1, items.count)))
                .progressViewStyle(.linear).controlSize(.mini).tint(muted)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(items) { item in row(item).id(item.id) }
                    }
                }.frame(maxHeight: min(CGFloat(items.count) * 19, 114))
                    .onAppear { scroll(proxy, current) }
                    .onChange(of: current) { _, index in scroll(proxy, index) }
            }
        }.padding(.bottom, 4)
    }

    private func scroll(_ proxy: ScrollViewProxy, _ index: Int?) {
        guard let index else { return }
        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(items[index].id, anchor: .center) }
    }

    private func row(_ item: BatchItem) -> some View {
        HStack(spacing: 6) {
            Group {
                switch item.state {
                case .waiting: Image(systemName: "circle").foregroundStyle(muted.opacity(0.6))
                case .running: Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(accent)
                case .saved: Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(nsColor: .systemGreen))
                case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(warning)
                }
            }.font(.system(size: 10)).frame(width: 12)
            Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                .font(uiFont(11, weight: item.state == .running ? .semibold : .regular))
                .foregroundStyle(item.state == .running ? Color.primary : muted)
        }.frame(height: 16)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(item.url.lastPathComponent), \(String(describing: item.state))")
    }
}

/// Export writes Markdown by default; the menu arrow picks another format.
struct ExportButton: View {
    @EnvironmentObject var s: Studio
    static let formats: [(String, String)] = [("md", "Markdown"), ("txt", "Plain text"), ("srt", "Subtitles · SRT"),
                                              ("vtt", "Subtitles · WebVTT"), ("json", "Project · JSON")]

    var body: some View {
        Menu {
            ForEach(Self.formats, id: \.0) { format, title in
                Button("\(title) (.\(format))") { s.export(format) }
            }
        } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        } primaryAction: { s.export("md") }
            .help("Save as Markdown (⌘E). Use the arrow for other formats.")
    }
}

struct AdvancedSettings: View {
    @EnvironmentObject var s: Studio
    @Environment(\.dismiss) private var dismiss
    @StateObject private var ui = ViewState()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Advanced Settings").font(.headline)
                Spacer()
                Button("Done") { dismiss() }.pushButton(primary: true)
                    .keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 4)
            Form {
                Section {
                    Picker("Engine", selection: $s.mode) {
                        ForEach(TranscriptionMode.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented)
                    if s.mode.isLocal {
                        Picker("Speech model", selection: $s.recognitionModel) {
                            ForEach(RecognitionModel.allCases) { model in
                                Text(model == .automatic ? (s.mode == .fast ? "Auto · analyze audio" : "Auto · Qwen3 1.7B") : model.shortTitle).tag(model)
                            }
                        }
                        Text(s.recognitionModel.menuSummary).font(uiFont(11)).foregroundStyle(muted)
                    } else {
                        Picker("Language", selection: $s.cloudLanguage) {
                            ForEach(CloudLanguage.allCases) { Text($0.title).tag($0) }
                        }
                        LabeledContent("API key") {
                            if s.hasCloudKey {
                                HStack(spacing: 12) {
                                    Label("Saved in Keychain", systemImage: "checkmark.seal.fill")
                                        .foregroundStyle(muted).lineLimit(1).fixedSize()
                                    Button("Remove", role: .destructive) { s.removeCloudKey() }.fixedSize()
                                }
                            } else {
                                HStack {
                                    SecureField("", text: $ui.keyDraft, prompt: Text("Paste key")).frame(width: 180)
                                    Button("Save") { if s.saveCloudKey(ui.keyDraft) { ui.keyDraft = "" } }
                                        .disabled(ui.keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                }
                            }
                        }
                    }
                } header: { Text("Recognition") } footer: {
                    Text(s.mode.isLocal ? "Runs on this Mac. First use downloads model weights."
                                        : "Only extracted audio is uploaded. Usage is billed to your Deepgram account.")
                }
                Section {
                    Toggle("One speaker per audio track", isOn: $s.oneSpeakerPerSource)
                    if s.mode.isLocal {
                        Picker("Voice detection", selection: $s.voiceModel) {
                            ForEach(VoiceModel.allCases) { Text($0.title).tag($0) }
                        }
                        Picker("Number of speakers", selection: $s.count) {
                            Text("Auto").tag(0)
                            ForEach(1...10, id: \.self) { Text("\($0)").tag($0) }
                        }
                    }
                    Picker("Audio layout", selection: $s.audioLayout) {
                        Text("Auto").tag("automatic")
                        Text("Mixed audio").tag("mixed")
                        Text("Separate tracks").tag("separate")
                    }
                } header: { Text("Speakers") } footer: {
                    Text("One speaker per track fits recordings where every person has their own track. Files with one track still detect voices.")
                }
                Section {
                    TextField("Vocabulary", text: $s.vocabulary, prompt: Text("Names or terms, comma-separated"))
                        .labelsHidden().multilineTextAlignment(.leading)
                } header: { Text("Vocabulary") } footer: {
                    Text(s.mode.isLocal ? "Hints for Qwen and MOSS. Parakeet ignores them." : "Sent to Deepgram as keyterms at extra cost.")
                }
                Section {
                    Toggle("Transcribe and save on drop", isOn: $s.quickExport)
                    Picker("Format", selection: $s.quickFormat) {
                        ForEach(ExportButton.formats, id: \.0) { format, title in Text("\(title) (.\(format))").tag(format) }
                    }
                    LabeledContent("Save to") {
                        HStack(spacing: 8) {
                            Text(s.saveFolder?.lastPathComponent ?? "Next to the source file")
                                .lineLimit(1).truncationMode(.middle).help(s.saveFolder?.path ?? "")
                            Button("Choose…") { s.chooseSaveFolder() }
                            if s.saveFolder != nil {
                                Button("Reset") { s.saveFolder = nil }.help("Save next to the source file")
                            }
                        }
                    }
                } header: { Text("Automatic saving") } footer: {
                    Text("Used when a single file is transcribed on drop and for every file in a batch. Several files or a folder are always saved automatically; files that already have a transcript there are skipped. The folder stays until you change it.")
                }
            }.formStyle(.grouped).disabled(s.busy)
        }.frame(width: 520, height: 620)
    }
}
