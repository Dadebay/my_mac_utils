import Foundation
import ImageIO
import Testing

struct UtilityFeatureTests {
    @Test("Bozuk Wallet dosyası korunur; hızlı ekleme veya kaydetme dosyayı ezmez")
    @MainActor func walletCorruptFileIsPreserved() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("wallet.json")
        let corrupt = Data("{broken-wallet".utf8)
        try corrupt.write(to: file)
        let store = WalletStore(fileURL: file)
        #expect(!store.canSave)
        #expect(store.storageError != nil)
        #expect(store.entries.isEmpty)
        #expect(!store.addQuickExpense(title: "test", amount: 12, currency: .tmt, note: ""))
        #expect(!store.save())
        #expect(try Data(contentsOf: file) == corrupt)
    }

    @Test("Wallet hızlı ekleme diske hemen kaydolur, yeniden açınca tek kayıt ve doğru toplam gelir")
    @MainActor func walletImmediatePersistence() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("wallet.json")
        try Data(#"{"entries":[],"knownMonths":[],"seedVersion":3}"#.utf8).write(to: file)
        let store = WalletStore(fileURL: file)
        #expect(store.addQuickExpense(title: "Test Çay", amount: 12.5, currency: .tmt, note: "test"))
        let reopened = WalletStore(fileURL: file)
        #expect(reopened.entries.count == 1)
        #expect(reopened.total(.current, .tmt) == 12.5)
        #expect(reopened.entries.first?.title == "Test Çay")
    }

    @Test("Wallet yazma hatası görünür; başarısız hızlı ekleme çift kayıt bırakmaz")
    @MainActor func walletWriteFailureRetainsNoDuplicate() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("wallet.json")
        try Data(#"{"entries":[],"knownMonths":[],"seedVersion":3}"#.utf8).write(to: file)
        let store = WalletStore(fileURL: file)
        try FileManager.default.removeItem(at: file)
        // Dosyanın yerinde klasör: izin/hız bağımlılığı olmayan gerçek yazma hatası.
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        #expect(!store.addQuickExpense(title: "Test", amount: 10, currency: .usd, note: ""))
        #expect(store.entries.isEmpty)
        #expect(store.knownMonths.isEmpty)
        #expect(store.storageError != nil)
        try FileManager.default.removeItem(at: file)
        #expect(store.addQuickExpense(title: "Test", amount: 10, currency: .usd, note: ""))
        #expect(store.storageError == nil)
        #expect(store.entries.count == 1)
    }

    @Test("SSH ve SFTP argümanları güvenli ve doğru kuruluyor")
    func remoteArguments() throws {
        let host = RemoteHost(address: "example.test", port: 2222, username: "alice")
        #expect(try RemoteConnectionCommand.arguments(for: host, knownHosts: nil)
            == ["-o", "User=alice", "-p", "2222", "--", "example.test"])
        #expect(try RemoteConnectionCommand.arguments(for: host, sftp: true, knownHosts: nil)
            == ["-o", "User=alice", "-P", "2222", "--", "example.test"])

        var invalid = host
        invalid.address = "-oProxyCommand=bad"
        #expect(throws: RemoteConnectionError.invalidAddress) {
            try RemoteConnectionCommand.arguments(for: invalid, knownHosts: nil)
        }
        invalid = host
        invalid.port = 0
        #expect(throws: RemoteConnectionError.invalidPort) {
            try RemoteConnectionCommand.arguments(for: invalid, knownHosts: nil)
        }
    }

    @Test("Wallet ay geçişi ve nottaki tarih doğru hesaplanıyor")
    func walletCalendar() throws {
        #expect(WalletMonth(year: 2026, month: 12).adding(1) == WalletMonth(year: 2027, month: 1))
        #expect(WalletMonth(year: 2026, month: 1).adding(-1) == WalletMonth(year: 2025, month: 12))
        #expect(WalletCalendar.daysIn(WalletMonth(year: 2024, month: 2)) == 29)
        let date = try #require(WalletCalendar.parseDay(in: "Ödendi 02.11.2026"))
        let parts = WalletCalendar.cal.dateComponents([.year, .month, .day], from: date)
        #expect(parts.year == 2026 && parts.month == 11 && parts.day == 2)
    }

    @Test("Resim biçimleri geçici dosyada dönüştürülüp yeniden okunabiliyor")
    func imageConversionRoundTrip() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("GlassDo-Converter-Test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = root.appendingPathComponent("sample.png")
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(
            data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(
            source as CFURL, "public.png" as CFString, 1, nil
        ))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))

        for format in ConverterFormat.allCases {
            let output = try ImageConverterService.convert(source, to: format, quality: 0.8, in: root)
            #expect(FileManager.default.fileExists(atPath: output.path))
            let decoded = try #require(CGImageSourceCreateWithURL(output as CFURL, nil))
            #expect(CGImageSourceGetCount(decoded) == 1)
            let result = try #require(CGImageSourceCreateImageAtIndex(decoded, 0, nil))
            #expect(result.width == 2 && result.height == 2)
        }

        let second = try ImageConverterService.convert(source, to: .jpeg, quality: 0.8, in: root)
        #expect(second.lastPathComponent == "sample (2).jpg")
    }
}
