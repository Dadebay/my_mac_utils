import Foundation
import CryptoKit

/// Downloads a torrent's info dictionary from peers (BEP 9 / BEP 10) so a magnet link can start.
final class MetadataFetcher: @unchecked Sendable {
    private let magnet: MagnetLink
    private let peerID: [UInt8]
    private let lock = NSLock()
    private var finished = false
    private var pending: [PeerAddress] = []
    private var tried: Set<PeerAddress> = []
    private var sockets: [PeerSocket] = []
    private var running = 0
    private var completion: (@Sendable (Result<[UInt8], Error>) -> Void)?

    init(magnet: MagnetLink) {
        self.magnet = magnet
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789".utf8)
        peerID = Array("-MU0001-".utf8) + (0..<12).map { _ in alphabet.randomElement()! }
    }

    func start(completion: @escaping @Sendable (Result<[UInt8], Error>) -> Void) {
        lock.lock(); self.completion = completion; lock.unlock()
        for t in magnet.trackers { Thread.detachNewThread { self.trackerLoop(t) } }
        Thread.detachNewThread { self.managerLoop() }
    }

    func cancel() { finish(nil, error: nil) }

    private var isFinished: Bool {
        lock.lock(); defer { lock.unlock() }
        return finished
    }

    private func finish(_ bytes: [UInt8]?, error: Error?) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        let done = completion
        completion = nil
        for s in sockets { s.shutdown() }
        lock.unlock()
        if let bytes { done?(.success(bytes)) } else if let error { done?(.failure(error)) }
    }

    private func trackerLoop(_ tracker: String) {
        var event = "started"
        while !isFinished {
            if let r = try? TrackerClient.announce(tracker: tracker, infoHash: magnet.infoHash, peerID: peerID, port: 6881,
                                                   downloaded: 0, left: 1, event: event) {
                event = ""
                lock.lock()
                for p in r.peers.shuffled() where !tried.contains(p) && !pending.contains(p) { pending.append(p) }
                lock.unlock()
            }
            for _ in 0..<30 {
                if isFinished { return }
                Thread.sleep(forTimeInterval: 1)
            }
        }
    }

    private func managerLoop() {
        let deadline = Date().addingTimeInterval(180)
        while !isFinished {
            if Date() > deadline {
                finish(nil, error: TorrentError.io("Magnet bilgisi alınamadı (eş bulunamadı ya da yanıt vermedi)."))
                return
            }
            lock.lock()
            while running < 25, let p = pending.popLast() {
                tried.insert(p)
                running += 1
                Thread.detachNewThread { self.fetch(from: p) }
            }
            lock.unlock()
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    private func fetch(from addr: PeerAddress) {
        defer { lock.lock(); running -= 1; lock.unlock() }
        guard let sock = PeerSocket(host: addr.host, port: addr.port, connectTimeout: 6) else { return }
        lock.lock()
        if finished { lock.unlock(); sock.close(); return }
        sockets.append(sock)
        lock.unlock()
        defer { sock.close() }
        do {
            if let info = try exchange(sock) { finish(info, error: nil) }
        } catch {}
    }

    private func extended(_ id: UInt8, _ payload: [UInt8]) -> [UInt8] {
        var m: [UInt8] = []
        m.appendBE(UInt32(payload.count + 2))
        m.append(20)
        m.append(id)
        return m + payload
    }

    private func exchange(_ sock: PeerSocket) throws -> [UInt8]? {
        let proto = Array("BitTorrent protocol".utf8)
        var reserved = [UInt8](repeating: 0, count: 8)
        reserved[5] = 0x10 // extension protocol
        try sock.write([19] + proto + reserved + magnet.infoHash + peerID)
        let reply = try sock.readExactly(68)
        guard reply[0] == 19, Array(reply[28..<48]) == magnet.infoHash, reply[25] & 0x10 != 0 else { return nil }
        try sock.write(extended(0, Array("d1:md11:ut_metadatai1eee".utf8)))

        let deadline = Date().addingTimeInterval(40)
        var peerExt: UInt8 = 0
        var buffer: [UInt8] = []
        var got: [Bool] = []
        var gotCount = 0
        while Date() < deadline, !isFinished {
            let header: [UInt8]
            do { header = try sock.readExactly(4, idle: true) } catch PeerError.timeout { continue }
            let length = Int(header.u32(at: 0))
            if length == 0 { continue }
            guard length <= 2 << 20 else { return nil }
            let msg = try sock.readExactly(length)
            guard msg[0] == 20, msg.count > 2 else { continue }
            let payload = Array(msg[2...])

            if msg[1] == 0 { // the peer's extension handshake
                var p = BencodeParser(payload)
                let dict = try p.parse()
                guard let id = dict["m"]?["ut_metadata"]?.int, id > 0, id < 256,
                      let size = dict["metadata_size"]?.int, size > 0, size <= 8 << 20 else { return nil }
                peerExt = UInt8(id)
                let pieces = (size + 16383) / 16384
                buffer = [UInt8](repeating: 0, count: size)
                got = [Bool](repeating: false, count: pieces)
                for i in 0..<pieces {
                    try sock.write(extended(peerExt, Array("d8:msg_typei0e5:piecei\(i)ee".utf8)))
                }
            } else if msg[1] == 1, !got.isEmpty {
                var p = BencodeParser(payload)
                let dict = try p.parse()
                guard let type = dict["msg_type"]?.int else { continue }
                if type == 2 { return nil } // rejected
                guard type == 1, let piece = dict["piece"]?.int, piece >= 0, piece < got.count, !got[piece] else { continue }
                let data = payload[p.offset...]
                let start = piece * 16384
                guard start + data.count <= buffer.count else { return nil }
                buffer.replaceSubrange(start..<(start + data.count), with: data)
                got[piece] = true
                gotCount += 1
                if gotCount == got.count {
                    guard Array(Insecure.SHA1.hash(data: Data(buffer))) == magnet.infoHash else { return nil }
                    return buffer
                }
            }
        }
        return nil
    }
}
