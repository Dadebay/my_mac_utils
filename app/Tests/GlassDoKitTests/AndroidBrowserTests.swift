import Foundation
import Testing

private func phoneFile(_ name: String, directory: Bool = false) -> AndroidFile {
    AndroidFile(name: name, path: "/sdcard/DCIM/Camera/\(name)",
                isDirectory: directory, linkTarget: nil, size: 12, modified: "")
}

struct AndroidBrowserTests {
    @Test("Image and video filters distinguish media from folders and other files")
    @MainActor func mediaFilters() {
        let files = [phoneFile("Photo.JPG"), phoneFile("clip.MP4"), phoneFile("note.txt"),
                     phoneFile("folder.jpg", directory: true)]
        let model = AndroidBrowserModel(serial: "test-only", initialFiles: files)
        #expect(model.visibleFiles == files)
        model.mediaFilter = .images
        #expect(model.visibleFiles.map(\.name) == ["Photo.JPG"])
        model.mediaFilter = .videos
        #expect(model.visibleFiles.map(\.name) == ["clip.MP4"])
    }

    @Test("Select all and changing filters cannot retain hidden destructive selections")
    @MainActor func filteredSelection() {
        let model = AndroidBrowserModel(serial: "test-only", initialFiles: [
            phoneFile("one.jpg"), phoneFile("two.mp4"), phoneFile("folder", directory: true)
        ])
        model.selectAll()
        #expect(model.selectedPaths.count == 2)
        model.mediaFilter = .images
        #expect(model.selectedFiles.map(\.name) == ["one.jpg"])
        model.mediaFilter = .videos
        #expect(model.selectedPaths.isEmpty)
        model.selectAll()
        #expect(model.selectedFiles.map(\.name) == ["two.mp4"])
    }

    @Test("Dragging a selection exports all 42 media files, not just the grabbed tile")
    @MainActor func multiFileDrag() {
        let files = (1...42).map { phoneFile("photo-\($0).jpg") }
        let model = AndroidBrowserModel(serial: "test-only", initialFiles: files)
        model.selectAll()
        let payload = model.dragItems(for: Array(model.selectedPaths))
        #expect(payload.count == 42)
        #expect(Set(payload.map(\.id)) == Set(files.map(\.path)))
        #expect(model.dragItems(for: [files[3].path]).map(\.id) == [files[3].path])
    }

    @Test("Saving a same-name export preserves the original and the filename extension")
    func sameNameExport() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = directory.appendingPathComponent("photo.jpg")
        try Data("original".utf8).write(to: original)
        let output = try await AndroidFileExport.save(phoneFile("photo.jpg"), to: directory) { _, url in
            try Data("new".utf8).write(to: url)
        }
        #expect(output.lastPathComponent == "photo (2).jpg")
        #expect(try Data(contentsOf: original) == Data("original".utf8))
        #expect(try Data(contentsOf: output) == Data("new".utf8))
    }

    @Test("A failed phone transfer removes its partial staging file")
    func partialExport() async throws {
        enum Failure: Error { case disconnected }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        await #expect(throws: Failure.disconnected) {
            try await AndroidFileExport.save(phoneFile("clip.mp4"), to: directory) { _, url in
                try Data("partial".utf8).write(to: url)
                throw Failure.disconnected
            }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    @Test("A folder upload counts the bytes of every nested file, not the folder entry")
    func folderExpansion() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let nested = root.appendingPathComponent("a/b")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("empty"), withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(count: 5000).write(to: root.appendingPathComponent("top file.bin"))
        try Data(count: 7000).write(to: nested.appendingPathComponent("deep.apk"))

        let items = try await AndroidUploadItem.expand(root)
        #expect(items.map(\.relativePath) == ["a/b/deep.apk", "empty", "top file.bin"])
        #expect(items.map(\.size) == [7000, 0, 5000])

        let single = try await AndroidUploadItem.expand(root.appendingPathComponent("top file.bin"))
        #expect(single.map(\.relativePath) == [nil])
        #expect(single.map(\.size) == [5000])
    }
}
