import Foundation

enum TorrentError: LocalizedError {
    case badFormat(String)
    case io(String)
    case tracker(String)

    var errorDescription: String? {
        switch self {
        case .badFormat(let s): "Geçersiz .torrent dosyası: \(s)"
        case .io(let s): s
        case .tracker(let s): "Tracker hatası: \(s)"
        }
    }
}

/// A decoded bencode value. Dictionary keys are always ASCII in torrent files.
enum BencodeValue {
    case int(Int)
    case bytes([UInt8])
    case list([BencodeValue])
    case dict([String: BencodeValue])

    var int: Int? { if case .int(let v) = self { v } else { nil } }
    var bytes: [UInt8]? { if case .bytes(let v) = self { v } else { nil } }
    var string: String? { bytes.map { String(decoding: $0, as: UTF8.self) } }
    var list: [BencodeValue]? { if case .list(let v) = self { v } else { nil } }
    var dict: [String: BencodeValue]? { if case .dict(let v) = self { v } else { nil } }
    subscript(key: String) -> BencodeValue? { dict?[key] }
}

struct BencodeParser {
    private let data: [UInt8]
    private var pos = 0
    /// How many bytes have been consumed so far (the metadata exchange appends raw data after a dictionary).
    var offset: Int { pos }
    /// Byte range of the top-level "info" dictionary: the info hash is the SHA-1 of exactly these bytes.
    private(set) var infoRange: Range<Int>?

    init(_ data: [UInt8]) { self.data = data }

    mutating func parse(depth: Int = 0) throws -> BencodeValue {
        guard depth < 64, pos < data.count else { throw TorrentError.badFormat("beklenmeyen son") }
        switch data[pos] {
        case UInt8(ascii: "i"):
            pos += 1
            let start = pos
            while pos < data.count, data[pos] != UInt8(ascii: "e") { pos += 1 }
            guard pos < data.count, let n = Int(String(decoding: data[start..<pos], as: UTF8.self)) else {
                throw TorrentError.badFormat("sayı okunamadı")
            }
            pos += 1
            return .int(n)
        case UInt8(ascii: "l"):
            pos += 1
            var items: [BencodeValue] = []
            while pos < data.count, data[pos] != UInt8(ascii: "e") { items.append(try parse(depth: depth + 1)) }
            guard pos < data.count else { throw TorrentError.badFormat("liste kapanmadı") }
            pos += 1
            return .list(items)
        case UInt8(ascii: "d"):
            pos += 1
            var dict: [String: BencodeValue] = [:]
            while pos < data.count, data[pos] != UInt8(ascii: "e") {
                let key = String(decoding: try parseBytes(), as: UTF8.self)
                let valueStart = pos
                let value = try parse(depth: depth + 1)
                if depth == 0, key == "info" { infoRange = valueStart..<pos }
                dict[key] = value
            }
            guard pos < data.count else { throw TorrentError.badFormat("sözlük kapanmadı") }
            pos += 1
            return .dict(dict)
        case UInt8(ascii: "0")...UInt8(ascii: "9"):
            return .bytes(try parseBytes())
        default:
            throw TorrentError.badFormat("bilinmeyen karakter")
        }
    }

    private mutating func parseBytes() throws -> [UInt8] {
        let start = pos
        while pos < data.count, data[pos] != UInt8(ascii: ":") { pos += 1 }
        guard pos < data.count, let n = Int(String(decoding: data[start..<pos], as: UTF8.self)), n >= 0,
              pos + 1 + n <= data.count else {
            throw TorrentError.badFormat("metin okunamadı")
        }
        let out = Array(data[(pos + 1)..<(pos + 1 + n)])
        pos += 1 + n
        return out
    }
}

extension Array where Element == UInt8 {
    mutating func appendBE(_ v: UInt32) {
        append(contentsOf: [UInt8(truncatingIfNeeded: v >> 24), UInt8(truncatingIfNeeded: v >> 16),
                            UInt8(truncatingIfNeeded: v >> 8), UInt8(truncatingIfNeeded: v)])
    }

    mutating func appendBE(_ v: UInt64) {
        appendBE(UInt32(truncatingIfNeeded: v >> 32))
        appendBE(UInt32(truncatingIfNeeded: v))
    }

    func u32(at i: Int) -> UInt32 {
        (UInt32(self[i]) << 24) | (UInt32(self[i + 1]) << 16) | (UInt32(self[i + 2]) << 8) | UInt32(self[i + 3])
    }
}
