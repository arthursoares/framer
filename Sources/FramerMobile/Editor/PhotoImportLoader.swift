import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import FramerCore

/// A picked photo copied byte-for-byte into its own temp folder.
///
/// Keeping the original bytes (not a re-encode) is what preserves EXIF
/// orientation and metadata, and keeping the original file name and type lets
/// the editor show "IMG_1234" instead of an opaque ID. The folder is unique per
/// import, so two photos with the same name can't collide.
struct ImportedPhotoFile: Transferable, Sendable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            // The received file is deleted when this closure returns; copy it now.
            let folder = PhotoImportLoader.makeImportFolder()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = folder.appendingPathComponent(received.file.lastPathComponent)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return ImportedPhotoFile(url: destination)
        }
    }
}

struct LoadedPhoto: Sendable {
    let item: PhotoItem
    /// Folder holding the imported file; delete it to discard the import.
    let folder: URL
}

enum PhotoImportLoader {
    nonisolated static func makeImportFolder() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("FramerImport-\(UUID().uuidString)", isDirectory: true)
    }

    /// Loads one picked photo, keeping its original name, type and bytes.
    /// Returns nil when the photo can't be loaded or the task was cancelled.
    @MainActor
    static func load(_ pickerItem: PhotosPickerItem, index: Int) async -> LoadedPhoto? {
        let fallbackExtension = pickerItem.supportedContentTypes.first?.preferredFilenameExtension

        if let file = try? await pickerItem.loadTransferable(type: ImportedPhotoFile.self) {
            let folder = file.url.deletingLastPathComponent()
            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: folder)
                return nil
            }
            let finalName = ShareFileNaming.importedFileName(
                suggested: file.url.lastPathComponent,
                fallbackExtension: fallbackExtension,
                fallbackIndex: index
            )
            var url = file.url
            if finalName != url.lastPathComponent {
                let renamed = folder.appendingPathComponent(finalName)
                if (try? FileManager.default.moveItem(at: url, to: renamed)) != nil { url = renamed }
            }
            return LoadedPhoto(item: PhotoItem(url: url), folder: folder)
        }

        guard !Task.isCancelled,
              let data = try? await pickerItem.loadTransferable(type: Data.self) else { return nil }
        let folder = makeImportFolder()
        let name = ShareFileNaming.importedFileName(
            suggested: nil, fallbackExtension: fallbackExtension, fallbackIndex: index
        )
        let url = folder.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return LoadedPhoto(item: PhotoItem(url: url), folder: folder)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
    }
}
