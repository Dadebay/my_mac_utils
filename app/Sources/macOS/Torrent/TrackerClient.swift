import Foundation
import Darwin

struct PeerAddress: Hashable, Sendable {
    let host: String
    let port: UInt16
}

struct AnnounceResult {
    var peers: [PeerAddress]
    var interval: Int
}

private final class ResultBox: @unchecked Sendable {
    var data: Data?
    var error: Error?
}

enum TrackerClient {
    static func announce(tracker: String, infoHash: [UInt8], peerID: [UInt8], port: UInt16,
                         downloaded: Int, left: Int, event: String) throws -> AnnounceResult {
        if tracker.hasPrefix("udp://") {
            return try udp(tracker, infoHash, peerID, port, downloaded, left, event)
        }
        return try http(tracker, infoHash, peerID, port, downloaded, left, event)
    }

    // MARK: HTTP(S)

    private static func percentEncode(_ bytes: [UInt8]) -> String {
        bytes.map { b -> String in
            let c = Character(UnicodeScalar(b))
            if c.isASCII, c.isLetter || c.isNumber || "-_.~".contains(c) { return String(c) }
            return String(format: "%%%02X", b)
        }.joined()
    }

    private static func http(_ tracker: String, _ infoHash: [UInt8], _ peerID: [UInt8], _ port: UInt16,
                             _ downloaded: Int, _ left: Int, _ event: String) throws -> AnnounceResult {
        var query = "info_hash=\(percentEncode(infoHash))&peer_id=\(percentEncode(peerID))"
        query += "&port=\(port)&uploaded=0&downloaded=\(downloaded)&left=\(left)&compact=1&numwant=80"
        if !event.isEmpty { query += "&event=\(event)" }
        guard let url = URL(string: tracker + (tracker.contains("?") ? "&" : "?") + query) else {
            throw TorrentError.tracker("adres geçersiz")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let box = ResultBox()
        let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, _, error in
            box.data = data
            box.error = error
            sem.signal()
        }.resume()
        sem.wait()
        if let e = box.error { throw TorrentError.tracker(e.localizedDescription) }
        guard let data = box.data else { throw TorrentError.tracker("boş yanıt") }

        var parser = BencodeParser([UInt8](data))
        let root = try parser.parse()
        if let reason = root["failure reason"]?.string { throw TorrentError.tracker(reason) }
        var peers: [PeerAddress] = []
        if let compact = root["peers"]?.bytes {
            peers = parseCompact(compact, at: 0)
        } else if let list = root["peers"]?.list {
            for p in list {
                if let ip = p["ip"]?.string, let port = p["port"]?.int, port > 0, port < 65536 {
                    peers.append(PeerAddress(host: ip, port: UInt16(port)))
                }
            }
        }
        return AnnounceResult(peers: peers, interval: root["interval"]?.int ?? 1800)
    }

    private static func parseCompact(_ b: [UInt8], at start: Int) -> [PeerAddress] {
        var out: [PeerAddress] = []
        var i = start
        while i + 6 <= b.count {
            let port = UInt16(b[i + 4]) << 8 | UInt16(b[i + 5])
            if port != 0 { out.append(PeerAddress(host: "\(b[i]).\(b[i + 1]).\(b[i + 2]).\(b[i + 3])", port: port)) }
            i += 6
        }
        return out
    }

    // MARK: UDP (BEP 15)

    private static func udp(_ tracker: String, _ infoHash: [UInt8], _ peerID: [UInt8], _ port: UInt16,
                            _ downloaded: Int, _ left: Int, _ event: String) throws -> AnnounceResult {
        guard let comps = URLComponents(string: tracker), let host = comps.host, let trackerPort = comps.port else {
            throw TorrentError.tracker("adres geçersiz")
        }
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(trackerPort), &hints, &res) == 0, let info = res else {
            throw TorrentError.tracker("\(host) bulunamadı")
        }
        defer { freeaddrinfo(res) }
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { throw TorrentError.tracker("soket açılamadı") }
        defer { Darwin.close(fd) }
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        guard connect(fd, info.pointee.ai_addr, info.pointee.ai_addrlen) == 0 else {
            throw TorrentError.tracker("bağlanılamadı")
        }

        func exchange(_ packet: [UInt8], minLength: Int, action: UInt32, tid: UInt32) throws -> [UInt8] {
            for _ in 0..<3 {
                _ = packet.withUnsafeBytes { send(fd, $0.baseAddress!, packet.count, 0) }
                var buf = [UInt8](repeating: 0, count: 4096)
                let n = buf.withUnsafeMutableBytes { recv(fd, $0.baseAddress!, 4096, 0) }
                guard n >= 8 else { continue }
                let reply = Array(buf[..<n])
                guard reply.u32(at: 4) == tid else { continue }
                if reply.u32(at: 0) == 3 { throw TorrentError.tracker(String(decoding: reply[8...], as: UTF8.self)) }
                if reply.u32(at: 0) == action, n >= minLength { return reply }
            }
            throw TorrentError.tracker("yanıt yok")
        }

        let tid1 = UInt32.random(in: 1...UInt32.max)
        var connectPacket: [UInt8] = []
        connectPacket.appendBE(UInt64(0x41727101980))
        connectPacket.appendBE(UInt32(0))
        connectPacket.appendBE(tid1)
        let connectReply = try exchange(connectPacket, minLength: 16, action: 0, tid: tid1)
        let connectionID = (UInt64(connectReply.u32(at: 8)) << 32) | UInt64(connectReply.u32(at: 12))

        let tid2 = UInt32.random(in: 1...UInt32.max)
        var a: [UInt8] = []
        a.appendBE(connectionID)
        a.appendBE(UInt32(1))
        a.appendBE(tid2)
        a.append(contentsOf: infoHash)
        a.append(contentsOf: peerID)
        a.appendBE(UInt64(downloaded))
        a.appendBE(UInt64(left))
        a.appendBE(UInt64(0))
        a.appendBE(UInt32(event == "started" ? 2 : event == "completed" ? 1 : 0))
        a.appendBE(UInt32(0))
        a.appendBE(UInt32.random(in: 0...UInt32.max))
        a.appendBE(UInt32.max) // num_want = -1 (default)
        a.append(UInt8(port >> 8))
        a.append(UInt8(port & 0xff))
        let reply = try exchange(a, minLength: 20, action: 1, tid: tid2)
        return AnnounceResult(peers: parseCompact(reply, at: 20), interval: Int(reply.u32(at: 8)))
    }
}
