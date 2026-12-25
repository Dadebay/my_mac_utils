import AVFoundation
import CryptoKit
import Foundation
import GlassDoKit
import Synchronization

/// A YouTube video and the resolution picked for it.
struct YouTubeVideo: Codable, Equatable, Sendable {
    let videoID: String
    let height: Int

    // shortcut: H.264 only, which YouTube serves up to 1080p; 1440p/4K needs VP9/AV1 and a player that supports them.
    static let heights = [360, 480, 720, 1080]

    var key: String { "yt-\(videoID)-\(height)" }
    var pageURL: String { "https://www.youtube.com/watch?v=\(videoID)" }

    /// The video ID in a watch, youtu.be, shorts, live or embed link; nil for anything else.
    static func videoID(in raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: text.contains("://") ? text : "https://\(text)"),
              comps.scheme?.lowercased() == "https" || comps.scheme?.lowercased() == "http",
              let host = comps.host?.lowercased() else { return nil }
        let path = comps.path.split(separator: "/").map(String.init)
        let id: String?
        if host == "youtu.be" || host == "www.youtu.be" {
            id = path.first
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            if path == ["watch"] {
                id = comps.queryItems?.first { $0.name == "v" }?.value
            } else if path.count >= 2, ["shorts", "live", "embed"].contains(path[0]) {
                id = path[1]
            } else {
                id = nil
            }
        } else {
            id = nil
        }
        guard let id, id.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil else { return nil }
        return id
    }

    /// The page listing a channel's videos, for a link to any part of the channel; nil for anything else.
    /// A link to the Shorts or Live tab lists that tab instead.
    static func channelURL(in raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: text.contains("://") ? text : "https://\(text)"),
              comps.scheme?.lowercased() == "https" || comps.scheme?.lowercased() == "http",
              let host = comps.host?.lowercased(), host == "youtube.com" || host.hasSuffix(".youtube.com") else { return nil }
        let path = comps.path.split(separator: "/").map(String.init)
        guard let first = path.first else { return nil }
        let length = first.hasPrefix("@") && first.count > 1 ? 1 : ["channel", "c", "user"].contains(first) ? 2 : 0
        guard length > 0, path.count >= length else { return nil }
        let tab = path.dropFirst(length).first.flatMap { ["shorts", "streams"].contains($0) ? $0 : nil } ?? "videos"
        var page = URLComponents()
        page.scheme = "https"
        page.host = "www.youtube.com"
        page.path = "/" + (path.prefix(length) + [tab]).joined(separator: "/")
        return page.string
    }
}

/// One entry in a channel's video list.
struct ChannelVideo: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    /// 0 when unknown.
    let seconds: Double
}

struct YouTubeError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Downloads one video with yt-dlp, then joins its video and audio streams without re-encoding.
enum YouTubeDownloader {
    enum Event: Equatable, Sendable {
        /// The next stream is starting; `bytes` and `seconds` are 0 when unknown.
        case stream(title: String, bytes: Int, seconds: Double)
        case progress(received: Int, total: Int?, speed: Double)
        case file(String)
        case failed(String)
        case merging
    }

    static func workDir(for video: YouTubeVideo) -> URL {
        URL.applicationSupportDirectory.appending(path: "GlassDo/YouTube/\(video.key)", directoryHint: .isDirectory)
    }

    /// Returns the finished .mp4. Partial files stay in `workDir`, so running it again resumes.
    static func run(_ video: YouTubeVideo, tool: URL, workDir: URL, saveDir: URL,
                    onEvent: @escaping @Sendable (Event) -> Void) async throws -> URL {
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

        var title = video.videoID
        var files: [URL] = []
        var failure: String?
        let status = try await launch(tool, arguments(for: video, workDir: workDir)) { line in
            guard let event = parse(line) else { return }
            switch event {
            case .stream(let name, _, _): title = name
            case .file(let path): files.append(URL(fileURLWithPath: path))
            case .failed(let message): failure = message
            default: break
            }
            onEvent(event)
        }
        guard status == 0, !files.isEmpty else {
            throw YouTubeError(failure ?? L10n.s("Video indirilemedi.", "Couldn't download the video.", "Не удалось скачать видео."))
        }

        onEvent(.merging)
        let merged = workDir.appending(path: "merged.mp4")
        try? FileManager.default.removeItem(at: merged)
        try await merge(files, into: merged)
        try _Concurrency.Task.checkCancellation()
        let destination = freeURL(named: fileName(for: title), in: saveDir)
        try FileManager.default.moveItem(at: merged, to: destination)
        try? FileManager.default.removeItem(at: workDir)
        return destination
    }

    /// Every video on a channel page from `YouTubeVideo.channelURL(in:)`, newest first.
    static func list(channel: String, tool: URL) async throws -> [ChannelVideo] {
        var videos: [ChannelVideo] = []
        var failure: String?
        let status = try await launch(tool, [
            "--ignore-config", "--no-warnings", "--flat-playlist",
        ] + cookieArguments + [
            "--print", "GD-VIDEO|%(id)s|%(duration)s|%(title)j", "--", channel,
        ]) { line in
            if let video = parseChannelVideo(line) {
                videos.append(video)
            } else if case .failed(let message) = parse(line) {
                failure = message
            }
        }
        guard status == 0, !videos.isEmpty else {
            throw YouTubeError(failure ?? L10n.s("Bu kanalda video bulunamadı.", "No videos found on this channel.",
                                                 "На этом канале нет видео."))
        }
        return videos
    }

    /// YouTube refuses the whole connection for a while, not just this video.
    static func isBlocked(_ message: String) -> Bool {
        message.contains("not a bot") || message.contains("HTTP Error 429")
    }

    /// A dropped connection, or YouTube briefly serving a page without the usual formats: trying again usually works.
    static func isTemporary(_ message: String) -> Bool {
        ["Unable to download API page", "HTTPSConnection", "timed out", "Connection reset", "Requested format is not available"]
            .contains { message.contains($0) }
    }

    static func parseChannelVideo(_ line: String) -> ChannelVideo? {
        let parts = line.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4, parts[0] == "GD-VIDEO", let title = jsonString(parts[3]) else { return nil }
        return ChannelVideo(id: parts[1], title: title, seconds: Double(parts[2]) ?? 0)
    }

    /// Runs yt-dlp, passing on each line it prints, and returns its exit status. Cancelling stops it.
    private static func launch(_ tool: URL, _ arguments: [String], onLine: (String) -> Void) async throws -> Int32 {
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        // Apps get a bare PATH; yt-dlp finds more formats when it can see an installed deno or node.
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output

        try _Concurrency.Task.checkCancellation()
        try process.run()
        try await withTaskCancellationHandler {
            for try await line in output.fileHandleForReading.bytes.lines { onLine(line) }
        } onCancel: {
            process.terminate()
        }
        process.waitUntilExit()
        try _Concurrency.Task.checkCancellation()
        return process.terminationStatus
    }

    /// YouTube asks anonymous connections to prove they're not a bot; the user's Chrome sign-in passes that check.
    /// Each Chrome profile is a separate account: when YouTube blocks one, `switchProfile()` moves to the next.
    static let chrome = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/Google/Chrome", directoryHint: .isDirectory)

    /// Chrome's profile folders ("Default", "Profile 1", …); empty when Chrome isn't installed or the app is sandboxed.
    static func chromeProfiles() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: chrome.path)) ?? []
        return names.filter { $0 == "Default" || $0.hasPrefix("Profile ") }.sorted {
            ($0 == "Default" ? 0 : Int($0.dropFirst(8)) ?? .max) < ($1 == "Default" ? 0 : Int($1.dropFirst(8)) ?? .max)
        }
    }

    /// Which profile is in use, and how many blocks in a row since the last finished video.
    private static let profile = Mutex((index: 0, blocks: 0))

    /// Reading Chrome's cookies asks for the keychain password, so the first run saves them here and later
    /// runs read the file. Deleted when YouTube blocks that account, so its next turn takes fresh ones.
    static func cookieFile(for name: String) -> URL {
        URL.applicationSupportDirectory.appending(path: "GlassDo/YouTube/cookies-\(name.replacing(" ", with: "-")).txt")
    }

    static var cookieArguments: [String] {
        let profiles = chromeProfiles()
        guard !profiles.isEmpty else { return [] }
        let name = profiles[profile.withLock { $0.index } % profiles.count]
        let file = cookieFile(for: name)
        if FileManager.default.fileExists(atPath: file.path) { return ["--cookies", file.path] }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return ["--cookies-from-browser", "chrome:\(name)", "--cookies", file.path]
    }

    /// Call when YouTube blocks the connection. Moves to the next Chrome profile and returns true to retry now;
    /// false once every profile was blocked in a row, so the queue should wait.
    static func switchProfile() -> Bool {
        let profiles = chromeProfiles()
        guard !profiles.isEmpty else { return false }
        return profile.withLock { p in
            try? FileManager.default.removeItem(at: cookieFile(for: profiles[p.index % profiles.count]))
            p.index = (p.index + 1) % profiles.count
            p.blocks += 1
            if p.blocks < profiles.count { return true }
            p.blocks = 0
            return false
        }
    }

    static func videoFinished() { profile.withLock { $0.blocks = 0 } }

    static func arguments(for video: YouTubeVideo, workDir: URL) -> [String] {
        cookieArguments + ["--ignore-config", "--no-playlist", "--no-warnings", "--js-runtimes", "node",
         "-f", "bv[vcodec^=avc1][ext=mp4][protocol^=http]/b[ext=mp4],ba[ext=m4a][protocol^=http]",
         // `res` is the smaller side, so vertical Shorts get the resolution people expect.
         "-S", "res:\(video.height)",
         "--fixup", "never",
         "-P", workDir.path, "-o", "%(format_id)s.%(ext)s",
         "--progress", "--newline", "--progress-delta", "0.5",
         // `j` prints ASCII JSON, so titles and paths survive whatever encoding the process picks.
         "--print", "before_dl:GD-STREAM|%(filesize,filesize_approx)s|%(duration)s|%(title)j",
         "--print", "after_move:GD-FILE|%(filepath)j",
         "--progress-template",
         "download:GD-PROGRESS|%(progress.downloaded_bytes)s|%(progress.total_bytes,progress.total_bytes_estimate)s|%(progress.speed)s",
         "--", video.pageURL]
    }

    static func parse(_ line: String) -> Event? {
        if line.hasPrefix("ERROR: ") {
            // "ERROR: [youtube] <id>: reason" → "reason"
            return .failed(String(line.dropFirst(7).trimmingPrefix(/\[[^\]]+\] (?:[A-Za-z0-9_-]{11}: )?/)))
        }
        let parts = line.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        switch parts[0] {
        case "GD-STREAM":
            guard parts.count == 4, let title = jsonString(parts[3]) else { return nil }
            return .stream(title: title, bytes: Double(parts[1]).map { Int($0) } ?? 0, seconds: Double(parts[2]) ?? 0)
        case "GD-PROGRESS":
            guard parts.count == 4, let received = Double(parts[1]) else { return nil }
            return .progress(received: Int(received), total: Double(parts[2]).map { Int($0) }, speed: Double(parts[3]) ?? 0)
        case "GD-FILE":
            return jsonString(String(line.dropFirst("GD-FILE|".count))).map(Event.file)
        default:
            return nil
        }
    }

    private static func jsonString(_ text: String) -> String? {
        try? JSONDecoder().decode(String.self, from: Data(text.utf8))
    }

    static func fileName(for title: String) -> String {
        var name = title
            .components(separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters)).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespaces))
        // File names are limited to 255 bytes; leave room for " 2" and ".mp4".
        while name.utf8.count > 230 { name.removeLast() }
        return name.isEmpty ? "YouTube" : name
    }

    private static func freeURL(named name: String, in folder: URL) -> URL {
        var url = folder.appending(path: "\(name).mp4")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appending(path: "\(name) \(n).mp4")
            n += 1
        }
        return url
    }

    /// Puts the streams in `files` into one .mp4, copying the samples as they are.
    static func merge(_ files: [URL], into destination: URL) async throws {
        let movie = AVMutableComposition()
        for type in [AVMediaType.video, .audio] {
            // The separate audio stream comes last and is better than one muxed with the video.
            for file in type == .video ? files : files.reversed() {
                let asset = AVURLAsset(url: file)
                guard let source = try await asset.loadTracks(withMediaType: type).first,
                      let track = movie.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)
                else { continue }
                var (range, transform) = try await source.load(.timeRange, .preferredTransform)
                // YouTube's fragmented files state their length up front and AVFoundation adds the fragments
                // to it, doubling the duration. The last sample marks the real end.
                if let last = source.makeSampleCursor(presentationTimeStamp: .positiveInfinity) {
                    let end = min(range.end, last.presentationTimeStamp + last.currentSampleDuration)
                    if end > range.start { range = CMTimeRange(start: range.start, end: end) }
                }
                try track.insertTimeRange(range, of: source, at: .zero)
                if type == .video { track.preferredTransform = transform }
                break
            }
        }
        guard !movie.tracks(withMediaType: .video).isEmpty,
              let export = AVAssetExportSession(asset: movie, presetName: AVAssetExportPresetPassthrough) else {
            throw YouTubeError(L10n.s("Bu video için uygun bir biçim bulunamadı.", "No usable format found for this video.",
                                      "Для этого видео нет подходящего формата."))
        }
        try await export.export(to: destination, as: .mp4)
    }
}

/// Keeps a current copy of yt-dlp. It isn't bundled: YouTube changes often and an old copy stops working.
actor YouTubeTool {
    static let shared = YouTubeTool()

    private static let release = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/latest/download")!
    private static let asset = "yt-dlp_macos"
    private static let maxAge: TimeInterval = 3 * 24 * 60 * 60

    /// Set while yt-dlp itself is downloading, so the list can show why a first video waits.
    static let download = Mutex<URLSessionTask?>(nil)

    private final class DownloadWatcher: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            YouTubeTool.download.withLock { $0 = task }
        }
    }

    private let binary = URL.applicationSupportDirectory.appending(path: "GlassDo/bin/yt-dlp")
    private var pending: _Concurrency.Task<URL, Error>?

    func path() async throws -> URL {
        if let pending { return try await pending.value }
        let task = _Concurrency.Task { try await self.refresh() }
        pending = task
        defer { pending = nil }
        return try await task.value
    }

    private func refresh() async throws -> URL {
        let files = FileManager.default
        let checked = (try? files.attributesOfItem(atPath: binary.path))?[.modificationDate] as? Date
        if let checked, Date().timeIntervalSince(checked) < Self.maxAge { return binary }
        do {
            let (sums, _) = try await URLSession.shared.data(from: Self.release.appending(path: "SHA2-256SUMS"))
            guard let expected = Self.checksum(of: Self.asset, in: String(decoding: sums, as: UTF8.self)) else {
                throw URLError(.cannotParseResponse)
            }
            if checked == nil || (try? Self.sha256(binary)) != expected {
                try files.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
                let staged = binary.appendingPathExtension("new")
                defer { Self.download.withLock { $0 = nil } }
                let (downloaded, _) = try await URLSession.shared.download(
                    from: Self.release.appending(path: Self.asset), delegate: DownloadWatcher())
                defer { try? files.removeItem(at: downloaded) }
                guard try Self.sha256(downloaded) == expected else { throw URLError(.cannotDecodeContentData) }
                try? files.removeItem(at: staged)
                try files.moveItem(at: downloaded, to: staged)
                try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staged.path)
                // rename() swaps the file in one step, so a running download keeps its old copy.
                guard rename(staged.path, binary.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
            }
            try files.setAttributes([.modificationDate: Date()], ofItemAtPath: binary.path)
        } catch where checked != nil {
            return binary // Offline or GitHub unreachable: the copy we have may still work.
        } catch {
            throw YouTubeError(L10n.s("YouTube indirme aracı (yt-dlp) GitHub'dan alınamadı: ",
                                      "Couldn't get the YouTube download tool (yt-dlp) from GitHub: ",
                                      "Не удалось получить yt-dlp с GitHub: ") + error.localizedDescription)
        }
        return binary
    }

    /// The hash listed for `name` in a `<hash>  <name>` checksum file.
    static func checksum(of name: String, in sums: String) -> String? {
        for line in sums.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ")
            if fields.count == 2, fields[1] == name { return String(fields[0]) }
        }
        return nil
    }

    private static func sha256(_ file: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
    }
}
