import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PickedDocument {
    let localURL: URL
    let originalFileName: String
}

/// Native UIDocumentPickerViewController wrapper using `asCopy: true` and `[.item]`
/// so `.p12`, `.pfx`, `.mobileprovision`, and `.ipa` files from Files / iCloud / Google Drive
/// are always selectable and immediately copied into a readable local temp file.
struct DocumentPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onPick: (PickedDocument) -> Void
    let onCancel: () -> Void

    init(
        contentTypes: [UTType] = [.item],
        onPick: @escaping (PickedDocument) -> Void,
        onCancel: @escaping () -> Void = {}
    ) {
        self.contentTypes = contentTypes
        self.onPick = onPick
        self.onCancel = onCancel
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (PickedDocument) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (PickedDocument) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let sourceURL = urls.first else {
                onCancel()
                return
            }

            let originalName = sourceURL.lastPathComponent
            let fm = FileManager.default
            let stageDir = fm.temporaryDirectory.appendingPathComponent("SignerBox-Picked", isDirectory: true)
            try? fm.createDirectory(at: stageDir, withIntermediateDirectories: true)

            let stagedURL = stageDir.appendingPathComponent("\(UUID().uuidString)-\(originalName)")
            let access = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if access { sourceURL.stopAccessingSecurityScopedResource() }
            }

            do {
                if fm.fileExists(atPath: stagedURL.path) {
                    try fm.removeItem(at: stagedURL)
                }
                try fm.copyItem(at: sourceURL, to: stagedURL)
                let doc = PickedDocument(localURL: stagedURL, originalFileName: originalName)
                DispatchQueue.main.async {
                    self.onPick(doc)
                }
            } catch {
                let doc = PickedDocument(localURL: sourceURL, originalFileName: originalName)
                DispatchQueue.main.async {
                    self.onPick(doc)
                }
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            DispatchQueue.main.async {
                self.onCancel()
            }
        }
    }
}
