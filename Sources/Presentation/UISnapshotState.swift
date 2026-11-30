import AppKit

/// Puts the window into a fixed state for UI snapshots (`scripts/snapshot-ui.sh`).
/// Only active with an isolated validation library, so it never touches user data.
@MainActor enum UISnapshotState {
    static var isActive: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["VOICESCRIBE_LIBRARY_DIR"]?.isEmpty == false && env["VOICESCRIBE_UI_STATE"] != nil
    }

    static func apply(to s: Studio) {
        let env = ProcessInfo.processInfo.environment
        guard isActive, let state = env["VOICESCRIBE_UI_STATE"] else { return }
        let width = env["VOICESCRIBE_UI_WIDTH"].flatMap(Double.init) ?? 1320
        let height = Double(env["VOICESCRIBE_UI_HEIGHT"] ?? "") ?? 760
        // Off every screen, so capturing never covers the user's work.
        func park() {
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.height > 300 }) else { return }
            let right = NSScreen.screens.map(\.frame.maxX).max() ?? 0
            window.setFrame(CGRect(x: right + 400, y: 0, width: width, height: height), display: true)
        }
        park()
        // The window is attached after the first appearance; repeat on the next turn.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { park() }
        switch state {
        case "setup":
            if let source = env["VOICESCRIBE_UI_SOURCE"] { s.load(URL(fileURLWithPath: source)) }
        case "document", "saved":
            guard let doc = s.history.first else { return }
            s.open(doc)
            if state == "saved" {
                s.savedExportURL = URL(fileURLWithPath: doc.sourcePath).deletingPathExtension().appendingPathExtension("md")
            }
        case "batch", "browse":
            guard let source = env["VOICESCRIBE_UI_SOURCE"] else { return }
            let folder = URL(fileURLWithPath: source).deletingLastPathComponent()
            s.showSnapshotBatch((1...8).map { i in i == 3 ? URL(fileURLWithPath: source) : folder.appendingPathComponent(String(format: "english-%02d.mov", i)) },
                                browsing: state == "browse")
        default: break
        }
    }
}
