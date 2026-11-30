import AppKit

/// Puts the window into a fixed state for UI snapshots (`scripts/snapshot-ui.sh`).
/// Only active with an isolated validation library, so it never touches user data.
@MainActor enum UISnapshotState {
    static func apply(to s: Studio) {
        let env = ProcessInfo.processInfo.environment
        guard env["VOICESCRIBE_LIBRARY_DIR"]?.isEmpty == false, let state = env["VOICESCRIBE_UI_STATE"] else { return }
        if let width = env["VOICESCRIBE_UI_WIDTH"].flatMap(Double.init) {
            // The window is attached after the first appearance; resize on the next turn.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                guard let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.height > 300 }) else { return }
                window.setFrame(CGRect(x: window.frame.minX, y: window.frame.minY, width: width,
                                       height: Double(env["VOICESCRIBE_UI_HEIGHT"] ?? "") ?? 760), display: true)
            }
        }
        switch state {
        case "setup":
            if let source = env["VOICESCRIBE_UI_SOURCE"] { s.load(URL(fileURLWithPath: source)) }
        case "document", "saved":
            guard let doc = s.history.first else { return }
            s.open(doc)
            if state == "saved" {
                s.savedExportURL = URL(fileURLWithPath: doc.sourcePath).deletingPathExtension().appendingPathExtension("md")
            }
        case "batch":
            guard let source = env["VOICESCRIBE_UI_SOURCE"] else { return }
            let folder = URL(fileURLWithPath: source).deletingLastPathComponent()
            s.showSnapshotBatch((1...8).map { i in i == 3 ? URL(fileURLWithPath: source) : folder.appendingPathComponent(String(format: "english-%02d.mov", i)) })
        default: break
        }
    }
}
