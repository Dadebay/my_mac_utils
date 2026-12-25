import Foundation

/// Finder'ın sağ tık menüsünden oluşturulabilen boş belgeler.
enum NewDocument: Int, CaseIterable {
    case text, word, excel

    var fileExtension: String {
        switch self {
        case .text: "txt"
        case .word: "docx"
        case .excel: "xlsx"
        }
    }

    /// Belgeyi açan uygulama kurulu değilse menüde gösterilmiyor;
    /// metin dosyası için şart yok.
    var requiredAppID: String? {
        switch self {
        case .text: nil
        case .word: "com.microsoft.Word"
        case .excel: "com.microsoft.Excel"
        }
    }

    /// Dosyayı oluşturur. Ad doluysa sonuna sayı ekler; var olan bir
    /// dosyanın üstüne hiçbir koşulda yazmaz.
    @discardableResult
    func create(named name: String, contents: Data, in folder: URL) throws -> URL {
        var number = 1
        while true {
            let fileName = number == 1 ? name : "\(name) \(number)"
            let url = folder.appendingPathComponent(fileName).appendingPathExtension(fileExtension)
            do {
                try contents.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists {
                number += 1
            }
        }
    }
}
