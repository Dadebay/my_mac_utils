import GlassDoKit
import SwiftUI

// MARK: - Shared pieces

/// The "paste a link" field: Return (or the arrow) starts the download.
struct TorrentLinkField: View {
    let store: TorrentStore
    var autofocus = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            field
            if !store.channelVideos.isEmpty {
                channelPicker
            } else if YouTubeVideo.videoID(in: text) != nil {
                resolutionPicker
            }
        }
    }

    private var resolutionPicker: some View {
        Picker(L10n.s("Çözünürlük", "Resolution", "Разрешение"), selection: Bindable(store).videoHeight) {
            ForEach(YouTubeVideo.heights, id: \.self) { Text(verbatim: "\($0)p").tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var channelPicker: some View {
        let videos = store.channelVideos
        let count = store.selectedVideos.count
        let close = L10n.s("Listeyi kapat", "Close the list", "Закрыть список")

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle(L10n.s("Hepsini seç (\(videos.count))", "Select all (\(videos.count))", "Выбрать все (\(videos.count))"),
                       isOn: Binding(get: { count == videos.count },
                                     set: { store.selectedVideos = $0 ? Set(videos.map(\.id)) : [] }))
                    .font(.app(size: 12, weight: .semibold))
                Spacer(minLength: 0)
                Button(action: store.closeChannel) { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(close)
                    .accessibilityLabel(close)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(videos) { video in
                        HStack(spacing: 8) {
                            Toggle(isOn: Binding(
                                get: { store.selectedVideos.contains(video.id) },
                                set: { if $0 { store.selectedVideos.insert(video.id) } else { store.selectedVideos.remove(video.id) } }
                            )) {
                                Text(video.title).lineLimit(1).truncationMode(.tail)
                            }
                            .help(video.title)
                            Spacer(minLength: 0)
                            if video.seconds > 0 {
                                Text(Duration.seconds(video.seconds).formatted(.time(pattern: video.seconds >= 3600 ? .hourMinuteSecond : .minuteSecond)))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .frame(height: 20)
                    }
                }
                .font(.app(size: 12))
            }
            .frame(maxHeight: min(CGFloat(videos.count) * 26, 260))
            resolutionPicker
            Button(action: store.downloadSelectedVideos) {
                Text(L10n.s("Seçilenleri indir (\(count))", "Download selected (\(count))", "Скачать выбранные (\(count))"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.appAccent)
            .disabled(count == 0)
        }
        .toggleStyle(.checkbox)
        .padding(10)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous))
    }

    private var field: some View {
        HStack(spacing: 6) {
            Image(systemName: "link").foregroundStyle(.secondary)
            TextField(
                L10n.s("Magnet, .torrent ya da YouTube", "Magnet, .torrent or YouTube", "Magnet, .torrent или YouTube"),
                text: $text
            )
            .textFieldStyle(.plain)
            .focused($focused)
            .onSubmit(submit)
            if store.isFetchingLink {
                ProgressView().controlSize(.small)
            } else if text.isEmpty {
                Button(action: paste) { Image(systemName: "doc.on.clipboard") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(L10n.s("Panodaki bağlantıyı ekle", "Add the link from the clipboard", "Добавить ссылку из буфера"))
                    .accessibilityLabel(L10n.s("Panodaki bağlantıyı ekle", "Add the link from the clipboard", "Добавить ссылку из буфера"))
            } else {
                Button(action: submit) { Image(systemName: "arrow.down.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.appAccent)
                    .help(L10n.s("İndirmeyi başlat", "Start download", "Начать загрузку"))
                    .accessibilityLabel(L10n.s("İndirmeyi başlat", "Start download", "Начать загрузку"))
            }
        }
        .font(.app(size: 13))
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background { PageHeaderControlSurface(isFocused: focused) }
        .onAppear { if autofocus { focused = true } }
    }

    /// A YouTube link goes into the field first, so the resolution can be picked.
    private func paste() {
        if let link = NSPasteboard.general.string(forType: .string), YouTubeVideo.videoID(in: link) != nil {
            text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            store.addFromClipboard()
        }
    }

    private func submit() {
        guard !store.isFetchingLink else { return }
        store.add(link: text)
        if store.message == nil { text = "" }
    }
}

struct TorrentRow: View {
    let store: TorrentStore
    let item: TorrentItem
    var compact = false
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: compact ? 9 : 12) {
            Image(systemName: icon)
                .font(.system(size: compact ? 10 : 12, weight: .bold))
                .foregroundStyle(color)
                .frame(width: compact ? 24 : 32, height: compact ? 24 : 32)
                .background(Circle().fill(color.opacity(0.14)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(.app(size: compact ? 12 : 13.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.title)
                // Biten indirmede dolu bir çubuk yeni bir şey söylemiyor.
                if item.state != .completed {
                    ProgressView(value: item.state == .resolving ? item.tool.map { Double($0.received) / Double($0.total) } : item.progress)
                        .tint(color)
                        .controlSize(.small)
                }
                Text(detail)
                    .font(.app(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: compact ? 2 : 4) {
                if item.state != .completed {
                    Button {
                        store.togglePause(item)
                    } label: {
                        actionIcon(showsPause ? "pause.fill" : "play.fill")
                    }
                    .help(showsPause ? L10n.s("Duraklat", "Pause", "Пауза") : L10n.s("Devam et", "Resume", "Продолжить"))
                    .accessibilityLabel(showsPause ? L10n.s("Duraklat", "Pause", "Пауза") : L10n.s("Devam et", "Resume", "Продолжить"))
                }
                Button { store.reveal(item) } label: { actionIcon("magnifyingglass") }
                    .help(L10n.s("Finder'da göster", "Show in Finder", "Показать в Finder"))
                    .accessibilityLabel(L10n.s("Finder'da göster", "Show in Finder", "Показать в Finder"))
                Menu {
                    Button(L10n.s("Listeden kaldır", "Remove from list", "Убрать из списка")) {
                        store.remove(item, deleteFiles: false)
                    }
                    Button(L10n.s("Dosyayla birlikte çöpe at", "Move files to Trash too", "Удалить вместе с файлами"),
                           role: .destructive) { store.remove(item, deleteFiles: true) }
                } label: {
                    actionIcon("trash")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(L10n.s("Kaldır", "Remove", "Удалить"))
                .accessibilityLabel(L10n.s("Kaldır", "Remove", "Удалить"))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, compact ? 8 : 12)
        .padding(.vertical, compact ? 7 : 10)
        .background(
            Color.primary.opacity(isHovering ? 0.07 : 0.035),
            in: RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
        )
        .onHover { isHovering = $0 }
    }

    private var showsPause: Bool { item.isActive && !store.isHeld(item) }

    private func actionIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(width: compact ? 22 : 28, height: compact ? 22 : 28)
            .contentShape(Rectangle())
    }

    private var color: Color {
        switch item.state {
        case .completed: SystemPalette.positive
        case .failed: SystemPalette.danger
        case .paused: .secondary
        default: Color.appAccent
        }
    }

    private var icon: String {
        switch item.state {
        case .completed: "checkmark"
        case .failed: "exclamationmark"
        case .paused: "pause.fill"
        default: "arrow.down"
        }
    }

    private var detail: String {
        let total = Self.bytes(item.totalBytes)
        let percent = "%\(Int(item.progress * 100))"
        switch item.state {
        // Biten dosya sonradan silinmiş ya da taşınmışsa boyutu 0 okunuyor.
        case .completed where item.totalBytes == 0:
            return L10n.s("Tamamlandı · dosya yerinde değil", "Completed · file no longer there", "Готово · файл не найден")
        case .completed:
            return L10n.s("Tamamlandı · \(total)", "Completed · \(total)", "Готово · \(total)")
        case .failed(let m):
            return m
        case .queued where store.isHeld(item):
            let time = (store.heldUntil ?? .now).formatted(date: .omitted, time: .shortened)
            return L10n.s("YouTube bağlantını geçici olarak engelledi · \(time) gibi yeniden denenecek",
                          "YouTube is temporarily blocking your connection · trying again around \(time)",
                          "YouTube временно блокирует подключение · повтор около \(time)")
        case .queued:
            return L10n.s("Sırada bekliyor", "Waiting in queue", "В очереди")
        case .resolving where item.video != nil:
            if let tool = item.tool {
                let size = "\(Self.bytes(tool.received)) / \(Self.bytes(tool.total))"
                return L10n.s("Yardımcı araç indiriliyor · \(size)", "Getting the download tool · \(size)",
                              "Загрузка инструмента · \(size)")
            }
            return L10n.s("Video hazırlanıyor…", "Preparing video…", "Подготовка видео…")
        case .checking where item.video != nil:
            return L10n.s("Görüntü ve ses birleştiriliyor…", "Joining video and audio…", "Объединение видео и звука…")
        case .resolving:
            return L10n.s("Torrent bilgisi alınıyor…", "Fetching torrent info…", "Получение данных торрента…")
        case .checking:
            return L10n.s("Dosyalar kontrol ediliyor… \(percent)", "Checking files… \(percent)", "Проверка файлов… \(percent)")
        case .paused:
            let done = item.totalBytes > 0 ? " · \(percent) · \(Self.bytes(item.verifiedBytes)) / \(total)" : ""
            return L10n.s("Duraklatıldı", "Paused", "Приостановлено") + done
        case .connecting:
            return L10n.s("Eşler aranıyor…", "Looking for peers…", "Поиск пиров…")
        case .downloading:
            var s = "\(percent) · \(Self.bytes(item.verifiedBytes)) / \(total) · ↓ \(Self.bytes(Int(item.speed)))/s"
            if item.video != nil {
                let left = Self.bytes(max(item.totalBytes - item.verifiedBytes, 0))
                s += L10n.s(" · \(left) kaldı", " · \(left) left", " · осталось \(left)")
            } else { s += " · " + L10n.s("\(item.peers) eş", "\(item.peers) peers", "пиров: \(item.peers)") }
            if let eta = item.eta { s += " · \(Self.duration(eta))" }
            return s
        }
    }

    private static func bytes(_ n: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
    }

    private static func duration(_ t: TimeInterval) -> String {
        let s = Int(t)
        if s >= 3600 { return L10n.s("\(s / 3600) sa \(s % 3600 / 60) dk kaldı", "\(s / 3600)h \(s % 3600 / 60)m left", "осталось \(s / 3600) ч \(s % 3600 / 60) мин") }
        if s >= 60 { return L10n.s("\(s / 60) dk kaldı", "\(s / 60) min left", "осталось \(s / 60) мин") }
        return L10n.s("\(s) sn kaldı", "\(s)s left", "осталось \(s) с")
    }
}

// MARK: - Sidebar page

struct TorrentView: View {
    @State private var store = TorrentStore.shared
    @State private var isDropTarget = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Torrent")
                    .font(.app(size: 24, weight: .semibold))
                    .fixedSize()
                Spacer(minLength: 0)
                saveFolderButton
                PageHeaderIconButton(
                    symbol: "doc.badge.plus",
                    title: L10n.s("Torrent dosyası seç", "Choose a torrent file", "Выбрать torrent-файл")
                ) { store.chooseTorrentFile() }
            }
            .pageHeader()

            GeometryReader { geometry in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            TorrentLinkField(store: store, autofocus: true)
                            if let message = store.message {
                                Label(message, systemImage: "exclamationmark.circle.fill")
                                    .font(.app(.body, weight: .medium))
                                    .foregroundStyle(SystemPalette.warning)
                            }
                        }
                        if store.items.isEmpty { emptyState } else { downloadsCard }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                    .frame(minHeight: geometry.size.height, alignment: .top)
                }
            }
        }
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $isDropTarget) { providers in
            store.handleDrop(providers)
        }
        .overlay {
            // Boşken alanın kendisi vurgulanıyor; ikinci çerçeve gereksiz.
            if isDropTarget, !store.items.isEmpty {
                RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                    .strokeBorder(Color.appAccent, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .padding(6).allowsHitTesting(false)
            }
        }
        .pageSubtitle(L10n.s("Magnet, .torrent ve YouTube", "Magnet, .torrent and YouTube", "Magnet, .torrent и YouTube"))
    }

    private var saveFolderButton: some View {
        let title = L10n.s("Kayıt klasörünü değiştir", "Change the save folder", "Изменить папку сохранения")

        return Button { store.chooseSaveFolder() } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .font(.system(size: 12, weight: .medium))
                Text(store.saveDir.lastPathComponent)
                    .font(.app(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 11)
            .frame(height: PageHeaderControlSurface.height)
            .background { PageHeaderControlSurface() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressScale)
        .help("\(title)\n\((store.saveDir.path as NSString).abbreviatingWithTildeInPath)")
        .accessibilityLabel("\(title): \(store.saveDir.lastPathComponent)")
    }

    private var downloadsCard: some View {
        SettingsCard(
            title: L10n.s("İndirmeler", "Downloads", "Загрузки"),
            symbol: "arrow.down",
            trailing: store.activeCount == 0 ? nil : AnyView(
                Text(L10n.s("\(store.activeCount) indirme sürüyor", "\(store.activeCount) downloading", "Загрузок: \(store.activeCount)"))
                    .font(.app(.caption, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(height: 24)
            )
        ) {
            VStack(spacing: 4) {
                ForEach(store.displayItems) { TorrentRow(store: store, item: $0) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var emptyState: some View {
        let shape = RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)

        return VStack(spacing: 8) {
            Image(systemName: "arrow.down")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.appAccent)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color.appAccent.opacity(0.14)))
                .padding(.bottom, 4)
            Text(L10n.s("Henüz indirme yok", "No downloads yet", "Загрузок пока нет"))
                .font(.app(size: 17, weight: .semibold))
            Text(L10n.s("Yukarıya bağlantı yapıştır ya da .torrent dosyasını buraya bırak.",
                        "Paste a link above, or drop a .torrent file here.",
                        "Вставьте ссылку выше или перетащите сюда .torrent-файл."))
                .font(.app(.body))
                .foregroundStyle(.secondary)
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
}

// MARK: - Edge panel

/// The edge rail's torrent widget: paste a link, watch the downloads.
struct PanelTorrentView: View {
    @State private var store = TorrentStore.shared
    @State private var isDropTarget = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                panelHeader(
                    symbol: "arrow.down.circle",
                    title: "Torrent",
                    subtitle: store.activeCount == 0
                        ? L10n.s("Bağlantıyı yapıştır, başlasın", "Paste a link to start", "Вставьте ссылку")
                        : L10n.s("\(store.activeCount) indirme sürüyor", "\(store.activeCount) downloading", "Загрузок: \(store.activeCount)"),
                    tint: .appAccent
                )
                if store.hasUnfinishedVideos {
                    let title = L10n.s("Kalan videoların çözünürlüğü", "Resolution of the remaining videos",
                                       "Разрешение оставшихся видео")
                    Menu {
                        ForEach(YouTubeVideo.heights, id: \.self) { height in
                            Button("\(height)p") { store.setUnfinishedVideos(height: height) }
                        }
                    } label: { PageHeaderIcon(symbol: "tv") }
                        .menuStyle(.button)
                        .menuIndicator(.hidden)
                        .buttonStyle(.pressScale)
                        .fixedSize()
                        .help(title)
                        .accessibilityLabel(title)
                }
                if !store.items.isEmpty {
                    PageHeaderIconButton(
                        symbol: store.hasActive ? "pause.fill" : "play.fill",
                        title: store.hasActive
                            ? L10n.s("Hepsini durdur", "Pause all", "Приостановить все")
                            : L10n.s("Hepsini başlat", "Resume all", "Возобновить все"),
                        action: store.hasActive ? store.pauseAll : store.resumeAll
                    )
                }
                PageHeaderIconButton(
                    symbol: "doc.badge.plus",
                    title: L10n.s("Torrent dosyası seç", "Choose a torrent file", "Выбрать torrent-файл"),
                    action: store.chooseTorrentFile
                )
            }

            TorrentLinkField(store: store)
            if let message = store.message {
                Text(message).font(.app(size: 11)).foregroundStyle(SystemPalette.warning)
            }

            if store.items.isEmpty {
                PageEmptyState(
                    symbol: "arrow.down",
                    title: L10n.s("Henüz indirme yok", "No downloads yet", "Загрузок пока нет"),
                    message: L10n.s(".torrent dosyasını buraya da bırakabilirsin.",
                                    "You can also drop a .torrent file here.",
                                    "Можно перетащить сюда .torrent-файл.")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(store.displayItems) { item in
                            TorrentRow(store: store, item: item, compact: true)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .edgePanelContentFrame()
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $isDropTarget) { store.handleDrop($0) }
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                    .strokeBorder(Color.appAccent, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .padding(6).allowsHitTesting(false)
            }
        }
    }
}
