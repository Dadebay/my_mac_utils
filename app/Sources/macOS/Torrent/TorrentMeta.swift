import Foundation
import CryptoKit

struct TorrentFile: Sendable {
    /// Path relative to the save folder (multi-file torrents start with the torrent's name).
    let components: [String]
    let length: Int
    let offset: Int
}

/// Everything we need from a .torrent file.
struct TorrentMeta: Sendable {
    let name: String
    let pieceLength: Int
    let pieces: [UInt8]
    let totalLength: Int
    let files: [TorrentFile]
    let infoHash: [UInt8]
    let trackers: [String]
    /// The raw bencoded info dictionary (needed to save a magnet's metadata as a .torrent).
    let infoBytes: [UInt8]

    var pieceCount: Int { pieces.count / 20 }
    var infoHashHex: String { infoHash.map { String(format: "%02x", $0) }.joined() }

    func length(ofPiece i: Int) -> Int {
        i == pieceCount - 1 ? totalLength - pieceLength * (pieceCount - 1) : pieceLength
    }

    func expectedHash(ofPiece i: Int) -> ArraySlice<UInt8> { pieces[(i * 20)..<(i * 20 + 20)] }

    static func load(from url: URL) throws -> TorrentMeta {
        guard let data = try? Data(contentsOf: url) else { throw TorrentError.io("Dosya okunamadı.") }
        return try parse([UInt8](data))
    }

    static func parse(_ bytes: [UInt8]) throws -> TorrentMeta {
        var parser = BencodeParser(bytes)
        let root = try parser.parse()
        guard let info = root["info"], let range = parser.infoRange else {
            throw TorrentError.badFormat("info bölümü eksik")
        }
        var candidates: [String] = []
        if let a = root["announce"]?.string { candidates.append(a) }
        for tier in root["announce-list"]?.list ?? [] {
            for t in tier.list ?? [] { if let s = t.string { candidates.append(s) } }
        }
        return try make(info: info, infoBytes: Array(bytes[range]), trackers: candidates)
    }

    /// Builds the metadata from a bare info dictionary (what a magnet link's peers send us).
    static func fromInfo(_ infoBytes: [UInt8], trackers: [String]) throws -> TorrentMeta {
        var parser = BencodeParser(infoBytes)
        return try make(info: try parser.parse(), infoBytes: infoBytes, trackers: trackers)
    }

    private static func make(info: BencodeValue, infoBytes: [UInt8], trackers candidates: [String]) throws -> TorrentMeta {
        guard let pieceLength = info["piece length"]?.int, pieceLength > 0,
              let pieces = info["pieces"]?.bytes, !pieces.isEmpty, pieces.count % 20 == 0 else {
            throw TorrentError.badFormat("info bölümü eksik")
        }
        let name = sanitize(info["name"]?.string ?? "torrent")
        let hash = Array(Insecure.SHA1.hash(data: Data(infoBytes)))

        var files: [TorrentFile] = []
        var total = 0
        if let list = info["files"]?.list {
            for entry in list {
                guard let length = entry["length"]?.int, length >= 0, let path = entry["path"]?.list else {
                    throw TorrentError.badFormat("dosya listesi bozuk")
                }
                let parts = path.compactMap { $0.string }.map(sanitize).filter { !$0.isEmpty }
                guard !parts.isEmpty else { throw TorrentError.badFormat("dosya yolu boş") }
                files.append(TorrentFile(components: [name] + parts, length: length, offset: total))
                total += length
            }
        } else if let length = info["length"]?.int {
            files = [TorrentFile(components: [name], length: length, offset: 0)]
            total = length
        }
        guard total > 0, !files.isEmpty else { throw TorrentError.badFormat("boyut bulunamadı") }
        let count = pieces.count / 20
        guard (total + pieceLength - 1) / pieceLength == count else { throw TorrentError.badFormat("parça sayısı tutmuyor") }

        var trackers: [String] = []
        for c in candidates where !trackers.contains(c) {
            if c.hasPrefix("http://") || c.hasPrefix("https://") || c.hasPrefix("udp://") { trackers.append(c) }
        }
        return TorrentMeta(name: name, pieceLength: pieceLength, pieces: pieces, totalLength: total,
                           files: files, infoHash: hash, trackers: trackers, infoBytes: infoBytes)
    }

    /// A minimal .torrent file for this metadata, so a resolved magnet survives a restart.
    func torrentFileData() -> Data {
        var out = Data("d13:announce-listl".utf8)
        for t in trackers { out.append(Data("l\(t.utf8.count):\(t)e".utf8)) }
        out.append(Data("e4:info".utf8))
        out.append(Data(infoBytes))
        out.append(Data("e".utf8))
        return out
    }

    /// Torrent-supplied names must never be able to leave the save folder.
    private static func sanitize(_ s: String) -> String {
        let cleaned = s.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\0", with: "")
        return (cleaned == "." || cleaned == "..") ? "_" : cleaned
    }
}
