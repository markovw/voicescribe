import SwiftUI
import AppKit
import CoreText

@main @MainActor struct VoiceScribeApp: App {
    init() {
        if let url = Bundle.main.url(forResource: "GeistMono", withExtension: "ttf", subdirectory: "Assets/Fonts") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
    @StateObject private var studio = AppDependencies.makeStudio()
    var body: some Scene {
        WindowGroup {
            ContentView().environmentObject(studio)
                .frame(minWidth: 1000, minHeight: 640)
                .onAppear {
                    NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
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
