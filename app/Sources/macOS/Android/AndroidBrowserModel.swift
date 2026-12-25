import AppKit
import Foundation
import GlassDoKit

/// Telefon dosya gezgininin durumu: hangi klasördeyiz, içinde ne var,
/// hangi iş sürüyor.
@MainActor
@Observable
final class AndroidBrowserModel {
    /// Gezinme burada başlıyor: kullanıcının kendi dosyaları `/sdcard`
    /// altında. Kök dizin (`/`) sistem klasörleriyle dolu ve çoğu
    /// okunamıyor — ilk ekranda boş bir liste gibi görünürdü.
    static let rootPath = "/sdcard"

    private(set) var files: [AndroidFile] = []
    var mediaFilter: AndroidMediaFilter = .all {
        didSet { selectedPaths.formIntersection(visibleFiles.map(\.path)) }
    }
    var visibleFiles: [AndroidFile] { files.filter(mediaFilter.includes) }
    var selectedFiles: [AndroidFile] {
        visibleFiles.filter { !$0.isOpenable && selectedPaths.contains($0.path) }
    }
    private(set) var path = rootPath
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var storage: AndroidStorage?
    /// Süren aktarma varsa açıklaması — düğmeler bu sırada kilitleniyor.
    private(set) var busyMessage: String?
    /// Süren aktarmanın baytları — kaç MB'ın geçtiği buradan okunuyor.
    private(set) var transfer: AndroidTransfer?
    /// Birden çok dosya gönderilirken toplam durum: kaçıncı dosyadayız ve
    /// hepsinin kaç baytı geçti.
    private(set) var batch: AndroidBatch?
    /// Biten işin tek satırlık sonucu ("… kuruldu", "… gönderildi").
    /// Kurulan bir APK telefonda dosya olarak görünmüyor; sessiz kalınca
    /// kullanıcı hiçbir şey olmadı sanıyordu.
    private(set) var statusMessage: String?

    func dismissStatus() { statusMessage = nil }

    /// Çekilmiş önizlemeler, yol başına. Klasör değişince boşalıyor:
    /// başka klasördeki resimleri bellekte tutmanın karşılığı yok.
    private(set) var thumbnails: [String: NSImage] = [:]
    private var pendingThumbnails: Set<String> = []

    private let service: AndroidFileService

    init(serial: String, initialFiles: [AndroidFile] = []) {
        service = AndroidFileService(serial: serial)
        files = initialFiles
    }

    /// Yol çubuğunun parçaları: görünen ad ve o ada tıklanınca gidilecek yol.
    var breadcrumbs: [(name: String, path: String)] {
        var result: [(String, String)] = []
        var current = ""
        for component in path.split(separator: "/") {
            current += "/\(component)"
            result.append((String(component), current))
        }
        return result
    }

    var canGoUp: Bool { path != "/" }

    /// Izgara görünümünde resimlerin önizlemesi isteniyor. Aynı dosya için
    /// ikinci kez çekim başlatılmıyor.
    func requestThumbnail(for file: AndroidFile) {
        guard file.isImage || file.isVideo,
              thumbnails[file.path] == nil,
              !pendingThumbnails.contains(file.path)
        else { return }
        pendingThumbnails.insert(file.path)

        _Concurrency.Task { @MainActor in
            let image = try? await service.thumbnail(for: file)
            pendingThumbnails.remove(file.path)
            // Kullanıcı bu arada başka klasöre geçtiyse görüntüyü ekleme.
            guard file.path.hasPrefix(path) else { return }
            if let image { thumbnails[file.path] = image }
        }
    }

    func load(path newPath: String? = nil) {
        if let newPath, newPath != path {
            selectedPaths = []
            mediaFilter = .all
            thumbnails = [:]
            pendingThumbnails = []
        }
        if let newPath { path = newPath }
        isLoading = true
        errorMessage = nil

        _Concurrency.Task { @MainActor in
            do {
                files = try await service.list(path: path)
                selectedPaths.formIntersection(visibleFiles.map(\.path))
                storage = try? await service.storage(path: path)
            } catch {
                files = []
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }

    func open(_ file: AndroidFile) {
        guard file.isOpenable else { return }
        // Bağlantının hedefi mutlak yolsa oraya gidiliyor: `/sdcard` gibi
        // girdiler zaten başka bir yere işaret ediyor ve bağlantının kendi
        // yolundan listelemek bazı cihazlarda boş dönüyor.
        let target = file.linkTarget.map { $0.hasPrefix("/") ? $0 : file.path } ?? file.path
        load(path: target)
    }

    func goUp() {
        guard canGoUp else { return }
        let parent = (path as NSString).deletingLastPathComponent
        load(path: parent.isEmpty ? "/" : parent)
    }

    // MARK: - Aktarma

    /// Seçilen dosyayı Mac'e indirir; nereye kaydedileceğini kullanıcı
    /// seçiyor.
    func download(_ file: AndroidFile) {
        chooseDownloadDestination(for: [file])
    }

    func downloadSelected() {
        chooseDownloadDestination(for: selectedFiles)
    }

    private func chooseDownloadDestination(for targets: [AndroidFile]) {
        guard !targets.isEmpty, busyMessage == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = L10n.androidSaveHere
        panel.message = targets.count == 1 ? L10n.androidChooseDestination(targets[0].name)
            : L10n.s("\(targets.count) dosyanın kaydedileceği klasörü seç.",
                     "Choose where to save \(targets.count) files.",
                     "Выберите папку для сохранения файлов: \(targets.count).")

        guard panel.runModal() == .OK, let destination = panel.url else { return }
        busyMessage = L10n.androidDownloading(targets[0].name)
        statusMessage = nil
        errorMessage = nil
        batch = AndroidBatch(index: 1, count: targets.count, completedBytes: 0,
                             totalBytes: targets.reduce(0) { $0 + $1.size })

        _Concurrency.Task { @MainActor in
            var saved: [URL] = []
            do {
                for (index, file) in targets.enumerated() {
                    batch?.index = index + 1
                    busyMessage = L10n.androidDownloading(file.name)
                    transfer = AndroidTransfer(name: file.name, done: 0, total: file.size)
                    let target = try await AndroidFileExport.save(file, to: destination) { [service] file, url in
                        try await service.pull(file, to: url) { [weak self] progress in
                            self?.transfer = progress
                        }
                    }
                    saved.append(target)
                    selectedPaths.remove(file.path)
                    batch?.completedBytes += file.size
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            if !saved.isEmpty {
                statusMessage = L10n.s(
                    "\(saved.count) / \(targets.count) dosya “\(destination.lastPathComponent)” klasörüne kaydedildi.",
                    "Saved \(saved.count) of \(targets.count) files to “\(destination.lastPathComponent)”.",
                    "Сохранено \(saved.count) из \(targets.count) файлов в «\(destination.lastPathComponent)».")
                NSWorkspace.shared.activateFileViewerSelecting(saved)
            }
            busyMessage = nil
            transfer = nil
            batch = nil
        }
    }

    /// One drag session exports each selected file as an individual file.
    /// The exporter serializes ADB reads so a large selection cannot launch
    /// dozens of competing transfers to the phone.
    func dragItems(for paths: [String]) -> [AndroidDraggedFile] {
        guard busyMessage == nil else { return [] }
        let wanted = Set(paths)
        let targets = visibleFiles.filter { !$0.isOpenable && wanted.contains($0.path) }
        let exporter = AndroidDragExportSession(service: service)
        return targets.map { AndroidDraggedFile(file: $0, exporter: exporter) }
    }

    /// Sürükleyip bırakmak için: dosyayı geçici bir klasöre indirir ve
    /// yerel kopyanın yolunu döndürür. Finder'a bırakılan öğe bu kopya.
    func stageForDrag(_ file: AndroidFile) async throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "GlassDoAndroidDrag/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appending(path: file.name)

        await MainActor.run {
            busyMessage = L10n.androidDownloading(file.name)
            transfer = AndroidTransfer(name: file.name, done: 0, total: file.size)
        }
        defer {
            _Concurrency.Task { @MainActor in
                busyMessage = nil
                transfer = nil
            }
        }

        try await service.pull(file, to: target) { [weak self] progress in
            self?.transfer = progress
        }
        return target
    }

    /// Mac'ten sürüklenen ya da seçilen dosyaları bulunulan klasöre yükler.
    func upload(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        statusMessage = nil

        busyMessage = urls.count == 1
            ? L10n.androidUploading(urls[0].lastPathComponent)
            : L10n.androidUploadingCount(urls.count)

        _Concurrency.Task { @MainActor in
            var installed: [String] = []
            var copied: [String] = []
            do {
                // Toplam boyut baştan biliniyor: tek dosyanın çubuğu on
                // dosyalık bir gönderimde "ne kadar kaldı" sorusunu
                // cevaplamıyor. Klasörler de dosya dosya sayılıyor.
                var groups: [[AndroidUploadItem]] = []
                for url in urls { groups.append(try await AndroidUploadItem.expand(url)) }
                let items = groups.flatMap { $0 }
                batch = AndroidBatch(
                    index: 0, count: items.count,
                    completedBytes: 0,
                    totalBytes: items.reduce(0) { $0 + $1.size }
                )

                for (url, group) in zip(urls, groups) {
                    if group[0].relativePath != nil {
                        busyMessage = L10n.androidUploading(url.lastPathComponent)
                        let folder = await service.folderDestination(
                            named: url.lastPathComponent, in: path)
                        for item in group {
                            batch?.index += 1
                            transfer = AndroidTransfer(
                                name: item.url.lastPathComponent, done: 0, total: item.size)
                            try await service.push(
                                item.url, toPath: folder + "/" + (item.relativePath ?? "")
                            ) { [weak self] progress in
                                self?.transfer = progress
                            }
                            batch?.completedBytes += item.size
                            transfer = nil
                        }
                        copied.append(url.lastPathComponent)
                        continue
                    }

                    batch?.index += 1
                    let size = group[0].size

                    // APK'ler yüklenmek yerine kuruluyor: telefona kopyalanan
                    // bir APK kendiliğinden kurulmuyor, kullanıcı da bunu
                    // bekliyor. Kurulan paket klasörde görünmediği için
                    // sonucu ayrıca söylemek gerekiyor.
                    if url.pathExtension.lowercased() == "apk" {
                        // Kurulum iki aşamalı: önce paket telefona
                        // kopyalanıyor (ölçülebiliyor), sonra cihaz onu
                        // kuruyor (süresi ölçülemiyor).
                        busyMessage = L10n.androidCopyingToPhone(url.lastPathComponent)
                        transfer = AndroidTransfer(name: url.lastPathComponent, done: 0, total: size)
                        try await service.install(
                            apk: url,
                            onProgress: { [weak self] progress in self?.transfer = progress },
                            onInstalling: { [weak self] in
                                self?.busyMessage = L10n.androidInstalling(url.lastPathComponent)
                                self?.transfer = nil
                            }
                        )
                        installed.append(url.lastPathComponent)
                    } else {
                        busyMessage = L10n.androidUploading(url.lastPathComponent)
                        transfer = AndroidTransfer(name: url.lastPathComponent, done: 0, total: size)
                        try await service.push(url, to: path) { [weak self] progress in
                            self?.transfer = progress
                        }
                        copied.append(url.lastPathComponent)
                    }

                    // Biten dosya toplama ekleniyor; sıradakinin çubuğu
                    // sıfırdan değil, kalınan yerden devam ediyor.
                    batch?.completedBytes += size
                    transfer = nil
                }
                load()
                statusMessage = Self.summary(installed: installed, copied: copied)
            } catch {
                errorMessage = error.localizedDescription
            }
            busyMessage = nil
            transfer = nil
            batch = nil
        }
    }

    private static func summary(installed: [String], copied: [String]) -> String? {
        if !installed.isEmpty, copied.isEmpty {
            return installed.count == 1
                ? L10n.androidInstalled(installed[0])
                : L10n.androidInstalledCount(installed.count)
        }
        if installed.isEmpty, !copied.isEmpty {
            return copied.count == 1
                ? L10n.androidCopiedOne(copied[0])
                : L10n.androidCopiedCount(copied.count)
        }
        guard !installed.isEmpty else { return nil }
        return L10n.androidMixedResult(copied.count, installed.count)
    }

    func chooseFilesToUpload() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = L10n.androidSend
        guard panel.runModal() == .OK else { return }
        upload(panel.urls)
    }

    func dismissError() { errorMessage = nil }

    // MARK: - Çoklu seçim

    /// Seçim kipi açıkken karta tek tıklamak seçer; kapalıyken çift tıklamak
    /// açar. Seçilenler yol olarak tutuluyor: klasör değişince boşalıyor.
    var isSelecting = false {
        didSet { if !isSelecting { selectedPaths = [] } }
    }
    private(set) var selectedPaths: Set<String> = []
    var pendingBulkDelete = false

    func toggleSelection(_ file: AndroidFile) {
        guard !file.isOpenable, mediaFilter.includes(file) else { return }
        if selectedPaths.contains(file.path) {
            selectedPaths.remove(file.path)
        } else {
            selectedPaths.insert(file.path)
        }
    }

    func selectAll() {
        selectedPaths = Set(visibleFiles.filter { !$0.isOpenable }.map(\.path))
    }

    func deselectAll() { selectedPaths = [] }

    func confirmBulkDelete() {
        let targets = selectedFiles
        pendingBulkDelete = false
        guard !targets.isEmpty else { return }
        busyMessage = L10n.s(
            "\(targets.count) dosya siliniyor…", "Deleting \(targets.count) files…",
            "Удаление файлов: \(targets.count)…"
        )

        _Concurrency.Task { @MainActor in
            var failed = 0
            for file in targets {
                do {
                    try await service.delete(file)
                    thumbnails[file.path] = nil
                } catch {
                    failed += 1
                    errorMessage = error.localizedDescription
                }
            }
            statusMessage = L10n.s(
                "\(targets.count - failed) dosya telefondan silindi.",
                "\(targets.count - failed) files deleted from the phone.",
                "Файлов удалено с телефона: \(targets.count - failed)."
            )
            selectedPaths = []
            isSelecting = false
            busyMessage = nil
            load()
        }
    }

    /// Silinmek üzere onay bekleyen dosya. Telefondan silmek geri
    /// alınamıyor; tek tıklamayla olmamalı.
    var pendingDelete: AndroidFile?

    func requestDelete(_ file: AndroidFile) { pendingDelete = file }

    func confirmDelete() {
        guard let file = pendingDelete else { return }
        pendingDelete = nil
        busyMessage = L10n.androidDeleting(file.name)

        _Concurrency.Task { @MainActor in
            do {
                try await service.delete(file)
                thumbnails[file.path] = nil
                statusMessage = L10n.androidDeleted(file.name)
                load()
            } catch {
                errorMessage = error.localizedDescription
            }
            busyMessage = nil
        }
    }

    /// Dosyanın telefondaki tam yolu — panoya kopyalanıyor.
    func copyPath(_ file: AndroidFile) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(file.path, forType: .string)
        statusMessage = L10n.androidPathCopied
    }
}
