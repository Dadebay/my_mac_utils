import AppKit
import GlassDoKit
import SwiftUI
import UniformTypeIdentifiers

/// Resim dönüştürücü: dosyaları bırak ya da seç, biçimi seç, dönüştür.
@MainActor
@Observable
final class ImageConverterModel {
    struct Item: Identifiable, Hashable {
        let url: URL
        var id: URL { url }
        var size: Int64 {
            (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        }
    }

    var items: [Item] = []
    var format: ConverterFormat = .webp
    var lossless = false
    var quality = 0.85
    var saveNextToOriginals = true
    private(set) var progress: (done: Int, total: Int)?
    private(set) var resultMessage: String?
    private(set) var failures: [String] = []

    var isBusy: Bool { progress != nil }

    func add(_ urls: [URL]) {
        var found: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            if isDirectory.boolValue {
                let contents = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)
                while let child = contents?.nextObject() as? URL { found.append(child) }
            } else {
                found.append(url)
            }
        }
        let accepted = found.filter {
            ImageConverterService.sourceExtensions.contains($0.pathExtension.lowercased())
        }
        for url in accepted where !items.contains(where: { $0.url == url }) {
            items.append(Item(url: url))
        }
        resultMessage = nil
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func remove(_ item: Item) { items.removeAll { $0 == item } }
    func clear() { items = []; resultMessage = nil; failures = [] }

    func convert() {
        guard !items.isEmpty, !isBusy else { return }
        var folder: URL?
        if !saveNextToOriginals {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = L10n.s("Buraya kaydet", "Save here", "Сохранить сюда")
            guard panel.runModal() == .OK, let url = panel.url else { return }
            folder = url
        }

        let sources = items.map(\.url)
        let format = format, quality = quality, lossless = lossless
        progress = (0, sources.count)
        failures = []
        resultMessage = nil

        _Concurrency.Task { @MainActor in
            var converted: [URL] = []
            for (index, source) in sources.enumerated() {
                let directory = folder ?? source.deletingLastPathComponent()
                let outcome = await _Concurrency.Task.detached(priority: .userInitiated) {
                    Result {
                        try ImageConverterService.convert(source, to: format, quality: quality, lossless: lossless, in: directory)
                    }
                }.value
                switch outcome {
                case .success(let url): converted.append(url)
                case .failure(let error): failures.append(error.localizedDescription)
                }
                progress = (index + 1, sources.count)
            }
            progress = nil
            // Hiçbiri yazılamadıysa yeşil onay değil, yalnızca hatalar görünüyor.
            resultMessage = converted.isEmpty ? nil : L10n.s(
                "\(converted.count) dosya \(format.title) olarak kaydedildi.",
                "\(converted.count) files saved as \(format.title).",
                "Сохранено файлов (\(format.title)): \(converted.count)."
            )
            if !converted.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(converted) }
        }
    }
}

struct ImageConverterView: View {
    @State private var model = ImageConverterModel()
    @State private var isDropTarget = false
    @State private var hoveredItem: URL?

    var body: some View {
        VStack(spacing: 0) {
            header

            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 16) {
                        outputCard
                        if model.resultMessage != nil || !model.failures.isEmpty { resultCard }
                        if model.items.isEmpty { dropZone } else { filesCard }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                    // Bırakma alanı pencerenin kalan yüksekliğini dolduruyor.
                    .frame(minHeight: geometry.size.height, alignment: .top)
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTarget) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    _Concurrency.Task { @MainActor in model.add([url]) }
                }
            }
            return true
        }
        .overlay {
            // Boşken alanın kendisi vurgulanıyor; ikinci çerçeve gereksiz.
            if isDropTarget, !model.items.isEmpty {
                RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                    .strokeBorder(Color.appAccent, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .padding(6).allowsHitTesting(false)
            }
        }
        .pageSubtitle("PNG, JPEG, WebP, HEIC…")
    }

    // MARK: Başlık

    private var header: some View {
        HStack(spacing: 10) {
            Text(L10n.s("Resim Dönüştürücü", "Image Converter", "Конвертер изображений"))
                .font(.app(size: 24, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Spacer(minLength: 0)

            // Liste boşken aynı eylem bırakma alanının ortasında duruyor.
            if !model.items.isEmpty {
                PageHeaderIconButton(
                    symbol: "plus", title: L10n.s("Dosya ekle", "Add files", "Добавить файлы")
                ) { model.chooseFiles() }
            }

            if let progress = model.progress {
                HStack(spacing: 8) {
                    ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                        .frame(width: 80)
                    Text("\(progress.done)/\(progress.total)")
                        .font(.app(.caption, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .frame(height: PageHeaderControlSurface.height)
                .background { PageHeaderControlSurface() }
                .fixedSize()
            } else {
                Button { model.convert() } label: {
                    PageButtonLabel(
                        title: L10n.s("Dönüştür", "Convert", "Конвертировать"),
                        symbol: "arrow.triangle.2.circlepath"
                    )
                }
                .buttonStyle(.pressScale)
                .disabled(model.items.isEmpty)
                .opacity(model.items.isEmpty ? 0.4 : 1)
            }
        }
        .pageHeader()
    }

    // MARK: Çıktı ayarları

    private var outputCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle(L10n.s("Çıktı biçimi", "Output format", "Формат вывода"), symbol: "photo.fill")

            formatPicker

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 32) {
                    qualitySlider.frame(maxWidth: .infinity)
                    toggles.frame(maxWidth: .infinity)
                }
                .frame(minWidth: 640)

                VStack(spacing: 0) {
                    qualitySlider
                    SettingsRowDivider()
                    toggles
                }
            }
        }
        .dashboardCard()
        .fixedSize(horizontal: false, vertical: true)
    }

    private var formatPicker: some View {
        PillPicker(
            label: L10n.s("Biçim", "Format", "Формат"),
            options: ConverterFormat.allCases, selection: $model.format, fillsWidth: true
        ) { $0.title }
    }

    /// Kalitesi olmayan biçimde gizlenmiyor, sönük duruyor: biçim
    /// değiştikçe altındaki her şey yer değiştirmesin.
    private var qualitySlider: some View {
        let isEnabled = model.format.supportsQuality && !(model.format == .webp && model.lossless)

        return ValueSlider(
            label: L10n.s("Kalite", "Quality", "Качество"),
            value: $model.quality,
            range: 0.1...1,
            format: { "%\(Int(($0 * 100).rounded()))" },
            step: 0.05
        )
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }

    private var toggles: some View {
        VStack(spacing: 0) {
            SettingsToggleRow(
                label: L10n.s("Orijinalin yanına kaydet", "Save next to originals", "Сохранять рядом с оригиналом"),
                isOn: $model.saveNextToOriginals
            )
            if model.format == .webp {
                SettingsRowDivider()
                SettingsToggleRow(
                    label: L10n.s("Kayıpsız", "Lossless", "Без потерь"),
                    isOn: $model.lossless
                )
            }
        }
    }

    // MARK: Sonuç

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = model.resultMessage {
                Label(message, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(SystemPalette.positive)
            }
            if !model.failures.isEmpty {
                Label(model.failures.joined(separator: "\n"), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(SystemPalette.danger)
                    .textSelection(.enabled)
            }
        }
        .font(.app(.body, weight: .medium))
        .dashboardCard()
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Dosyalar

    private var dropZone: some View {
        let shape = RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)

        return VStack(spacing: 8) {
            Image(systemName: "photo.badge.arrow.down")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Color.appAccent)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color.appAccent.opacity(0.14)))
                .padding(.bottom, 4)
            Text(L10n.s("Resimleri buraya bırak", "Drop images here", "Перетащите изображения сюда"))
                .font(.app(size: 17, weight: .semibold))
            Text(L10n.s(
                "Birden çok dosya ya da klasör bırakabilirsin.",
                "Multiple files and folders work too.",
                "Можно несколько файлов или папки."
            ))
            .font(.app(.body))
            .foregroundStyle(.secondary)
            Button { model.chooseFiles() } label: {
                PageButtonLabel(title: L10n.s("Dosya seç", "Choose files", "Выбрать файлы"), symbol: "plus")
            }
            .buttonStyle(.pressScale)
            .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 230, maxHeight: .infinity)
        .background(isDropTarget ? Color.appAccent.opacity(0.10) : Color.primary.opacity(0.025), in: shape)
        .overlay {
            shape.strokeBorder(
                isDropTarget ? Color.appAccent : Color.primary.opacity(0.14),
                style: StrokeStyle(lineWidth: isDropTarget ? 2 : 1, dash: [6, 5])
            )
        }
    }

    private var filesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                cardTitle(L10n.s("Dosyalar", "Files", "Файлы"), symbol: "photo.stack.fill")
                Text(model.items.count.formatted())
                    .font(.app(.caption, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button(L10n.s("Temizle", "Clear", "Очистить")) { model.clear() }
                    .buttonStyle(.plain)
                    .font(.app(.body, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            LazyVStack(spacing: 4) {
                ForEach(model.items) { fileRow($0) }
            }
        }
        .dashboardCard()
    }

    private func fileRow(_ item: ImageConverterModel.Item) -> some View {
        let isHovered = hoveredItem == item.id

        return HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .frame(width: 25, height: 25)
                .accessibilityHidden(true)
            Text(item.url.lastPathComponent)
                .font(.app(.headline, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(item.url.path)
            Spacer(minLength: 8)
            Text(SystemFormat.bytes(UInt64(max(item.size, 0))))
                .font(.app(.body, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Button { model.remove(item) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(isHovered ? .primary : .secondary)
            .help(L10n.s("Listeden çıkar", "Remove from list", "Убрать из списка"))
            .accessibilityLabel(L10n.s("Listeden çıkar", "Remove from list", "Убрать из списка"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            Color.primary.opacity(isHovered ? 0.07 : 0.035),
            in: RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
        )
        .onHover { inside in
            if inside { hoveredItem = item.id } else if hoveredItem == item.id { hoveredItem = nil }
        }
    }

    private func cardTitle(_ title: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.appAccent)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.appAccent.opacity(0.14)))
                .accessibilityHidden(true)
            Text(title)
                .font(.app(.bodyLarge, weight: .semibold))
        }
    }
}
