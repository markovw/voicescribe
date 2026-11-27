import SwiftUI
import AppKit

struct Choice<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var detail: String? = nil
    var badge: String? = nil
    var id: String { title }
}

/// Rounded pill that opens a popover list. Native menus render square rows,
/// so choices are drawn here to keep one shape language.
struct ChoicePill<Value: Hashable>: View {
    let symbol: String
    let title: String
    let heading: String?
    let choices: [Choice<Value>]
    @Binding var selection: Value
    var footer: String? = nil
    var width: CGFloat = 300
    var fill = false
    @StateObject private var ui = ViewState()

    var body: some View {
        Button { ui.open.toggle() } label: { PillLabel(symbol: symbol, title: title, fill: fill) }
            .buttonStyle(.plain)
            .popover(isPresented: $ui.open, arrowEdge: .bottom) {
                ChoiceList(heading: heading, choices: choices, selection: $selection, footer: footer) { ui.open = false }
                    .frame(width: width)
            }
    }
}

struct ChoiceList<Value: Hashable>: View {
    let heading: String?
    let choices: [Choice<Value>]
    @Binding var selection: Value
    var footer: String? = nil
    var done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let heading {
                Text(heading).font(uiFont(11, weight: .semibold)).foregroundStyle(muted)
                    .padding(.horizontal, 10).padding(.bottom, 4)
            }
            ForEach(choices) { choice in
                ChoiceRow(choice: choice, selected: choice.value == selection) {
                    selection = choice.value; done()
                }
            }
            if let footer {
                Text(footer).font(uiFont(10)).foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.top, 6)
            }
        }.padding(8).foregroundStyle(textColor)
    }
}

private struct ChoiceRow<Value: Hashable>: View {
    let choice: Choice<Value>
    let selected: Bool
    let action: () -> Void
    @StateObject private var ui = ViewState()

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(choice.title).font(uiFont(13, weight: .medium))
                        if let badge = choice.badge {
                            Text(badge).font(uiFont(9, weight: .semibold)).foregroundStyle(accent)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(accent.opacity(0.14), in: Capsule())
                        }
                    }
                    if let detail = choice.detail {
                        Text(detail).font(uiFont(11)).foregroundStyle(muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent).opacity(selected ? 1 : 0)
            }.padding(.horizontal, 10).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selected || ui.hovered ? soft : .clear, in: rounded(10))
                .contentShape(rounded(10))
        }.buttonStyle(.plain).onHover { ui.hovered = $0 }
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The basic controls: engine, language and the transcribe action.
/// Everything else lives in Advanced settings.
struct TranscribeControls: View {
    @EnvironmentObject var s: Studio
    @Binding var showAdvanced: Bool
    var compact = false
    @StateObject private var ui = ViewState()

    static let engines: [Choice<TranscriptionMode>] = [
        .init(value: .accurate, title: "Accurate", detail: "Best quality on this Mac. Any language, works offline.", badge: "Recommended"),
        .init(value: .fast, title: "Fast", detail: "Quicker local pass for clear speech."),
        .init(value: .cloud, title: "Deepgram", detail: "Nova-3 in the cloud with your API key. Fastest on long files.")
    ]
    static let languages: [Choice<CloudLanguage>] = CloudLanguage.allCases.map { .init(value: $0, title: $0.title) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if s.busy { progress } else {
                pills
                if s.mode == .cloud && !s.hasCloudKey { keyField }
            }
        }
    }

    /// Wide panels keep one row; the narrow sidebar panel stacks a settings row
    /// above a full-width action so every control lines up on the same edges.
    @ViewBuilder var pills: some View {
        if compact {
            VStack(spacing: 10) {
                HStack(spacing: 6) { choosers }
                transcribeButton
            }
        } else {
            HStack(spacing: 8) { choosers; Spacer(minLength: 8); transcribeButton }
        }
    }

    @ViewBuilder var choosers: some View {
        ChoicePill(symbol: s.mode == .cloud ? "cloud" : "cpu", title: s.mode.title, heading: "Model",
                   choices: Self.engines, selection: $s.mode, width: 320, fill: compact)
            .help("Speech recognition model")
        if s.mode == .cloud {
            ChoicePill(symbol: "globe", title: s.cloudLanguage.title, heading: "Language",
                       choices: Self.languages, selection: $s.cloudLanguage, width: 220, fill: compact)
                .help("Spoken language")
        } else if !compact {
            PillLabel(symbol: "globe", title: "Auto-detect", tint: muted).opacity(0.85)
                .help("Local models detect the spoken language automatically, including mixed languages.")
        }
        Button { showAdvanced = true } label: { Image(systemName: "slider.horizontal.3") }
            .buttonStyle(IconButtonStyle(size: 32, filled: true)).help("Advanced settings")
            .accessibilityLabel("Advanced settings")
    }

    var transcribeButton: some View {
        Button { s.transcribe(quickExport: s.quickExport) } label: {
            Label(s.quickExport ? "Transcribe & save" : (s.document == nil ? "Transcribe" : "Transcribe again"),
                  systemImage: "waveform")
                .frame(maxWidth: compact ? .infinity : nil)
        }.buttonStyle(QuietButtonStyle(primary: s.document == nil))
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(s.source == nil || (s.mode == .cloud && !s.hasCloudKey))
            .help(s.document == nil ? "Transcribe and identify speakers (⌘↩)" : "Create a new version with the current settings (⌘↩)")
    }

    var keyField: some View {
        HStack(spacing: 8) {
            Image(systemName: "key").font(.system(size: 11)).foregroundStyle(accent)
            SecureField("Paste your Deepgram API key", text: $ui.keyDraft)
                .textFieldStyle(.plain).font(uiFont(12))
                .onSubmit { if s.saveCloudKey(ui.keyDraft) { ui.keyDraft = "" } }
            Button("Save") { if s.saveCloudKey(ui.keyDraft) { ui.keyDraft = "" } }
                .buttonStyle(QuietButtonStyle(compact: true))
                .disabled(ui.keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }.padding(.leading, 14).padding(.trailing, 5).padding(.vertical, 5)
            .background(ink, in: Capsule())
    }

    var progress: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(s.stage).font(uiFont(13, weight: .medium)).lineLimit(2)
                Spacer(minLength: 8)
                Button("Stop") { s.cancel() }.buttonStyle(QuietButtonStyle(compact: true))
            }
            ProgressView(value: s.processingFraction).progressViewStyle(.linear).tint(accent)
                .accessibilityLabel(s.stage)
            let detail = s.processingDetail.isEmpty ? s.sourceProgress : s.processingDetail
            if !detail.isEmpty {
                Text(detail).font(uiFont(11)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Export writes Markdown by default; the side chevron picks another format.
struct ExportButton: View {
    @EnvironmentObject var s: Studio
    @StateObject private var ui = ViewState()
    static let formats: [(String, String)] = [("md", "Markdown"), ("txt", "Plain text"), ("srt", "Subtitles · SRT"),
                                              ("vtt", "Subtitles · WebVTT"), ("json", "Project · JSON")]

    var body: some View {
        HStack(spacing: 0) {
            Button { s.export("md") } label: {
                Label("Export", systemImage: "square.and.arrow.up").font(uiFont(13, weight: .medium))
                    .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 9).contentShape(Rectangle())
            }.buttonStyle(.plain).keyboardShortcut("e").help("Save as Markdown (⌘E)")
            Rectangle().fill(ink.opacity(0.25)).frame(width: 1, height: 18)
            Button { ui.open.toggle() } label: {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    .padding(.leading, 9).padding(.trailing, 13).padding(.vertical, 12).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Other formats").accessibilityLabel("Export format")
                .popover(isPresented: $ui.open, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Export as").font(uiFont(11, weight: .semibold)).foregroundStyle(muted)
                            .padding(.horizontal, 10).padding(.bottom, 4)
                        ForEach(Self.formats, id: \.0) { format, title in
                            FormatRow(title: title, ext: format) { ui.open = false; s.export(format) }
                        }
                    }.padding(8).frame(width: 230).foregroundStyle(textColor)
                }
        }.foregroundStyle(ink).background(textColor, in: Capsule())
    }
}

private struct FormatRow: View {
    let title: String
    let ext: String
    let action: () -> Void
    @StateObject private var ui = ViewState()
    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(uiFont(13))
                Spacer()
                Text(".\(ext)").font(uiFont(11)).foregroundStyle(muted)
            }.padding(.horizontal, 10).padding(.vertical, 7)
                .background(ui.hovered ? soft : .clear, in: rounded(10)).contentShape(rounded(10))
        }.buttonStyle(.plain).onHover { ui.hovered = $0 }
    }
}

struct AdvancedSettings: View {
    @EnvironmentObject var s: Studio
    @Environment(\.dismiss) private var dismiss
    @StateObject private var ui = ViewState()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Advanced settings").font(uiFont(16, weight: .semibold))
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(QuietButtonStyle(primary: true, compact: true))
                    .keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 6)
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
                    if s.quickExport {
                        Picker("Format", selection: $s.quickFormat) {
                            ForEach(ExportButton.formats, id: \.0) { format, title in Text("\(title) (.\(format))").tag(format) }
                        }
                    }
                } header: { Text("Quick export") } footer: {
                    Text("New files are transcribed right away and saved next to the source.")
                }
            }.formStyle(.grouped).scrollContentBackground(.hidden).disabled(s.busy)
        }.frame(width: 520, height: 620).background(panel).font(uiFont(13))
    }
}
