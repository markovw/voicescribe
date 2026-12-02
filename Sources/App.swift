import SwiftUI
import AppKit
import CoreText

/// Asks before quitting while a transcription is running, since the run cannot resume.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var studio: Studio?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let studio, studio.busy else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Transcription in progress"
        alert.informativeText = "Quitting stops the transcription. Nothing will be saved."
        alert.addButton(withTitle: "Keep Transcribing")
        alert.addButton(withTitle: "Quit")
        alert.buttons[1].hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        studio.cancel()
        return .terminateNow
    }
}

/// One binary: `transcribe` and `help` run headless, anything else opens the window.
@main @MainActor enum Launcher {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if CommandLineTool.handles(arguments) { CommandLineTool.run(arguments) }
        VoiceScribeApp.main()
    }
}

@MainActor struct VoiceScribeApp: App {
@NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    init() {
        if let url = Bundle.main.url(forResource: "GeistMono", withExtension: "ttf", subdirectory: "Assets/Fonts") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
    @StateObject private var studio = AppDependencies.makeStudio()
    var body: some Scene {
        WindowGroup {
            ContentView().environmentObject(studio).environmentObject(studio.clock)
                .frame(minWidth: 1000, minHeight: 640)
                .onAppear {
                    // Snapshot runs stay in the background: no Dock icon, no focus change.
                    if UISnapshotState.isActive { NSApp.setActivationPolicy(.accessory) }
                    else { NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true) }
                    appDelegate.studio = studio
UISnapshotState.apply(to: studio)
                }
        }.defaultSize(width: 1320, height: 850)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Transcription") { studio.newDocument() }.keyboardShortcut("n").disabled(studio.busy)
                Button("Open File…") { studio.choose() }.keyboardShortcut("o").disabled(studio.busy)
            }
            CommandGroup(replacing: .importExport) {
                Button("Export as Markdown…") { studio.export("md") }.keyboardShortcut("e").disabled(studio.document == nil)
            }
        }
    }
}
