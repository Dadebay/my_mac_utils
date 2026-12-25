import Foundation

/// A parsed `magnet:?xt=urn:btih:…` link.
struct MagnetLink: Sendable {
    let infoHash: [UInt8]
    let name: String?
    let trackers: [String]

    var infoHashHex: String { infoHash.map { String(format: "%02x", $0) }.joined() }

    /// Public trackers used when a magnet carries none (there is no DHT here).
    static let fallbackTrackers = [
        "udp://tracker.opentrackr.org:1337/announce",
        "udp://open.stealth.si:80/announce",
        "udp://exodus.desync.com:6969/announce",
        "udp://tracker.torrent.eu.org:451/announce",
    ]

    static func parse(_ text: String) -> MagnetLink? {
        guard let comps = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              comps.scheme?.lowercased() == "magnet" else { return nil }
        var hash: [UInt8]?
        var name: String?
        var trackers: [String] = []
        for item in comps.queryItems ?? [] {
            guard let value = item.value else { continue }
            switch item.name.lowercased() {
            case "xt":
                if value.lowercased().hasPrefix("urn:btih:") { hash = decodeHash(String(value.dropFirst(9))) }
            case "dn": name = value
            case "tr": trackers.append(value)
            default: break
            }
        }
        guard let hash else { return nil }
        return MagnetLink(infoHash: hash, name: name, trackers: trackers.isEmpty ? fallbackTrackers : trackers)
    }

    /// 40 hex characters or 32 base32 characters.
    private static func decodeHash(_ s: String) -> [UInt8]? {
        if s.count == 40 {
            var out: [UInt8] = []
            var i = s.startIndex
            while i < s.endIndex {
                let j = s.index(i, offsetBy: 2)
                guard let b = UInt8(s[i..<j], radix: 16) else { return nil }
                out.append(b)
                i = j
            }
            return out
        }
        if s.count == 32 {
            let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
            var bits = 0, value = 0
            var out: [UInt8] = []
            for ch in s.uppercased() {
                guard let idx = alphabet.firstIndex(of: ch) else { return nil }
                value = (value << 5) | idx
                bits += 5
                if bits >= 8 { bits -= 8; out.append(UInt8((value >> bits) & 0xff)) }
            }
            return out.count == 20 ? out : nil
        }
        return nil
    }
}
