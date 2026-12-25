import Foundation
import Testing

struct NewDocumentTests {
    @Test("Ad doluysa numara eklenir, var olan dosyaya dokunulmaz")
    func neverOverwrites() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let first = try NewDocument.text.create(named: "Yeni", contents: Data("ilk".utf8), in: folder)
        let second = try NewDocument.text.create(named: "Yeni", contents: Data(), in: folder)

        #expect(first.lastPathComponent == "Yeni.txt")
        #expect(second.lastPathComponent == "Yeni 2.txt")
        #expect(try String(contentsOf: first, encoding: .utf8) == "ilk")
    }

    @Test("Yazılamayan klasörde sonsuz döngü yok, hata dönüyor")
    func missingFolderThrows() {
        let folder = URL(fileURLWithPath: "/yok-\(UUID().uuidString)")
        #expect(throws: (any Error).self) {
            try NewDocument.excel.create(named: "Yeni", contents: Data(), in: folder)
        }
    }
}
