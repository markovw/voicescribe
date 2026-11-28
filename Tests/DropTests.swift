import AppKit
import UniformTypeIdentifiers

@main struct DropTests {
    static func main() async throws {
        let expected = URL(fileURLWithPath: "/tmp/пример видео с пробелами.mp4")
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier, visibility: .all) { done in
            done(expected.dataRepresentation, nil)
            return nil
        }
        let loaded: URL = try await withCheckedThrowingContinuation { continuation in
            FileDrop.read(provider) { result in continuation.resume(with: result) }
        }
        assert(loaded == expected)
        print("PASS: native file-url drop decoding with spaces and Cyrillic filename")

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("VoiceScribeDropTests"))
        pasteboard.clearContents()
        let text = URL(fileURLWithPath: "/tmp/notes.txt")
        pasteboard.writeObjects([text as NSURL, expected as NSURL])
        assert(FileDrop.pastedMedia(from: pasteboard) == expected)
        pasteboard.clearContents()
        pasteboard.writeObjects([text as NSURL])
        assert(FileDrop.pastedMedia(from: pasteboard) == nil)
        pasteboard.clearContents()
        pasteboard.setString("/tmp/video.mp4", forType: .string)
        assert(FileDrop.pastedMedia(from: pasteboard) == nil)
        pasteboard.releaseGlobally()

        assert(!FileDrop.isEditingText(nil))
        let readOnly = NSTextView(); readOnly.isEditable = false
        assert(!FileDrop.isEditingText(readOnly))
        let detached = NSTextView()
        assert(!FileDrop.isEditingText(detached))
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 200, height: 100), styleMask: [], backing: .buffered, defer: true)
        let editor = NSTextView(); window.contentView?.addSubview(editor)
        assert(FileDrop.isEditingText(editor))
        let selectable = NSTextView(); selectable.isEditable = false; window.contentView?.addSubview(selectable)
        assert(!FileDrop.isEditingText(selectable))
        print("PASS: media paste ignores read-only and detached text responders")
        print("PASS: pasted media file selection skips non-media files and plain text")
    }
}
