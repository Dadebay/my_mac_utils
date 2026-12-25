import Cocoa
import FinderSync

/// Finder'da boş alana ya da masaüstüne sağ tıklayınca çıkan "Yeni" menüsü.
///
/// Finder bu sınıfı kendisi kuruyor; adı Info.plist'teki
/// `NSExtensionPrincipalClass` ile eşleşmeli.
final class FinderMenuExtension: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForContainer else { return nil }

        let submenu = NSMenu()
        for document in NewDocument.allCases {
            if let appID = document.requiredAppID,
               NSWorkspace.shared.urlForApplication(withBundleIdentifier: appID) == nil { continue }
            let item = NSMenuItem(title: Self.title(document), action: #selector(createDocument), keyEquivalent: "")
            // Finder menüyü kendi sürecine kopyalıyor; `representedObject`
            // kayboluyor, `tag` kalıyor.
            item.tag = document.rawValue
            item.target = self
            item.image = MenuIcon.tile(for: document)
            submenu.addItem(item)
        }

        let root = NSMenuItem(title: Self.localized("Yeni Belge", "New Document", "Новый документ"), action: nil, keyEquivalent: "")
        root.image = MenuIcon.newDocument(
            isDark: UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        )
        root.submenu = submenu
        let menu = NSMenu()
        menu.addItem(root)
        return menu
    }

    @objc private func createDocument(_ sender: NSMenuItem) {
        guard let document = NewDocument(rawValue: sender.tag),
              let folder = FIFinderSyncController.default().targetedURL()
        else { return }

        do {
            var contents = Data()
            if document != .text {
                guard let template = Bundle.main.url(forResource: "blank", withExtension: document.fileExtension) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                contents = try Data(contentsOf: template)
            }
            try document.create(named: Self.fileName(document), contents: contents, in: folder)
        } catch {
            NSLog("GlassDo: yeni belge oluşturulamadı: %@", error.localizedDescription)
            NSSound.beep()
        }
    }

    /// Üst menü zaten "Yeni Belge" diyor; satırda tür ve uzantı yetiyor.
    private static func title(_ document: NewDocument) -> String {
        let name = switch document {
        case .text: localized("Metin", "Text", "Текст")
        case .word: "Word"
        case .excel: "Excel"
        }
        return "\(name) (.\(document.fileExtension))"
    }

    private static func fileName(_ document: NewDocument) -> String {
        switch document {
        case .text: localized("Yeni Metin Belgesi", "New Text Document", "Новый текстовый документ")
        case .word: localized("Yeni Word Belgesi", "New Word Document", "Новый документ Word")
        case .excel: localized("Yeni Excel Çalışma Sayfası", "New Excel Worksheet", "Новый лист Excel")
        }
    }

    /// Uzantı uygulamanın dil ayarını göremiyor (ayrı süreç, sandbox);
    /// Finder'ın kendisi gibi sistem dilini izliyor.
    private static func localized(_ turkish: String, _ english: String, _ russian: String) -> String {
        let language = Locale.preferredLanguages.first ?? "en"
        if language.hasPrefix("tr") { return turkish }
        if language.hasPrefix("ru") { return russian }
        return english
    }
}
