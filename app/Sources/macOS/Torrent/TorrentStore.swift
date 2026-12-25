import AppKit
import GlassDoKit
import SwiftUI
import UniformTypeIdentifiers

/// One download in the list: a torrent or a YouTube video. The torrent engine runs on background
/// threads and `tick()` copies its numbers here; a video reports through `handle(_:)`.
@MainActor
@Observable
final class TorrentItem: Identifiable {
    nonisolated let id: String
    private(set) var meta: TorrentMeta?
    let magnet: MagnetLink?
    let video: YouTubeVideo?
    /// The finished video file.
    private(set) var videoFile: URL?
    let saveDir: URL
    var title: String
    var state: TorrentState
    var progress = 0.0
    var speed = 0.0
    var peers = 0
    var verifiedBytes = 0
    var isPaused: Bool
    /// Bytes of yt-dlp received and expected, while this video waits for it.
    private(set) var tool: ByteCount?
    struct ByteCount: Equatable { var received: Int, total: Int }

    private var session: TorrentSession?
    private var fetcher: MetadataFetcher?
    private var videoTask: _Concurrency.Task<Void, Never>?
    /// Bytes in the streams of this video that are already done, and in the current one.
    private var finishedStreams = 0
    private var currentStream = 0
    /// Estimated size of the audio that follows the video.
    private var audioEstimate = 0
    private var lastReceived = 0
    private var lastTick = Date()
    /// Called once a magnet's metadata arrives or a video finishes, so the store can save it.
    var onResolved: ((TorrentItem) -> Void)?
    /// Called when YouTube refuses this connection, so the store can hold the queue.
    var onBlocked: (() -> Void)?
    /// Times this video was queued again after a temporary failure.
    private var retries = 0

    init(meta: TorrentMeta, saveDir: URL, paused: Bool) {
        id = meta.infoHashHex
        self.meta = meta
        magnet = nil
        video = nil
        self.saveDir = saveDir
        title = meta.name
        isPaused = paused
        state = paused ? .paused : .checking
    }

    init(magnet: MagnetLink, saveDir: URL, paused: Bool) {
        id = magnet.infoHashHex
        meta = nil
        self.magnet = magnet
        video = nil
        self.saveDir = saveDir
        title = magnet.name ?? magnet.infoHashHex
        isPaused = paused
        state = paused ? .paused : .resolving
    }

    /// `file` is set when the video was already downloaded.
    init(video: YouTubeVideo, title: String?, file: URL?, saveDir: URL, paused: Bool) {
        id = video.key
        meta = nil
        magnet = nil
        self.video = video
        videoFile = file
        self.saveDir = saveDir
        self.title = title ?? video.pageURL
        isPaused = paused
        state = file != nil ? .completed : paused ? .paused : .resolving
        progress = file != nil ? 1 : 0
        if let file { verifiedBytes = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
    }

    var totalBytes: Int {
        if let meta { return meta.totalLength }
        return videoFile != nil ? verifiedBytes : finishedStreams + currentStream + audioEstimate
    }
    var isActive: Bool { session != nil || fetcher != nil || videoTask != nil || state == .queued }
    var isRunningVideo: Bool { videoTask != nil }

    var filePath: URL? {
        if let videoFile { return videoFile }
        guard let first = meta?.files.first else { return nil }
        return saveDir.appending(path: first.components[0])
    }

    var eta: TimeInterval? {
        guard speed > 1, state == .downloading else { return nil }
        return Double(totalBytes - verifiedBytes) / speed
    }

    func start() {
        isPaused = false
        if video != nil {
            // The store starts it once fewer videos are running.
            if videoTask == nil, videoFile == nil { state = .queued; retries = 0 }
            return
        }
        guard meta != nil else { resolveMetadata(); return }
        do {
            let s = try TorrentSession(meta: meta!, saveDir: saveDir)
            session = s
            lastReceived = 0
            lastTick = Date()
            state = .checking
            s.start()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func startQueuedVideo() {
        guard let video, state == .queued else { return }
        state = .resolving
        finishedStreams = 0
        currentStream = 0
        audioEstimate = 0
        let saveDir = saveDir
        videoTask = _Concurrency.Task { [weak self] in
            // The stream keeps events in order; they arrive on a background thread.
            let (events, feed) = AsyncStream.makeStream(of: YouTubeDownloader.Event.self)
            let reader = _Concurrency.Task { [weak self] in
                for await event in events where !_Concurrency.Task.isCancelled { self?.handle(event) }
            }
            let result: Result<URL, Error>
            do {
                let tool = try await YouTubeTool.shared.path()
                result = .success(try await YouTubeDownloader.run(
                    video, tool: tool, workDir: YouTubeDownloader.workDir(for: video), saveDir: saveDir
                ) { feed.yield($0) })
            } catch {
                result = .failure(error)
            }
            feed.finish()
            if _Concurrency.Task.isCancelled { reader.cancel() }
            await reader.value
            // Paused or removed meanwhile: `pause()` already set the state.
            if case .failure = result, _Concurrency.Task.isCancelled { return }
            self?.finishVideo(result)
        }
    }

    private func handle(_ event: YouTubeDownloader.Event) {
        guard videoTask != nil else { return }
        switch event {
        case .stream(let name, let bytes, let seconds):
            title = name
            // YouTube's AAC is about 129 kbit/s; the real size replaces this when the audio starts.
            audioEstimate = finishedStreams + currentStream == 0 ? Int(seconds * 16_200) : 0
            finishedStreams += currentStream
            currentStream = bytes
            state = .downloading
        case .progress(let received, let total, let speed):
            if let total { currentStream = total }
            self.speed = speed
            verifiedBytes = finishedStreams + received
            // The audio size is an estimate until it starts, so keep the bar from moving back.
            progress = min(0.99, max(progress, Double(verifiedBytes) / Double(max(totalBytes, 1))))
        case .merging:
            speed = 0
            state = .checking
        case .file, .failed:
            break
        }
    }

    private func finishVideo(_ result: Result<URL, Error>) {
        videoTask = nil
        speed = 0
        switch result {
        case .success(let file):
            videoFile = file
            verifiedBytes = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? totalBytes
            progress = 1
            isPaused = false
            state = .completed
            YouTubeDownloader.videoFinished()
            onResolved?(self)
        case .failure(let error) where YouTubeDownloader.isBlocked(error.localizedDescription):
            state = .queued
            onBlocked?()
        case .failure(let error) where YouTubeDownloader.isTemporary(error.localizedDescription) && retries < 3:
            retries += 1
            state = .queued
        case .failure(let error):
            state = .failed(error.localizedDescription)
        }
    }

    /// Stops a video and deletes its partial files once yt-dlp has exited.
    func discardPartialVideo() {
        guard let video else { return }
        let running = videoTask
        pause()
        _Concurrency.Task {
            await running?.value
            try? FileManager.default.removeItem(at: YouTubeDownloader.workDir(for: video))
        }
    }

    private func resolveMetadata() {
        guard let magnet else { return }
        state = .resolving
        let f = MetadataFetcher(magnet: magnet)
        fetcher = f
        f.start { [weak self] result in
            _Concurrency.Task { @MainActor in
                guard let self, self.fetcher === f else { return }
                self.fetcher = nil
                switch result {
                case .success(let info):
                    do {
                        let m = try TorrentMeta.fromInfo(info, trackers: magnet.trackers)
                        self.meta = m
                        self.title = m.name
                        self.onResolved?(self)
                        self.start()
                    } catch {
                        self.state = .failed(error.localizedDescription)
                    }
                case .failure(let error):
                    self.state = .failed(error.localizedDescription)
                }
            }
        }
    }

    func pause() {
        session?.stop()
        session = nil
        fetcher?.cancel()
        fetcher = nil
        videoTask?.cancel()
        videoTask = nil
        isPaused = true
        state = .paused
        speed = 0
        peers = 0
    }

    func tick() {
        if video != nil {
            let now: ByteCount? = state != .resolving ? nil : YouTubeTool.download.withLock { task in
                guard let task, task.countOfBytesExpectedToReceive > 0 else { return nil }
                return ByteCount(received: Int(task.countOfBytesReceived), total: Int(task.countOfBytesExpectedToReceive))
            }
            if tool != now { tool = now }
            return
        }
        guard let s = session else { return }
        let snap = s.snapshot()
        let now = Date()
        let dt = now.timeIntervalSince(lastTick)
        if dt > 0 {
            let instant = Double(snap.receivedBytes - lastReceived) / dt
            speed = speed == 0 ? instant : speed * 0.6 + instant * 0.4
            lastReceived = snap.receivedBytes
            lastTick = now
        }
        state = snap.state
        peers = snap.peers
        verifiedBytes = snap.verifiedBytes
        progress = snap.state == .checking ? snap.checkProgress : Double(snap.verifiedBytes) / Double(max(totalBytes, 1))
        switch snap.state {
        case .completed:
            progress = 1
            speed = 0
            peers = 0
            session = nil
        case .failed:
            speed = 0
            peers = 0
            session = nil
        default: break
        }
    }
}

/// All downloads, shared by the sidebar page and the edge-panel widget.
@MainActor
@Observable
final class TorrentStore {
    static let shared = TorrentStore()

    var items: [TorrentItem] = []
    /// Shown as a one-line message under the link field (errors and "already added").
    var message: String?
    var isFetchingLink = false
    /// Videos of the channel link that was added, waiting for the user to pick from them.
    private(set) var channelVideos: [ChannelVideo] = []
    var selectedVideos: Set<String> = []
    var saveDir: URL {
        didSet { UserDefaults.standard.set(saveDir.path, forKey: Keys.saveDir) }
    }

    /// Resolution for the next YouTube video.
    var videoHeight = UserDefaults.standard.object(forKey: Keys.videoHeight) as? Int ?? 1080 {
        didSet { UserDefaults.standard.set(videoHeight, forKey: Keys.videoHeight) }
    }

    private enum Keys {
        static let videoHeight = "youtube.height"
        static let saveDir = "torrents.saveDir"
        static let saved = "torrents.saved.v1"
    }

    private struct Saved: Codable {
        var file: String?
        var magnet: String?
        var video: YouTubeVideo?
        var videoTitle: String?
        var videoFile: String?
        var saveDir: String
        var paused: Bool
    }

    private var timer: Timer?

    private init() {
        if let p = UserDefaults.standard.string(forKey: Keys.saveDir) {
            saveDir = URL(fileURLWithPath: p)
        } else {
            saveDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory())
        }
        restore()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.items.forEach { $0.tick() }
                self?.startQueuedVideos()
            }
        }
    }

    /// Set while YouTube refuses this connection: when the queue tries again.
    private(set) var heldUntil: Date?
    private var nextVideoStart = Date.distantPast

    /// Videos run one at a time from the top of the list, with a pause between them: YouTube blocks
    /// connections that ask for many videos quickly.
    private func startQueuedVideos() {
        let now = Date()
        guard !items.contains(where: \.isRunningVideo) else {
            nextVideoStart = now + 10
            return
        }
        guard now >= max(nextVideoStart, heldUntil ?? .distantPast),
              let next = items.first(where: { $0.state == .queued }) else { return }
        heldUntil = nil
        next.startQueuedVideo()
    }

    func isHeld(_ item: TorrentItem) -> Bool { heldUntil != nil && item.state == .queued }

    var activeCount: Int {
        items.filter { $0.state != .completed && $0.state != .paused && !isFailed($0.state) }.count
    }

    private func isFailed(_ s: TorrentState) -> Bool { if case .failed = s { true } else { false } }

    // MARK: Adding

    /// Accepts a magnet link, a YouTube video or channel link, a link to a .torrent file, or a path to one.
    func add(link raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        message = nil
        guard !text.isEmpty else { return }
        if text.lowercased().hasPrefix("magnet:") {
            guard let magnet = MagnetLink.parse(text) else {
                message = L10n.s("Magnet bağlantısı geçersiz.", "Invalid magnet link.", "Недействительная magnet-ссылка.")
                return
            }
            add(magnet: magnet)
        } else if let videoID = YouTubeVideo.videoID(in: text) {
            let video = YouTubeVideo(videoID: videoID, height: videoHeight)
            guard !isDuplicate(video.key, name: "YouTube · \(videoHeight)p") else { return }
            insert(TorrentItem(video: video, title: nil, file: nil, saveDir: saveDir, paused: false))
        } else if let channel = YouTubeVideo.channelURL(in: text) {
            loadChannel(channel)
        } else if let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            download(url)
        } else {
            let path = text.hasPrefix("file://") ? (URL(string: text)?.path ?? text) : (text as NSString).expandingTildeInPath
            var url = URL(fileURLWithPath: path)
            if !path.contains("/"), !FileManager.default.fileExists(atPath: path),
               let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
                url = downloads.appending(path: path)
            }
            add(fileURL: url)
        }
    }

    func add(fileURL url: URL) {
        guard let data = try? Data(contentsOf: url) else {
            message = L10n.s("Dosya okunamadı.", "Couldn't read the file.", "Не удалось прочитать файл.")
            return
        }
        add(torrentData: data)
    }

    private func add(torrentData data: Data) {
        do {
            let meta = try TorrentMeta.parse([UInt8](data))
            guard !isDuplicate(meta.infoHashHex, name: meta.name) else { return }
            let item = TorrentItem(meta: meta, saveDir: saveDir, paused: false)
            try saveTorrentFile(data, id: item.id)
            insert(item)
        } catch {
            message = error.localizedDescription
        }
    }

    private func add(magnet: MagnetLink) {
        guard !isDuplicate(magnet.infoHashHex, name: magnet.name ?? magnet.infoHashHex) else { return }
        insert(TorrentItem(magnet: magnet, saveDir: saveDir, paused: false))
    }

    private func loadChannel(_ channel: String) {
        closeChannel()
        isFetchingLink = true
        _Concurrency.Task {
            defer { isFetchingLink = false }
            do {
                channelVideos = try await YouTubeDownloader.list(channel: channel, tool: YouTubeTool.shared.path())
            } catch {
                message = error.localizedDescription
            }
        }
    }

    func closeChannel() {
        channelVideos = []
        selectedVideos = []
    }

    /// Queues the picked channel videos in the channel's order, leaving out those already in the list.
    func downloadSelectedVideos() {
        message = nil
        let known = Set(items.map(\.id))
        let added = channelVideos.filter { selectedVideos.contains($0.id) }.compactMap { entry -> TorrentItem? in
            let video = YouTubeVideo(videoID: entry.id, height: videoHeight)
            guard !known.contains(video.key) else { return nil }
            return TorrentItem(video: video, title: entry.title, file: nil, saveDir: saveDir, paused: false)
        }
        closeChannel()
        guard !added.isEmpty else {
            message = L10n.s("Seçilen videolar zaten listede.", "The selected videos are already in the list.",
                             "Выбранные видео уже в списке.")
            return
        }
        added.forEach(saveWhenResolved)
        items.insert(contentsOf: added, at: 0)
        added.forEach { $0.start() }
        persist()
    }

    private func insert(_ item: TorrentItem) {
        saveWhenResolved(item)
        items.insert(item, at: 0)
        item.start()
        persist()
    }

    private func saveWhenResolved(_ item: TorrentItem) {
        item.onBlocked = { [weak self] in
            // Another Chrome account may not be blocked yet; wait only once all of them are.
            if !YouTubeDownloader.switchProfile() { self?.heldUntil = Date() + 30 * 60 }
        }
        item.onResolved = { [weak self] item in
            guard let self else { return }
            if let meta = item.meta { try? self.saveTorrentFile(meta.torrentFileData(), id: item.id) }
            self.persist()
        }
    }

    private func isDuplicate(_ id: String, name: String) -> Bool {
        guard items.contains(where: { $0.id == id }) else { return false }
        message = L10n.s("“\(name)” zaten listede.", "“\(name)” is already in the list.", "«\(name)» уже в списке.")
        return true
    }

    /// Fetches a link. A direct .torrent works; a web page that merely contains a magnet link works too.
    private func download(_ url: URL) {
        isFetchingLink = true
        _Concurrency.Task {
            defer { isFetchingLink = false }
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 20
                let (data, _) = try await URLSession.shared.data(for: request)
                if data.first == UInt8(ascii: "d") {
                    add(torrentData: data)
                } else if let html = String(data: data, encoding: .utf8), let range = html.range(of: "magnet:?xt=urn:btih:"),
                          let magnet = MagnetLink.parse(String(html[range.lowerBound...]
                              .prefix { $0 != "\"" && $0 != "'" && $0 != "<" && !$0.isWhitespace }
                              .replacingOccurrences(of: "&amp;", with: "&"))) {
                    add(magnet: magnet)
                } else {
                    message = L10n.s("Bu bağlantıda .torrent dosyası ya da magnet bulunamadı.",
                                     "No .torrent file or magnet link found at this address.",
                                     "По этой ссылке нет .torrent-файла или magnet.")
                }
            } catch {
                message = error.localizedDescription
            }
        }
    }

    func addFromClipboard() {
        // A file copied in Finder puts a file URL on the pasteboard (its text form is just the name).
        let files = (NSPasteboard.general.readObjects(forClasses: [NSURL.self],
                                                      options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        let torrents = files.filter { $0.pathExtension.lowercased() == "torrent" }
        if !torrents.isEmpty {
            torrents.forEach { add(fileURL: $0) }
            return
        }
        guard let text = NSPasteboard.general.string(forType: .string) else {
            message = L10n.s("Panoda bağlantı yok.", "No link on the clipboard.", "В буфере нет ссылки.")
            return
        }
        add(link: text)
    }

    /// Handles files, links and text dropped on a torrent view.
    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    _Concurrency.Task { @MainActor in
                        if url.isFileURL {
                            if url.pathExtension.lowercased() == "torrent" {
                                self.add(fileURL: url)
                            } else {
                                self.message = L10n.s("Bu bir .torrent dosyası değil.", "That isn't a .torrent file.", "Это не .torrent-файл.")
                            }
                        } else {
                            self.add(link: url.absoluteString)
                        }
                    }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                handled = true
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text else { return }
                    _Concurrency.Task { @MainActor in self.add(link: text) }
                }
            }
        }
        return handled
    }

    func chooseTorrentFile() {
        let panel = NSOpenPanel()
        panel.title = L10n.s("Torrent dosyası seç", "Choose a torrent file", "Выберите torrent-файл")
        panel.allowedContentTypes = [UTType(filenameExtension: "torrent") ?? .data]
        panel.allowsMultipleSelection = true
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        if panel.runModal() == .OK { panel.urls.forEach { add(fileURL: $0) } }
    }

    func chooseSaveFolder() {
        let panel = NSOpenPanel()
        panel.title = L10n.s("İndirme klasörünü seç", "Choose the download folder", "Выберите папку загрузки")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = saveDir
        if panel.runModal() == .OK, let url = panel.url { saveDir = url }
    }

    // MARK: Controls

    func togglePause(_ item: TorrentItem) {
        if isHeld(item) {
            heldUntil = Date() // Try again now.
            return
        }
        if item.isActive { item.pause() } else { item.start() }
        persist()
    }

    /// The list as shown: what's downloading now, then what's waiting, then what's done. The queue keeps `items` order.
    var displayItems: [TorrentItem] {
        func rank(_ item: TorrentItem) -> Int {
            switch item.state {
            case .downloading, .checking, .resolving, .connecting: 0
            case .completed: 2
            default: 1
            }
        }
        return (0...2).flatMap { r in items.filter { rank($0) == r } }
    }

    var hasUnfinishedVideos: Bool { items.contains { $0.video != nil && $0.state != .completed } }

    /// Moves every unfinished video to `height`. Their partial downloads are deleted: the other
    /// resolution is a different file.
    func setUnfinishedVideos(height: Int) {
        videoHeight = height
        var keys = Set(items.map(\.id))
        items = items.compactMap { item in
            guard let video = item.video, item.state != .completed, video.height != height else { return item }
            let paused = item.state == .paused
            item.discardPartialVideo()
            let replacement = YouTubeVideo(videoID: video.videoID, height: height)
            // That resolution is already in the list: keep only that one.
            guard keys.insert(replacement.key).inserted else { return nil }
            let new = TorrentItem(video: replacement, title: item.title, file: nil, saveDir: item.saveDir, paused: paused)
            saveWhenResolved(new)
            new.start()
            return new
        }
        persist()
    }

    var hasActive: Bool { items.contains(where: \.isActive) }

    func pauseAll() {
        items.filter(\.isActive).forEach { $0.pause() }
        persist()
    }

    /// Resumes paused downloads, and failed videos (a later try often works); failed torrents stay as they are.
    func resumeAll() {
        items.filter { $0.state == .paused || ($0.video != nil && isFailed($0.state)) }.forEach { $0.start() }
        persist()
    }

    func remove(_ item: TorrentItem, deleteFiles: Bool) {
        item.discardPartialVideo() // before pause(), which lets go of the running task
        item.pause()
        items.removeAll { $0.id == item.id }
        try? FileManager.default.removeItem(at: Self.torrentsDir.appending(path: "\(item.id).torrent"))
        if deleteFiles, let path = item.filePath { try? FileManager.default.trashItem(at: path, resultingItemURL: nil) }
        persist()
    }

    func reveal(_ item: TorrentItem) {
        let target = item.filePath.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? item.saveDir
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }

    // MARK: Persistence

    private static var torrentsDir: URL {
        URL.applicationSupportDirectory.appending(path: "GlassDo/Torrents", directoryHint: .isDirectory)
    }

    private func saveTorrentFile(_ data: Data, id: String) throws {
        try FileManager.default.createDirectory(at: Self.torrentsDir, withIntermediateDirectories: true)
        try data.write(to: Self.torrentsDir.appending(path: "\(id).torrent"), options: .atomic)
    }

    private func persist() {
        let saved = items.map { item in
            Saved(file: item.meta != nil ? Self.torrentsDir.appending(path: "\(item.id).torrent").path : nil,
                  magnet: item.meta == nil ? item.magnet.map(Self.magnetString) : nil,
                  video: item.video, videoTitle: item.video != nil ? item.title : nil, videoFile: item.videoFile?.path,
                  saveDir: item.saveDir.path, paused: item.isPaused)
        }
        if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: Keys.saved) }
    }

    private static func magnetString(_ m: MagnetLink) -> String {
        var s = "magnet:?xt=urn:btih:\(m.infoHashHex)"
        if let n = m.name, let e = n.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) { s += "&dn=\(e)" }
        for t in m.trackers {
            if let e = t.addingPercentEncoding(withAllowedCharacters: .alphanumerics) { s += "&tr=\(e)" }
        }
        return s
    }

    private func restore() {
        guard let data = UserDefaults.standard.data(forKey: Keys.saved),
              let saved = try? JSONDecoder().decode([Saved].self, from: data) else { return }
        for s in saved {
            let dir = URL(fileURLWithPath: s.saveDir)
            let item: TorrentItem
            if let file = s.file, let meta = try? TorrentMeta.load(from: URL(fileURLWithPath: file)) {
                item = TorrentItem(meta: meta, saveDir: dir, paused: s.paused)
            } else if let m = s.magnet.flatMap(MagnetLink.parse) {
                item = TorrentItem(magnet: m, saveDir: dir, paused: s.paused)
            } else if let video = s.video {
                item = TorrentItem(video: video, title: s.videoTitle, file: s.videoFile.map { URL(fileURLWithPath: $0) },
                                   saveDir: dir, paused: s.paused)
            } else { continue }
            saveWhenResolved(item)
            items.append(item)
            if !s.paused { item.start() }
        }
    }
}
