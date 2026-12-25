import Foundation
import CryptoKit

enum TorrentState: Equatable, Sendable {
    case queued, resolving, checking, connecting, downloading, completed, paused
    case failed(String)
}

struct TorrentSnapshot: Sendable {
    var state: TorrentState
    var completedPieces: Int
    var verifiedBytes: Int
    var receivedBytes: Int
    var peers: Int
    var checkProgress: Double
}

/// One running download. Spawns a thread per tracker and per peer; all shared state sits behind `lock`.
/// This is a leech-only client: it does not serve pieces to other peers.
final class TorrentSession: @unchecked Sendable {
    let meta: TorrentMeta
    private let peerID: [UInt8]
    private let storage: FileStorage
    private let maxPeers: Int
    private let listenPort: UInt16 = 6881

    private let lock = NSLock()
    private var have: [Bool]
    private var claimCount: [Int]
    private var doneCount = 0
    private var verifiedBytes = 0
    private var receivedBytes = 0
    private var state: TorrentState = .connecting
    private var stopped = false
    private var connectedPeers = 0
    private var runningPeerThreads = 0
    private var pending: [PeerAddress] = []
    private var active: Set<PeerAddress> = []
    private var lastAttempt: [PeerAddress: Date] = [:]
    private var sockets: [PeerAddress: PeerSocket] = [:]
    private var checkProgress = 0.0

    init(meta: TorrentMeta, saveDir: URL) throws {
        self.meta = meta
        storage = try FileStorage(meta: meta, baseDir: saveDir)
        have = [Bool](repeating: false, count: meta.pieceCount)
        claimCount = [Int](repeating: 0, count: meta.pieceCount)
        maxPeers = max(8, min(40, (128 << 20) / meta.pieceLength))
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789".utf8)
        peerID = Array("-MU0001-".utf8) + (0..<12).map { _ in alphabet.randomElement()! }
    }

    func start() {
        Thread.detachNewThread { self.run() }
    }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        stopped = true
        if state != .completed { state = .paused }
        for s in sockets.values { s.shutdown() }
    }

    func snapshot() -> TorrentSnapshot {
        lock.lock(); defer { lock.unlock() }
        var s = state
        if s == .connecting, connectedPeers > 0 { s = .downloading }
        return TorrentSnapshot(state: s, completedPieces: doneCount, verifiedBytes: verifiedBytes,
                               receivedBytes: receivedBytes, peers: connectedPeers, checkProgress: checkProgress)
    }

    // MARK: Coordinator

    private func run() {
        if meta.trackers.isEmpty { return fail("Torrent'te tracker adresi yok.") }
        if storage.existedBefore {
            setState(.checking)
            recheckExisting()
        }
        if isDone { finishIfComplete(); return }
        setState(.connecting)
        for t in meta.trackers { Thread.detachNewThread { self.trackerLoop(t) } }

        while !isDone {
            lock.lock()
            while runningPeerThreads < maxPeers, let p = pending.popLast() {
                active.insert(p)
                runningPeerThreads += 1
                lastAttempt[p] = Date()
                Thread.detachNewThread { self.runPeer(p) }
            }
            lock.unlock()
            Thread.sleep(forTimeInterval: 0.3)
        }
        finishIfComplete()
        lock.lock()
        for s in sockets.values { s.shutdown() }
        lock.unlock()
    }

    private var isDone: Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped || doneCount == meta.pieceCount
    }

    private func finishIfComplete() {
        lock.lock(); defer { lock.unlock() }
        if doneCount == meta.pieceCount { state = .completed }
    }

    private func setState(_ s: TorrentState) {
        lock.lock(); defer { lock.unlock() }
        if !stopped { state = s }
    }

    private func fail(_ message: String) {
        lock.lock(); defer { lock.unlock() }
        state = .failed(message)
        stopped = true
        for s in sockets.values { s.shutdown() }
    }

    private func recheckExisting() {
        let n = meta.pieceCount
        for i in 0..<n {
            if isStopped { return }
            let data = storage.read(at: i * meta.pieceLength, length: meta.length(ofPiece: i))
            let ok = Insecure.SHA1.hash(data: Data(data)).elementsEqual(meta.expectedHash(ofPiece: i))
            lock.lock()
            if ok {
                have[i] = true
                doneCount += 1
                verifiedBytes += data.count
            }
            checkProgress = Double(i + 1) / Double(n)
            lock.unlock()
        }
    }

    private var isStopped: Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped
    }

    // MARK: Trackers

    private func trackerLoop(_ tracker: String) {
        var event = "started"
        var failures = 0
        while !isDone {
            lock.lock()
            let left = meta.totalLength - verifiedBytes
            let downloaded = receivedBytes
            lock.unlock()
            var wait = 60
            do {
                let r = try TrackerClient.announce(tracker: tracker, infoHash: meta.infoHash, peerID: peerID, port: listenPort,
                                                   downloaded: downloaded, left: left, event: event)
                addPeers(r.peers)
                event = ""
                failures = 0
                wait = r.peers.isEmpty ? 30 : max(30, min(r.interval, 300))
            } catch {
                failures += 1
                wait = min(30 * failures, 300)
            }
            lock.lock()
            if runningPeerThreads < 5 { wait = min(wait, 60) }
            lock.unlock()
            for _ in 0..<wait {
                if isDone { return }
                Thread.sleep(forTimeInterval: 1)
            }
        }
    }

    private func addPeers(_ peers: [PeerAddress]) {
        lock.lock(); defer { lock.unlock() }
        let now = Date()
        for p in peers.shuffled() {
            if active.contains(p) || pending.contains(p) { continue }
            if let t = lastAttempt[p], now.timeIntervalSince(t) < 120 { continue }
            pending.append(p)
        }
    }

    // MARK: Piece bookkeeping

    fileprivate func claimPiece(peerHas: [Bool]) -> Int? {
        lock.lock(); defer { lock.unlock() }
        let n = meta.pieceCount
        let start = Int.random(in: 0..<n)
        for i in 0..<n {
            let idx = (start + i) % n
            if !have[idx], claimCount[idx] == 0, peerHas[idx] { claimCount[idx] += 1; return idx }
        }
        // Nothing unclaimed is left: help finish pieces other peers are slowly fetching (endgame).
        for i in 0..<n {
            let idx = (start + i) % n
            if !have[idx], claimCount[idx] < 3, peerHas[idx] { claimCount[idx] += 1; return idx }
        }
        return nil
    }

    fileprivate func releasePiece(_ idx: Int) {
        lock.lock(); defer { lock.unlock() }
        claimCount[idx] = max(0, claimCount[idx] - 1)
    }

    fileprivate func addReceived(_ n: Int) {
        lock.lock(); defer { lock.unlock() }
        receivedBytes += n
    }

    /// Verifies and stores a finished piece. Returns false when the data was corrupt.
    fileprivate func completePiece(_ idx: Int, _ data: [UInt8]) -> Bool {
        guard Insecure.SHA1.hash(data: Data(data)).elementsEqual(meta.expectedHash(ofPiece: idx)) else {
            releasePiece(idx)
            return false
        }
        lock.lock()
        let already = have[idx]
        lock.unlock()
        if !already {
            do { try storage.write(data, at: idx * meta.pieceLength) } catch {
                fail(error.localizedDescription)
                return true
            }
        }
        lock.lock(); defer { lock.unlock() }
        claimCount[idx] = max(0, claimCount[idx] - 1)
        if !have[idx] {
            have[idx] = true
            doneCount += 1
            verifiedBytes += data.count
        }
        return true
    }

    // MARK: Peers

    private func runPeer(_ addr: PeerAddress) {
        defer {
            lock.lock()
            active.remove(addr)
            runningPeerThreads -= 1
            lock.unlock()
        }
        guard let sock = PeerSocket(host: addr.host, port: addr.port, connectTimeout: 6) else { return }
        lock.lock()
        if stopped { lock.unlock(); sock.close(); return }
        sockets[addr] = sock
        lock.unlock()
        defer {
            lock.lock()
            sockets[addr] = nil
            lock.unlock()
            sock.close()
        }
        let worker = PeerWorker(session: self, socket: sock)
        do { try worker.handshake(infoHash: meta.infoHash, peerID: peerID) } catch { return }
        lock.lock(); connectedPeers += 1; lock.unlock()
        defer { lock.lock(); connectedPeers -= 1; lock.unlock() }
        worker.run()
    }
}

// MARK: - Peer wire protocol

private struct PieceJob {
    static let blockSize = 16384
    let index: Int
    let length: Int
    var buffer: [UInt8]
    var requested: [Bool]
    var received: [Bool]
    var receivedCount = 0
    var outstanding = 0

    init(index: Int, length: Int) {
        self.index = index
        self.length = length
        let blocks = (length + PieceJob.blockSize - 1) / PieceJob.blockSize
        buffer = [UInt8](repeating: 0, count: length)
        requested = [Bool](repeating: false, count: blocks)
        received = requested
    }
}

private final class PeerWorker {
    private let session: TorrentSession
    private let sock: PeerSocket
    private var choked = true
    private var peerHas: [Bool]
    private var job: PieceJob?
    private var lastUseful = Date()
    private let pipeline = 16

    init(session: TorrentSession, socket: PeerSocket) {
        self.session = session
        sock = socket
        peerHas = [Bool](repeating: false, count: session.meta.pieceCount)
    }

    func handshake(infoHash: [UInt8], peerID: [UInt8]) throws {
        let proto = Array("BitTorrent protocol".utf8)
        try sock.write([UInt8(proto.count)] + proto + [UInt8](repeating: 0, count: 8) + infoHash + peerID)
        let reply = try sock.readExactly(68)
        guard reply[0] == 19, Array(reply[1..<20]) == proto, Array(reply[28..<48]) == infoHash else {
            throw PeerError.protocolViolation
        }
        try sock.write([0, 0, 0, 1, 2]) // interested
    }

    func run() {
        defer { if let j = job { session.releasePiece(j.index) } }
        do {
            while session.snapshot().state != .completed {
                if Date().timeIntervalSince(lastUseful) > 120 { return }
                if job != nil, !choked, Date().timeIntervalSince(lastUseful) > 45 { return }
                let header: [UInt8]
                do {
                    header = try sock.readExactly(4, idle: true)
                } catch PeerError.timeout {
                    try sock.write([0, 0, 0, 0]) // keep-alive
                    continue
                }
                let length = Int(header.u32(at: 0))
                if length == 0 { continue }
                guard length <= 4 << 20 else { return }
                let msg = try sock.readExactly(length)
                try handle(msg)
                try fill()
            }
        } catch {
            return
        }
    }

    private func handle(_ msg: [UInt8]) throws {
        switch msg[0] {
        case 0: // choke: the peer drops our outstanding requests
            choked = true
            if var j = job {
                j.requested = j.received
                j.outstanding = 0
                job = j
            }
        case 1:
            choked = false
            lastUseful = Date()
        case 4 where msg.count >= 5:
            let i = Int(msg.u32(at: 1))
            if i < peerHas.count { peerHas[i] = true }
        case 5:
            for i in 0..<peerHas.count where 1 + i / 8 < msg.count {
                if msg[1 + i / 8] & (0x80 >> UInt8(i % 8)) != 0 { peerHas[i] = true }
            }
        case 7 where msg.count > 9:
            try handleBlock(msg)
        default:
            break
        }
    }

    private func handleBlock(_ msg: [UInt8]) throws {
        guard var j = job else { return }
        let index = Int(msg.u32(at: 1))
        let begin = Int(msg.u32(at: 5))
        let size = msg.count - 9
        guard index == j.index, begin % PieceJob.blockSize == 0 else { return }
        let b = begin / PieceJob.blockSize
        guard b < j.received.count, !j.received[b], begin + size <= j.length,
              size == min(PieceJob.blockSize, j.length - begin) else { return }
        j.buffer.replaceSubrange(begin..<(begin + size), with: msg[9...])
        j.received[b] = true
        j.receivedCount += 1
        j.outstanding = max(0, j.outstanding - 1)
        lastUseful = Date()
        session.addReceived(size)
        if j.receivedCount == j.received.count {
            job = nil
            guard session.completePiece(j.index, j.buffer) else { throw PeerError.protocolViolation }
        } else {
            job = j
        }
    }

    /// Keeps the request pipeline full for the piece we're working on.
    private func fill() throws {
        if choked { return }
        if job == nil, let idx = session.claimPiece(peerHas: peerHas) {
            job = PieceJob(index: idx, length: session.meta.length(ofPiece: idx))
        }
        guard var j = job else { return }
        while j.outstanding < pipeline, let b = j.requested.firstIndex(of: false) {
            let begin = b * PieceJob.blockSize
            let size = min(PieceJob.blockSize, j.length - begin)
            var req: [UInt8] = [0, 0, 0, 13, 6]
            req.appendBE(UInt32(j.index))
            req.appendBE(UInt32(begin))
            req.appendBE(UInt32(size))
            try sock.write(req)
            j.requested[b] = true
            j.outstanding += 1
        }
        job = j
    }
}
