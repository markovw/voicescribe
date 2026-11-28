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
                  !(event.window?.firstResponder is NSText),
                  let url = FileDrop.pastedMedia(from: .general) else { return event }
            return onPaste(url) ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
