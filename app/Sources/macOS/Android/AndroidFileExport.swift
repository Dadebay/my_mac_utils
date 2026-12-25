import CoreTransferable
import Foundation
import UniformTypeIdentifiers

enum AndroidFileExport {
    /// Write to a private staging folder first. Existing Mac files are never
    /// overwritten, and a failed transfer leaves no incomplete destination file.
    static func save(
        _ file: AndroidFile, to directory: URL,
        pull: @Sendable (AndroidFile, URL) async throws -> Void
    ) async throws -> URL {
        let manager = FileManager.default
        let staging = directory.appendingPathComponent(".GlassDoTransfer-\(UUID().uuidString)")
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }
        let temporary = staging.appendingPathComponent(file.name)
        try await pull(file, temporary)
        var target = directory.appendingPathComponent(file.name)
        let ext = target.pathExtension
        let stem = target.deletingPathExtension().lastPathComponent
        var suffix = 2
        while manager.fileExists(atPath: target.path) {
            target = directory.appendingPathComponent(
                ext.isEmpty ? "\(stem) (\(suffix))" : "\(stem) (\(suffix)).\(ext)")
            suffix += 1
        }
        try manager.moveItem(at: temporary, to: target)
        return target
    }
}

struct AndroidDraggedFile: Transferable, Identifiable {
    var id: String { file.path }
    let file: AndroidFile
    let exporter: AndroidDragExportSession

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { item in
            SentTransferredFile(try await item.exporter.export(item.file))
        }
        .suggestedFileName { $0.file.name }
    }
}

actor AndroidDragExportSession {
    private let service: AndroidFileService
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("GlassDoAndroidDrag/\(UUID().uuidString)")
    private var tail: _Concurrency.Task<URL, Error>?
    private var exports: [String: _Concurrency.Task<URL, Error>] = [:]

    init(service: AndroidFileService) { self.service = service }

    func export(_ file: AndroidFile) async throws -> URL {
        if let existing = exports[file.path] { return try await existing.value }
        let previous = tail
        let service = service
        let directory = directory
        let task = _Concurrency.Task {
            _ = try? await previous?.value
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return try await AndroidFileExport.save(file, to: directory) { file, url in
                try await service.pull(file, to: url)
            }
        }
        exports[file.path] = task
        tail = task
        return try await task.value
    }
}
