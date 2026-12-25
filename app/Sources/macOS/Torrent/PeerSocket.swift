import Foundation
import Darwin

enum PeerError: Error { case timeout, closed, protocolViolation }

/// Blocking IPv4 TCP socket used by one peer thread. `shutdown()` may be called from any thread to
/// unblock a pending read; `close()` is for the owning thread only.
final class PeerSocket: @unchecked Sendable {
    private var fd: Int32 = -1
    private let lock = NSLock()
    private var isClosed = false

    init?(host: String, port: UInt16, connectTimeout: TimeInterval) {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &res) == 0, let info = res else { return nil }
        defer { freeaddrinfo(res) }

        let s = socket(info.pointee.ai_family, info.pointee.ai_socktype, info.pointee.ai_protocol)
        guard s >= 0 else { return nil }
        var one: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))

        let flags = fcntl(s, F_GETFL)
        _ = fcntl(s, F_SETFL, flags | O_NONBLOCK)
        if connect(s, info.pointee.ai_addr, info.pointee.ai_addrlen) != 0 {
            guard errno == EINPROGRESS else { Darwin.close(s); return nil }
            var pfd = pollfd(fd: s, events: Int16(POLLOUT), revents: 0)
            guard poll(&pfd, 1, Int32(connectTimeout * 1000)) > 0 else { Darwin.close(s); return nil }
            var err: Int32 = 0
            var len = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(s, SOL_SOCKET, SO_ERROR, &err, &len)
            guard err == 0 else { Darwin.close(s); return nil }
        }
        _ = fcntl(s, F_SETFL, flags)
        var tv = timeval(tv_sec: 20, tv_usec: 0)
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        fd = s
    }

    /// Reads exactly `count` bytes. With `idle`, a timeout before the first byte throws `.timeout`
    /// (a quiet peer) instead of being treated as a stalled connection.
    func readExactly(_ count: Int, idle: Bool = false) throws -> [UInt8] {
        guard count > 0 else { return [] }
        var buf = [UInt8](repeating: 0, count: count)
        var got = 0
        var stalls = 0
        while got < count {
            let n = buf.withUnsafeMutableBytes { recv(fd, $0.baseAddress! + got, count - got, 0) }
            if n > 0 {
                got += n
                stalls = 0
            } else if n == 0 {
                throw PeerError.closed
            } else if errno == EINTR {
                continue
            } else if errno == EAGAIN || errno == EWOULDBLOCK {
                if idle && got == 0 { throw PeerError.timeout }
                stalls += 1
                if stalls > 3 { throw PeerError.closed }
            } else {
                throw PeerError.closed
            }
        }
        return buf
    }

    func write(_ bytes: [UInt8]) throws {
        var sent = 0
        while sent < bytes.count {
            let n = bytes.withUnsafeBytes { send(fd, $0.baseAddress! + sent, bytes.count - sent, 0) }
            if n > 0 { sent += n } else if n < 0, errno == EINTR { continue } else { throw PeerError.closed }
        }
    }

    func shutdown() {
        lock.lock(); defer { lock.unlock() }
        if !isClosed, fd >= 0 { Darwin.shutdown(fd, SHUT_RDWR) }
    }

    func close() {
        lock.lock(); defer { lock.unlock() }
        if !isClosed, fd >= 0 { isClosed = true; Darwin.close(fd) }
    }
}
