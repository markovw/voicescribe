import Foundation
import AppKit
import UniformTypeIdentifiers

enum FileDrop {
    static func read(_ provider: NSItemProvider, completion: @escaping (Result<URL, Error>) -> Void) {
        provider.loadDataRepresentation(forTypeIdentifier: "public.file-url") { data, error in
            if let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
                completion(.success(url)); return
            }
            completion(.failure(error ?? NSError(domain: "VoiceScribe", code: 5,
                userInfo: [NSLocalizedDescriptionKey: "Could not read the dropped file. Use Open file to select it."])))
        }
    }

    /// Reads every dropped item, keeping drop order. Reports the first failure only
    /// when nothing could be read.
    static func readAll(_ providers: [NSItemProvider], completion: @escaping ([URL], Error?) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var urls = [URL?](repeating: nil, count: providers.count)
        var firstError: Error?
        for (index, provider) in providers.enumerated() {
            group.enter()
            read(provider) { result in
                lock.lock()
                switch result {
                case .success(let url): urls[index] = url
                case .failure(let error): if firstError == nil { firstError = error }
                }
                lock.unlock()
                group.leave()
            }
        }
        group.notify(queue: .main) {
            let read = urls.compactMap { $0 }
            completion(read, read.isEmpty ? firstError : nil)
        }
    }

    /// Whether Cmd+V belongs to a text editor. Read-only selectable text (SwiftUI
    /// `textSelection`) and editors left behind by a removed view keep first
    /// responder status, so only an editable text view still in its window counts.
    static func isEditingText(_ responder: NSResponder?) -> Bool {
        guard let text = responder as? NSTextView, text.isEditable, text.window != nil else { return false }
        // A field editor belongs to the control it edits; that control must still be on screen.
        if text.isFieldEditor, let owner = text.delegate as? NSView { return owner.window != nil }
        return true
    }

    /// First audio or video file copied to the pasteboard (for example with Cmd+C in Finder).
    static func pastedMedia(from pasteboard: NSPasteboard) -> URL? {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.first { url in
            guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
            return type.conforms(to: .movie) || type.conforms(to: .audio)
        }
    }
}

/// Handles Cmd+V with a copied media file as if the file were dropped on the window.
/// Text fields keep their normal paste behaviour.
@MainActor final class MediaPasteMonitor: ObservableObject {
    private var monitor: Any?

    func start(onPaste: @escaping @MainActor (URL) -> Bool) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags == .command, event.charactersIgnoringModifiers?.lowercased() == "v",
                  !FileDrop.isEditingText(event.window?.firstResponder),
                  let url = FileDrop.pastedMedia(from: .general) else { return event }
            return onPaste(url) ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
