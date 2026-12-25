import AVFoundation
import Foundation
import Testing

struct YouTubeDownloaderTests {
    @Test("YouTube bağlantılarından video kimliği çıkar; başka adresler reddedilir")
    func videoIDs() {
        let id = "4c1VyL3BKMg"
        for link in ["https://www.youtube.com/watch?v=\(id)", "https://m.youtube.com/watch?list=PL1&v=\(id)&t=10s",
                     " https://youtu.be/\(id)?si=abc\n", "youtube.com/shorts/\(id)", "https://www.youtube.com/live/\(id)"] {
            #expect(YouTubeVideo.videoID(in: link) == id, "\(link)")
        }
        for link in ["", "https://www.youtube.com/@channel", "https://notyoutube.com/watch?v=\(id)", "magnet:?xt=urn:btih:abc",
                     "https://www.youtube.com/watch?v=--exec", "ftp://youtube.com/watch?v=\(id)", "/tmp/a.torrent"] {
            #expect(YouTubeVideo.videoID(in: link) == nil, "\(link)")
        }
    }

    @Test("Kanal bağlantıları video sekmesine çevrilir; video ve başka adresler kanal sayılmaz")
    func channelURLs() {
        let videos = "https://www.youtube.com/@proscalping-2720/videos"
        for link in [videos, "youtube.com/@proscalping-2720", " https://m.youtube.com/@proscalping-2720/featured?si=a\n"] {
            #expect(YouTubeVideo.channelURL(in: link) == videos, "\(link)")
        }
        #expect(YouTubeVideo.channelURL(in: "https://www.youtube.com/@a/shorts") == "https://www.youtube.com/@a/shorts")
        #expect(YouTubeVideo.channelURL(in: "https://www.youtube.com/channel/UC123") == "https://www.youtube.com/channel/UC123/videos")
        for link in ["", "https://www.youtube.com/", "https://www.youtube.com/channel", "https://www.youtube.com/watch?v=4c1VyL3BKMg",
                     "https://youtu.be/4c1VyL3BKMg", "https://notyoutube.com/@a", "magnet:?xt=urn:btih:abc"] {
            #expect(YouTubeVideo.channelURL(in: link) == nil, "\(link)")
        }
    }

    @Test("YouTube'un bağlantı engeli tek bir videonun hatasından ayrılıyor")
    func blocked() {
        #expect(YouTubeDownloader.isBlocked("Sign in to confirm you’re not a bot. This helps protect our community."))
        #expect(!YouTubeDownloader.isBlocked("Private video. Sign in if you've been granted access to this video"))
    }

    @Test("Kanal listesinin satırları okunuyor")
    func channelLines() {
        #expect(YouTubeDownloader.parseChannelVideo(#"GD-VIDEO|4c1VyL3BKMg|1980|"A | \u2705""#)
            == ChannelVideo(id: "4c1VyL3BKMg", title: "A | ✅", seconds: 1980))
        #expect(YouTubeDownloader.parseChannelVideo(#"GD-VIDEO|4c1VyL3BKMg|NA|"a""#)?.seconds == 0)
        #expect(YouTubeDownloader.parseChannelVideo("GD-VIDEO|4c1VyL3BKMg|NA|null") == nil)
    }

    @Test("yt-dlp çıktısı doğru okunuyor")
    func outputLines() {
        #expect(YouTubeDownloader.parse(#"GD-STREAM|1234|785.5|"Çay | test""#) == .stream(title: "Çay | test", bytes: 1234, seconds: 785.5))
        #expect(YouTubeDownloader.parse(#"GD-STREAM|NA|NA|"a""#) == .stream(title: "a", bytes: 0, seconds: 0))
        #expect(YouTubeDownloader.parse("GD-PROGRESS|10|20.5|NA") == .progress(received: 10, total: 20, speed: 0))
        #expect(YouTubeDownloader.parse("GD-PROGRESS|10|NA|3.5") == .progress(received: 10, total: nil, speed: 3.5))
        #expect(YouTubeDownloader.parse(#"GD-FILE|"/tmp/a|b.mp4""#) == .file("/tmp/a|b.mp4"))
        #expect(YouTubeDownloader.parse("ERROR: [youtube] 4c1VyL3BKMg: Video unavailable") == .failed("Video unavailable"))
        #expect(YouTubeDownloader.parse("[download] 100%") == nil)
    }

    @Test("Dosya adı güvenli ve 255 baytın altında")
    func fileNames() {
        #expect(YouTubeDownloader.fileName(for: "../a/b: c") == "-a-b- c")
        #expect(YouTubeDownloader.fileName(for: "...") == "YouTube")
        #expect(YouTubeDownloader.fileName(for: String(repeating: "🎬", count: 100)).utf8.count <= 230)
    }

    @Test("Sağlama dosyasından yalnızca tam ad eşleşir")
    func checksums() {
        let sums = "aaa  yt-dlp_macos.zip\nbbb  yt-dlp_macos\n"
        #expect(YouTubeTool.checksum(of: "yt-dlp_macos", in: sums) == "bbb")
        #expect(YouTubeTool.checksum(of: "yt-dlp", in: sums) == nil)
    }

    @Test("YouTube'un parçalı dosyası birleştirilince süresi iki katına çıkmaz")
    func mergeKeepsDuration() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appending(path: "v.mp4"), merged = root.appending(path: "merged.mp4")
        try #require(Data(base64Encoded: Self.oneSecondVideo, options: .ignoreUnknownCharacters)).write(to: source)
        try await YouTubeDownloader.merge([source], into: merged)
        #expect(abs(try await AVURLAsset(url: merged).load(.duration).seconds - 1) < 0.05)
    }

    /// Fragmented 1 s, 64×64 H.264 whose header also states the full duration, as YouTube's do.
    private static let oneSecondVideo = """
        AAAAHGZ0eXBpc281AAACAGlzbzVpc282bXA0MQAAAsltb292AAAAbG12aGQAAAAAAAAAAAAAAAAAAAPoAAAD6AABAAABAAAAAAAAAAAAAAAAAQAAAAAAAAAA
        AAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAAB8HRyYWsAAABcdGtoZAAAAAMAAAAAAAAAAAAAAAEAAAAA
        AAAD6AAAAAAAAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAQAAAAEAAAAAAAYxtZGlhAAAAIG1kaGQAAAAAAAAAAAAA
        AAAAACgAAAAoAFXEAAAAAAAtaGRscgAAAAAAAAAAdmlkZQAAAAAAAAAAAAAAAFZpZGVvSGFuZGxlcgAAAAE3bWluZgAAABR2bWhkAAAAAQAAAAAAAAAAAAAA
        JGRpbmYAAAAcZHJlZgAAAAAAAAABAAAADHVybCAAAAABAAAA93N0YmwAAACrc3RzZAAAAAAAAAABAAAAm2F2YzEAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAA
        QABAAEgAAABIAAAAAAAAAAEMTGF2YyBsaWJ4MjY0AAAAAAAAAAAAAAAAAAAAAAAAAAAY//8AAAA1YXZjQwFkAAr/4QAYZ2QACqyyCE2AiAAAAwAIAAADAFB4
        kTJAAQAGaOvDyyLA/fj4AAAAABBwYXNwAAAAAQAAAAEAAAAQc3R0cwAAAAAAAAAAAAAAEHN0c2MAAAAAAAAAAAAAABRzdHN6AAAAAAAAAAAAAAAAAAAAEHN0
        Y28AAAAAAAAAAAAAAChtdmV4AAAAIHRyZXgAAAAAAAAAAQAAAAEAAAAAAAAAAAAAAAAAAAA9dWR0YQAAADVtZXRhAAAAAAAAACFoZGxyAAAAAAAAAABtZGly
        YXBwbAAAAAAAAAAAAAAAAAhpbHN0AAAAfG1vb2YAAAAQbWZoZAAAAAAAAAABAAAAZHRyYWYAAAAcdGZoZAACADgAAAABAAAIAAAAAp4BAQAAAAAAFHRmZHQB
        AAAAAAAAAAAAAAAAAAAsdHJ1bgAAAgUAAAAFAAAAhAIAAAAAAAKeAAAADgAAABEAAAASAAAAEgAAAultZGF0AAACcAYF//9s3EXpvebZSLeWLNgg2SPu73gy
        NjQgLSBjb3JlIDE2NSByMzIyMiBiMzU2MDVhIC0gSC4yNjQvTVBFRy00IEFWQyBjb2RlYyAtIENvcHlsZWZ0IDIwMDMtMjAyNSAtIGh0dHA6Ly93d3cudmlk
        ZW9sYW4ub3JnL3gyNjQuaHRtbCAtIG9wdGlvbnM6IGNhYmFjPTEgcmVmPTMgZGVibG9jaz0xOjA6MCBhbmFseXNlPTB4MzoweDExMyBtZT1oZXggc3VibWU9
        NyBwc3k9MSBwc3lfcmQ9MS4wMDowLjAwIG1peGVkX3JlZj0xIG1lX3JhbmdlPTE2IGNocm9tYV9tZT0xIHRyZWxsaXM9MSA4eDhkY3Q9MSBjcW09MCBkZWFk
        em9uZT0yMSwxMSBmYXN0X3Bza2lwPTEgY2hyb21hX3FwX29mZnNldD0tMiB0aHJlYWRzPTIgbG9va2FoZWFkX3RocmVhZHM9MSBzbGljZWRfdGhyZWFkcz0w
        IG5yPTAgZGVjaW1hdGU9MSBpbnRlcmxhY2VkPTAgYmx1cmF5X2NvbXBhdD0wIGNvbnN0cmFpbmVkX2ludHJhPTAgYmZyYW1lcz0wIHdlaWdodHA9MiBrZXlp
        bnQ9MjUwIGtleWludF9taW49NSBzY2VuZWN1dD00MCBpbnRyYV9yZWZyZXNoPTAgcmNfbG9va2FoZWFkPTQwIHJjPWNyZiBtYnRyZWU9MSBjcmY9MjMuMCBx
        Y29tcD0wLjYwIHFwbWluPTAgcXBtYXg9NjkgcXBzdGVwPTQgaXBfcmF0aW89MS40MCBhcT0xOjEuMDAAgAAAACZliIQEf/7n4/wKaysRxL9NUCjN6bXcqLo1
        x7YozakvH3bhD2xGfwAAAApBmjsQR//+tSvvAAAADUGaTwhkymEEf/61K+8AAAAOQZpyeEPJlMCCH/6qV94AAAAOQZqSeEPJlMCH//6pnTUAAABDbWZyYQAA
        ACt0ZnJhAQAAAAAAAAEAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAuUBAQEAAAAQbWZybwAAAAAAAABD
        """

    @Test("Aracın hata mesajı kullanıcıya ulaşır, iptal süreci durdurur")
    func failureAndCancel() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func tool(_ name: String, _ script: String) throws -> URL {
            let url = root.appending(path: name)
            try Data("#!/bin/sh\n\(script)\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            return url
        }
        let video = YouTubeVideo(videoID: "4c1VyL3BKMg", height: 720)

        let failing = try tool("fail", "echo 'ERROR: [youtube] 4c1VyL3BKMg: Private video' >&2; exit 1")
        await #expect { try await YouTubeDownloader.run(video, tool: failing, workDir: root, saveDir: root) { _ in } }
            throws: { $0.localizedDescription == "Private video" }

        let slow = try tool("slow", "exec sleep 30")
        let started = Date()
        let run = Task { try await YouTubeDownloader.run(video, tool: slow, workDir: root, saveDir: root) { _ in } }
        try await Task.sleep(for: .milliseconds(300))
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        #expect(Date().timeIntervalSince(started) < 10)
    }
}
