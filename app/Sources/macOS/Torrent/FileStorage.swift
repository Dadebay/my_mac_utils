import Foundation
import Darwin

/// Maps the torrent's contiguous byte space onto the files on disk (pread/pwrite, thread-safe).
final class FileStorage: @unchecked Sendable {
    private struct Entry { let fd: Int32; let offset: Int; let length: Int }
    private var entries: [Entry] = []
    /// True when files with the right size were already on disk, so pieces should be re-verified.
    let existedBefore: Bool

    init(meta: TorrentMeta, baseDir: URL) throws {
        var existed = false
        for f in meta.files {
            var url = baseDir
            for c in f.components { url.append(path: c) }
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            } catch {
                throw TorrentError.io("Klasör oluşturulamadı: \(error.localizedDescription)")
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? nil
            if size == f.length, f.length > 0 { existed = true }
            let fd = open(url.path, O_RDWR | O_CREAT, 0o644)
            guard fd >= 0 else {
                for e in entries { Darwin.close(e.fd) }
                throw TorrentError.io("Dosya açılamadı: \(url.lastPathComponent) (\(String(cString: strerror(errno))))")
            }
            if size != f.length { ftruncate(fd, off_t(f.length)) }
            entries.append(Entry(fd: fd, offset: f.offset, length: f.length))
        }
        existedBefore = existed
    }

    deinit { for e in entries { Darwin.close(e.fd) } }

    func write(_ bytes: [UInt8], at offset: Int) throws {
        var done = 0
        while done < bytes.count {
            let pos = offset + done
            guard let e = entries.first(where: { pos >= $0.offset && pos < $0.offset + $0.length }) else {
                throw TorrentError.io("Geçersiz yazma konumu")
            }
            let n = min(bytes.count - done, e.offset + e.length - pos)
            let written = bytes.withUnsafeBytes { pwrite(e.fd, $0.baseAddress! + done, n, off_t(pos - e.offset)) }
            guard written > 0 else { throw TorrentError.io("Diske yazılamadı (\(String(cString: strerror(errno))))") }
            done += written
        }
    }

    func read(at offset: Int, length: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: length)
        var done = 0
        while done < length {
            let pos = offset + done
            guard let e = entries.first(where: { pos >= $0.offset && pos < $0.offset + $0.length }) else { break }
            let n = min(length - done, e.offset + e.length - pos)
            let got = out.withUnsafeMutableBytes { pread(e.fd, $0.baseAddress! + done, n, off_t(pos - e.offset)) }
            if got <= 0 { break }
            done += got
        }
        return out
    }
}
