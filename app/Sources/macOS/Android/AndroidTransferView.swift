import SwiftUI
import UniformTypeIdentifiers
import GlassDoKit

/// Android telefon sayfası: cihazı tanır ve dosyalarını gezdirir.
///
/// Dosya erişimi `adb` üzerinden (bkz. `AndroidFileService`). Telefonun
/// hangi modda bağlı olduğu en üstte duruyor — yanlış moddayken boş bir
/// dosya listesi göstermek kullanıcıyı uygulamanın bozuk olduğuna
/// inandırırdı.
struct AndroidTransferView: View {
    @State private var monitor = AndroidDeviceMonitor.shared
    /// Her cihaz için ayrı gezgin: telefon değişince liste sıfırlanmalı.
    @State private var browsers: [String: AndroidBrowserModel] = [:]

    var body: some View {
        Group {
            if monitor.isUnavailable {
                message(
                    symbol: "exclamationmark.triangle",
                    title: L10n.androidUSBUnavailableTitle,
                    detail: L10n.androidUSBUnavailableDetail
                )
            } else if let device = monitor.devices.first {
                deviceScreen(device)
            } else {
                emptyState
            }
        }
        .onAppear { monitor.start() }
        .onDisappear { monitor.stop() }
        .confirmationDialog(
            browsers[monitor.devices.first?.serial ?? ""]?.pendingDelete
                .map { L10n.androidDeleteConfirm($0.name) } ?? "",
            isPresented: Binding(
                get: { browsers[monitor.devices.first?.serial ?? ""]?.pendingDelete != nil },
                set: { if !$0 { browsers[monitor.devices.first?.serial ?? ""]?.pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.androidDelete, role: .destructive) {
                browsers[monitor.devices.first?.serial ?? ""]?.confirmDelete()
            }
            Button(L10n.cancel, role: .cancel) {
                browsers[monitor.devices.first?.serial ?? ""]?.pendingDelete = nil
            }
        } message: {
            Text(L10n.androidDeleteConfirmDetail)
        }
        .pageSubtitle(monitor.devices.first?.displayName ?? L10n.androidNoDeviceTitle)
    }

    // MARK: - Cihaz ekranı

    @ViewBuilder
    private func deviceScreen(_ device: AndroidDevice) -> some View {
        // Yükseklik açıkça pencereye bağlanıyor. Bağlanmayınca yığının
        // ideal yüksekliği dosya sayısıyla büyüyor ve pencereyi aşağı
        // doğru uzatıyordu: kenar çubuğu ekrandan taşıp başlığı ile alt
        // şeridi görünmez oluyordu (kullanıcı bildirdi).
        VStack(spacing: 0) {
            deviceHeader(device)
            if canBrowse(device), let serial = device.serial {
                internetNotice(serial: serial)
            }

            Divider().opacity(0.4)

            if device.isApple {
                IPhoneTransferView(deviceName: device.displayName)
            } else if !AndroidFileService.isAvailable {
                message(
                    symbol: "wrench.and.screwdriver",
                    title: L10n.androidAdbMissingTitle,
                    detail: L10n.androidAdbMissing
                )
            } else if !device.hasDebugging {
                message(
                    symbol: "lock",
                    title: L10n.androidDebuggingNeededTitle,
                    detail: L10n.androidDebuggingNeededDetail
                )
            } else if let serial = device.serial {
                browser(for: serial)
            } else {
                message(
                    symbol: "questionmark.circle",
                    title: L10n.androidNoSerialTitle,
                    detail: L10n.androidNoSerialDetail
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Telefonun internetini aç/kapat. Açıklaması kapalıyken ipucunda,
    /// açılınca ya da hata olunca `internetNotice` satırında duruyor: nadiren
    /// kullanılan bir anahtar dosyaların üstünde sürekli bir bant tutmasın.
    private func internetToggle(serial: String) -> some View {
        let internet = PhoneInternet.shared
        return HStack(spacing: 8) {
            if internet.isBusy { ProgressView().controlSize(.small) }
            Text(L10n.s("USB internet", "USB internet", "USB-интернет"))
                .font(.app(.body))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityHidden(true)
            Toggle(L10n.phoneInternetTitle, isOn: Binding(
                get: { internet.activeSerial == serial },
                set: { on in
                    if on {
                        _Concurrency.Task { await internet.turnOn(serial: serial) }
                    } else {
                        internet.turnOff()
                    }
                }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
            .disabled(internet.isBusy)
            .accessibilityHint(L10n.phoneInternetOffDetail)
        }
        .help("\(L10n.phoneInternetTitle)\n\(L10n.phoneInternetOffDetail)")
    }

    @ViewBuilder
    private func internetNotice(serial: String) -> some View {
        let internet = PhoneInternet.shared
        if internet.errorMessage != nil || internet.activeSerial == serial {
            let text = internet.errorMessage
                ?? "\(L10n.phoneInternetOnDetail) \(L10n.phoneInternetOffDetail)"
            HStack(spacing: 7) {
                Image(systemName: internet.errorMessage == nil ? "network" : "exclamationmark.triangle.fill")
                    .foregroundStyle(internet.errorMessage == nil ? Color.green : SystemPalette.warning)
                Text(text)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(text)
                Spacer(minLength: 0)
            }
            .font(.app(.micro))
            .padding(.horizontal, 14)
            .padding(.bottom, 9)
        }
    }

    private func browser(for serial: String) -> some View {
        let model = browsers[serial] ?? {
            let created = AndroidBrowserModel(serial: serial)
            // Görünüm kurulurken durum sözlüğünü değiştirmek SwiftUI'da
            // aynı karede yeniden çizim uyarısı veriyor; bir sonraki tura
            // bırakılıyor.
            DispatchQueue.main.async {
                browsers[serial] = created
                created.load()
            }
            return created
        }()
        return AndroidFileBrowser(model: model)
            .id(serial)
    }

    private func deviceHeader(_ device: AndroidDevice) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "iphone.gen3")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(Color.appAccent)
                .frame(width: 26)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(device.displayName)
                    .font(.app(.title, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                if !device.isApple {
                    HStack(spacing: 8) {
                        badge(on: device.hasFileTransfer, text: L10n.androidBadgeFileTransfer)
                        badge(on: device.hasDebugging, text: L10n.androidBadgeDebugging)
                    }
                }
            }

            Spacer(minLength: 12)

            if canBrowse(device), let serial = device.serial {
                internetToggle(serial: serial)
            }

            // Depolama en sık sorulan şey: ne kadar yer var, ne kadar
            // dolabilir. Rakam ve çubuk birlikte — çubuk oranı bir
            // bakışta, rakam kesin değeri veriyor.
            if let storage = browsers[device.serial ?? ""]?.storage {
                Divider().frame(height: 30).opacity(0.4)
                storageSummary(storage)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private func canBrowse(_ device: AndroidDevice) -> Bool {
        !device.isApple && AndroidFileService.isAvailable && device.hasDebugging
    }

    private func storageSummary(_ storage: AndroidStorage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(SystemFormat.bytes(storage.free))
                    .font(.app(.body, weight: .semibold))
                    .monospacedDigit()
                Text(L10n.androidStorageFreeSuffix)
                    .font(.app(.body))
                    .foregroundStyle(.secondary)
            }

            // Çubuk dolu oranı gösteriyor; dolu kısım doldukça kızarıyor.
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule()
                        .fill(storage.usedFraction > 0.9 ? Color.red : Color.appAccent)
                        .frame(width: max(geo.size.width * storage.usedFraction, 3))
                }
            }
            .frame(height: 4)

            Text(L10n.androidStorageUsedOfTotal(
                SystemFormat.bytes(storage.used), SystemFormat.bytes(storage.total)
            ))
            .font(.app(.micro))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        // Çubuk metnin genişliğini alıyor, satırın kalanını değil.
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }

    private func badge(on: Bool, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: on ? "checkmark.circle.fill" : "xmark.circle")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(on ? Color.green : Color.secondary)
            Text(text)
                .font(.app(.micro))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Durum ekranları

    /// Durum ekranları kaydırılabilir bir kabın içinde.
    ///
    /// Sarmalayan görünüm olmadan sayfanın *en küçük* yüksekliği patlıyor:
    /// `fixedSize(vertical:)` taşıyan bir metin, minimum ölçülürken sıfır
    /// genişlik önerisiyle kelime kelime sarılıyor ve yüzlerce piksellik
    /// bir alt sınır bildiriyor. Pencere `.windowResizability(.contentMinSize)`
    /// ile kurulu olduğundan bu alt sınır pencereye dayatılıyor; pencere
    /// büyüyemeyince içerik iki ucundan kırpılıyor — kenar çubuğunun
    /// başlığı üstte, ilerleme şeridi altta kayboluyordu.
    ///
    /// `ScrollView`'ın kendi minimumu küçük olduğu için zincir orada
    /// kesiliyor. Sayfanın geri kalanı (Genel Bakış, Ağ, Ayarlar, Raf)
    /// zaten aynı deseni kullanıyor.
    private func stateScreen<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            content()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        stateScreen {
        VStack(spacing: 14) {
            Image(systemName: "cable.connector")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Color.appAccent)
                .frame(width: 70, height: 70)
                .background(Color.appAccent.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 18))

            Text(L10n.androidNoDeviceTitle)
                .font(.app(size: 21, weight: .semibold))

            Text(L10n.androidNoDeviceDetail)
                .font(.app(.bodyLarge))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                // Genişlik önce sınırlanıyor, sarma ölçümü sonra.
                .frame(maxWidth: 380)
                .fixedSize(horizontal: false, vertical: true)
        }
        }
    }

    private func message(symbol: String, title: String, detail: String) -> some View {
        stateScreen {
            VStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(Color.appAccent)
                    .frame(width: 66, height: 66)
                    .background(Color.appAccent.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 16))
                Text(title).font(.app(size: 21, weight: .semibold))
                Text(detail)
                    .font(.app(.bodyLarge))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
    }
}

// MARK: - Dosya gezgini

private struct AndroidFileBrowser: View {
    @Bindable var model: AndroidBrowserModel
    @State private var isDropTarget = false
    /// Yerleşim tercihi kalıcı: fotoğraf klasörlerinde ızgara, belge
    /// klasörlerinde liste isteniyor ve seçim her açılışta sıfırlanmamalı.
    @AppStorage("android.browser.usesGrid") private var usesGrid = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if model.isSelecting { selectionBar }

            if let error = model.errorMessage {
                errorBar(error)
            }

            if let status = model.statusMessage {
                statusBar(status)
            }

            Divider().opacity(0.4)

            ZStack {
                fileList

                if model.isLoading, model.files.isEmpty {
                    ProgressView().controlSize(.small)
                }
                if let busy = model.busyMessage {
                    busyOverlay(busy)
                }
            }
        }
        .confirmationDialog(
            L10n.s(
                "\(model.selectedPaths.count) dosya telefondan silinsin mi?",
                "Delete \(model.selectedPaths.count) files from the phone?",
                "Удалить файлов с телефона: \(model.selectedPaths.count)?"
            ),
            isPresented: $model.pendingBulkDelete,
            titleVisibility: .visible
        ) {
            Button(L10n.androidDelete, role: .destructive) { model.confirmBulkDelete() }
            Button(L10n.cancel, role: .cancel) {}
        } message: {
            Text(L10n.androidDeleteConfirmDetail)
        }
        // Finder'dan sürüklenen dosyalar bulunulan klasöre yükleniyor.
        .onDrop(of: [.fileURL], isTargeted: $isDropTarget) { providers in
            loadURLs(from: providers)
            return true
        }
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Pencere daraldıkça önce süzgeç menüye iniyor, sonra düğmeler simgeye;
    /// yol çubuğuna yer kalsın.
    private var toolbar: some View {
        ViewThatFits(in: .horizontal) {
            toolbar(compact: false)
            toolbar(compact: true)
            toolbar(compact: true).labelStyle(.iconOnly)
        }
    }

    private func toolbar(compact: Bool) -> some View {
        HStack(spacing: 8) {
            Button(action: model.goUp) {
                Image(systemName: "chevron.up")
            }
            .disabled(!model.canGoUp)
            .help(L10n.androidGoUp)
            .accessibilityLabel(L10n.androidGoUp)

            Button { model.load() } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help(L10n.androidRefresh)
            .accessibilityLabel(L10n.androidRefresh)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(model.breadcrumbs, id: \.path) { crumb in
                        Button(crumb.name) { model.load(path: crumb.path) }
                            .buttonStyle(.plain)
                            .font(.app(.body, weight: crumb.path == model.path ? .semibold : .regular))
                            .foregroundStyle(crumb.path == model.path ? .primary : .secondary)

                        if crumb.path != model.breadcrumbs.last?.path {
                            Text("/").foregroundStyle(.tertiary).font(.app(.body))
                        }
                    }
                }
            }
            .frame(minWidth: compact ? 0 : 160, idealWidth: compact ? 120 : 160)

            Text(model.mediaFilter == .all
                 ? L10n.shelfItemCount(model.files.count)
                 : "\(model.visibleFiles.count) / \(model.files.count)")
                .font(.app(.micro))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()

            if compact {
                filterPicker.pickerStyle(.menu)
            } else {
                filterPicker.pickerStyle(.segmented)
            }

            // Izgara/liste: resim klasörlerinde önizleme olmadan hangi
            // dosyanın ne olduğu anlaşılmıyor.
            Picker("", selection: $usesGrid) {
                Image(systemName: "square.grid.2x2").tag(true)
                Image(systemName: "list.bullet").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help(L10n.androidLayoutHelp)

            if !model.isSelecting {
                Button { model.isSelecting = true } label: {
                    Label(L10n.s("Seç", "Select", "Выбрать"), systemImage: "checkmark.circle")
                }
                .fixedSize()
                .help(L10n.s("Seç", "Select", "Выбрать"))

                Button(action: model.chooseFilesToUpload) {
                    Label(L10n.androidSend, systemImage: "arrow.up.doc")
                }
                .buttonStyle(.borderedProminent)
                .fixedSize()
                .help(L10n.androidSendHelp)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .disabled(model.busyMessage != nil)
    }

    private var filterPicker: some View {
        Picker(L10n.s("Dosya türü", "File type", "Тип файлов"), selection: $model.mediaFilter) {
            Text(L10n.s("Tümü", "All", "Все")).tag(AndroidMediaFilter.all)
            Label(L10n.s("Resimler", "Images", "Фото"), systemImage: "photo")
                .tag(AndroidMediaFilter.images)
                .help(L10n.s("Yalnızca resimleri göster", "Show only images", "Только изображения"))
            Label(L10n.s("Videolar", "Videos", "Видео"), systemImage: "film")
                .tag(AndroidMediaFilter.videos)
                .help(L10n.s("Yalnızca videoları göster", "Show only videos", "Только видео"))
        }
        .labelsHidden()
        .fixedSize()
        .help(L10n.s("Dosya türü", "File type", "Тип файлов"))
    }

    /// Seçim eylemleri yalnızca seçim modunda, araç çubuğunun altında.
    private var selectionBar: some View {
        HStack(spacing: 8) {
            Text(L10n.s("\(model.selectedPaths.count) seçili", "\(model.selectedPaths.count) selected", "Выбрано: \(model.selectedPaths.count)"))
                .font(.app(.body, weight: .medium)).monospacedDigit()
                .lineLimit(1)

            let allCount = model.visibleFiles.filter { !$0.isOpenable }.count
            Button(model.selectedPaths.count == allCount && allCount > 0
                ? L10n.s("Seçimi kaldır", "Deselect all", "Снять выбор")
                : L10n.s("Tümünü seç", "Select all", "Выбрать все")) {
                if model.selectedPaths.count == allCount { model.deselectAll() } else { model.selectAll() }
            }

            Spacer(minLength: 8)

            Button(L10n.cancel) { model.isSelecting = false }

            Button(role: .destructive) {
                model.pendingBulkDelete = true
            } label: {
                Label(L10n.androidDelete, systemImage: "trash")
            }
            .disabled(model.selectedPaths.isEmpty)

            Button(action: model.downloadSelected) {
                Label(L10n.s("Mac’e kaydet", "Save to Mac", "Сохранить на Mac"),
                      systemImage: "arrow.down.to.line")
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.selectedFiles.isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color.appAccent.opacity(0.10))
        .disabled(model.busyMessage != nil)
    }

    private var fileList: some View {
        ScrollView {
            Group {
                if usesGrid {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 132), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(model.visibleFiles) { file in
                            AndroidFileTile(
                                file: file,
                                thumbnail: model.thumbnails[file.path],
                                isSelecting: model.isSelecting,
                                isSelected: model.selectedPaths.contains(file.path),
                                onToggle: { model.toggleSelection(file) },
                                onOpen: { model.open(file) },
                                onDownload: { model.download(file) }
                            )
                            .draggable(containerItemID: file.path)
                            .contextMenu { fileMenu(for: file) }
                            // Önizleme yalnızca kart ekrana girince
                            // çekiliyor: klasördeki her fotoğrafı peşinen
                            // indirmek telefonu da ağı da boşuna yorardı.
                            .onAppear { model.requestThumbnail(for: file) }
                        }
                    }
                } else {
                    LazyVStack(spacing: 1) {
                        ForEach(model.visibleFiles) { file in
                            AndroidFileRow(
                                file: file,
                                isSelecting: model.isSelecting,
                                isSelected: model.selectedPaths.contains(file.path),
                                onToggle: { model.toggleSelection(file) },
                                onOpen: { model.open(file) },
                                onDownload: { model.download(file) }
                            )
                            .draggable(containerItemID: file.path)
                            .contextMenu { fileMenu(for: file) }
                        }
                    }
                }

                if model.visibleFiles.isEmpty, !model.isLoading, model.errorMessage == nil {
                    VStack(spacing: 10) {
                        Text(model.mediaFilter == .all ? L10n.androidEmptyFolder
                             : L10n.s("Bu klasörde seçilen türde dosya yok.",
                                      "No matching files in this folder.", "В этой папке нет файлов выбранного типа."))
                            .font(.app(.body))
                            .foregroundStyle(.secondary)
                        if model.mediaFilter != .all {
                            Button(L10n.s("Tüm dosyaları göster", "Show all files", "Показать все файлы")) {
                                model.mediaFilter = .all
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
            }
            .padding(8)
        }
        .dragContainer(for: AndroidDraggedFile.self) { (paths: [String]) in
            model.dragItems(for: paths)
        }
        .dragContainerSelection(Array(model.selectedPaths))
    }

    private func errorBar(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(SystemPalette.warning)
            Text(text)
                .font(.app(.micro))
                .foregroundStyle(.secondary)
                // Satır sınırı olmadan `fixedSize` en küçük yüksekliği
                // sıfır genişlikle ölçüyor: uzun bir adb hatası kelime
                // kelime sarılıp yüzlerce piksellik alt sınır bildiriyor
                // ve pencere içeriği iki ucundan kırpılıyordu.
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
                .help(text)
                .textSelection(.enabled)
            Spacer(minLength: 0)
            Button { model.dismissError() } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(SystemPalette.warning.opacity(0.12))
    }

    private func busyOverlay(_ text: String) -> some View {
        let batch = model.batch
        let current = model.transfer

        return VStack(alignment: .leading, spacing: 9) {
            // Başlık satırı: ne yapıldığı ve toplu gönderimde kaçıncı
            // dosyada olduğumuz. Tek dosyada sayaç gösterilmiyor.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(text)
                    .font(.app(.body, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 8)

                if let batch, batch.isMultiple {
                    Text(L10n.androidFileCounter(batch.index, batch.count))
                        .font(.app(.micro, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            // Çubuk toplamı gösteriyor: her dosyada sıfırlanan bir çubuk
            // on dosyalık gönderimde ilerleme hissi vermiyordu.
            if let fraction = batch?.fraction(adding: current?.done) ?? current?.fraction {
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
            } else {
                ProgressView().progressViewStyle(.linear)
            }

            // Alt satır: solda toplam, sağda süren dosyanın kendi durumu.
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if let batch, batch.totalBytes > 0 {
                    Text(L10n.androidTotalProgress(
                        SystemFormat.bytes(batch.doneBytes(adding: current?.done)),
                        SystemFormat.bytes(batch.totalBytes)
                    ))
                    .font(.app(.micro))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                }

                Spacer(minLength: 6)

                if let current, let total = current.total, batch?.isMultiple == true {
                    Text(current.done.map {
                        "\(SystemFormat.bytes($0)) / \(SystemFormat.bytes(total))"
                    } ?? SystemFormat.bytes(total))
                        .font(.app(.micro))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                } else if batch == nil || batch?.totalBytes == 0,
                          let current, let total = current.total {
                    Text(current.done.map {
                        "\(SystemFormat.bytes($0)) / \(SystemFormat.bytes(total))"
                    } ?? SystemFormat.bytes(total))
                        .font(.app(.micro))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            // Toplu gönderimde sıradaki dosyanın adı; başlık satırı
            // "3 / 10" ile dolu olduğu için ad buraya düşüyor.
            if let current, batch?.isMultiple == true {
                Text(current.name)
                    .font(.app(.micro))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .frame(width: 300)
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.22), radius: 14, y: 4)
        }
    }

    /// Biten işin sonucu. Kurulan bir APK klasörde görünmediği için bu
    /// satır olmadan "gönderdim ama yok" izlenimi doğuyordu.
    private func statusBar(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(Color.green)
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .font(.app(.micro))
                    .foregroundStyle(.primary)
                    .lineLimit(3)
                    .help(text)
                if text.contains(".apk") || text.lowercased().contains("install")
                    || text.contains("kuruldu") || text.contains("установ") {
                    Text(L10n.androidApkHint)
                        .font(.app(.micro))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Button { model.dismissStatus() } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.green.opacity(0.12))
    }

    /// Satır ve kartın ortak menüsü: sağ tıkla ya da karttaki düğmeyle
    /// açılıyor. İndirme düğmesi yalnızca üzerine gelince çıktığı için
    /// dokunmatik olmayan yolların da bir karşılığı olmalı.
    @ViewBuilder
    private func fileMenu(for file: AndroidFile) -> some View {
        if model.selectedPaths.contains(file.path), model.selectedFiles.count > 1 {
            Button(action: model.downloadSelected) {
                Label(L10n.s("Seçilenleri Mac’e kaydet", "Save selected to Mac", "Сохранить выбранное на Mac"),
                      systemImage: "arrow.down.to.line")
            }
            Divider()
        }
        if !file.isOpenable {
            Button {
                model.download(file)
            } label: {
                Label(L10n.androidDownloadHelp, systemImage: "arrow.down.circle")
            }
        } else {
            Button {
                model.open(file)
            } label: {
                Label(L10n.androidOpenFolder, systemImage: "folder")
            }
        }

        Button {
            model.copyPath(file)
        } label: {
            Label(L10n.androidCopyPath, systemImage: "doc.on.doc")
        }

        Divider()

        Button(role: .destructive) {
            model.requestDelete(file)
        } label: {
            Label(L10n.androidDelete, systemImage: "trash")
        }
    }

    /// Sürüklenen öğelerin yollarını çözüp yüklemeye veriyor.
    private func loadURLs(from providers: [NSItemProvider]) {
        var urls: [URL] = []
        let group = DispatchGroup()

        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url { urls.append(url) }
                group.leave()
            }
        }

        group.notify(queue: .main) {
            MainActor.assumeIsolated { model.upload(urls) }
        }
    }
}

private struct AndroidFileRow: View {
    let file: AndroidFile
    let isSelecting: Bool
    let isSelected: Bool
    let onToggle: () -> Void
    let onOpen: () -> Void
    let onDownload: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 11) {
            if isSelecting, !file.isOpenable {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            }
            // İkon bir rozetin içinde: klasörle dosya arasındaki fark
            // satır listesinde tek bir küçük simgeden okunmuyordu.
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(tint.opacity(0.16))
                Image(systemName: file.isOpenable ? "folder.fill" : icon(for: file.name))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tint)
            }
            .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .font(.app(.body, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(file.modified)
                    .font(.app(.micro))
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 8)

            // Boyut sabit genişlikte ve sağa dayalı: sayılar sütun hâlinde
            // hizalanmazsa göz her satırda yeniden yer arıyor.
            Text(file.isOpenable ? "" : SystemFormat.bytes(file.size))
                .font(.app(.micro))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 70, alignment: .trailing)

            if file.isOpenable {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.quaternary)
            }

            // İndirme düğmesi yalnızca satırın üstündeyken: her satırda
            // duran bir düğme listeyi düğme tarlasına çevirirdi.
            Button(action: onDownload) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(isHovering ? 1 : 0)
            .help(L10n.androidDownloadHelp)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(isSelected ? 0.14 : isHovering ? 0.07 : 0))
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(count: isSelecting ? 1 : 2) { isSelecting ? onToggle() : onOpen() }
    }

    /// Klasörler vurgu renginde, dosyalar türüne göre: resim, video, ses
    /// ve arşivler listede birbirinden renkle ayrılıyor.
    private var tint: Color {
        if file.isOpenable { return .accentColor }
        switch (file.name as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "heic", "gif", "webp": return Color(red: 0.36, green: 0.72, blue: 0.98)
        case "mp4", "mov", "mkv", "avi", "3gp": return Color(red: 0.78, green: 0.48, blue: 0.96)
        case "mp3", "wav", "m4a", "ogg", "flac": return Color(red: 0.98, green: 0.58, blue: 0.32)
        case "zip", "rar", "7z", "tar", "gz": return Color(red: 0.92, green: 0.74, blue: 0.30)
        case "apk": return Color(red: 0.42, green: 0.80, blue: 0.52)
        case "pdf": return Color(red: 0.94, green: 0.40, blue: 0.36)
        default: return .secondary
        }
    }

    private func icon(for name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "heic", "gif", "webp": "photo"
        case "mp4", "mov", "mkv", "avi", "3gp": "film"
        case "mp3", "wav", "m4a", "ogg", "flac": "music.note"
        case "pdf": "doc.richtext"
        case "zip", "rar", "7z", "tar", "gz": "doc.zipper"
        case "apk": "shippingbox"
        case "txt", "md", "json", "xml", "csv": "doc.text"
        default: "doc"
        }
    }
}

/// Izgara görünümündeki tek kart: üstte önizleme, altında ad ve boyut.
private struct AndroidFileTile: View {
    let file: AndroidFile
    let thumbnail: NSImage?
    let isSelecting: Bool
    let isSelected: Bool
    let onToggle: () -> Void
    let onOpen: () -> Void
    let onDownload: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.06))

                if let thumbnail {
                    // Tamamı görünüyor, kırpılmıyor: telefon ekran
                    // görüntüleri dik ve dar; kareye doldurulunca üstü ile
                    // altı kesiliyor, hangi ekran olduğu anlaşılmıyordu.
                    Image(nsImage: thumbnail)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .padding(3)
                } else if file.isImage {
                    // Resim çekilene kadar bekleme göstergesi: boş bir kutu
                    // "önizleme yok" gibi okunuyordu.
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: file.isOpenable ? "folder.fill" : icon)
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(file.isOpenable ? Color.accentColor : Color.secondary)
                }

                if isSelecting, !file.isOpenable {
                    VStack {
                        HStack {
                            Spacer(minLength: 0)
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 18))
                                .foregroundStyle(isSelected ? Color.accentColor : .white.opacity(0.85))
                                .shadow(radius: 2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                } else if isHovering, !file.isOpenable {
                    VStack {
                        HStack {
                            Spacer(minLength: 0)
                            Button(action: onDownload) {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 15))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.55))
                            }
                            .buttonStyle(.plain)
                            .help(L10n.androidDownloadHelp)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                }
            }
            .frame(height: 124)
            .clipped()

            VStack(alignment: .leading, spacing: 1) {
                Text(file.name)
                    .font(.app(.micro, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(file.isOpenable ? file.modified : SystemFormat.bytes(file.size))
                    .font(.app(.micro))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.top, 6)
        }
        .padding(6)
        .background {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(isSelected ? 0.14 : isHovering ? 0.07 : 0))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: isSelected ? 2 : 0)
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(count: isSelecting ? 1 : 2) { isSelecting ? onToggle() : onOpen() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(file.name)
    }

    private var icon: String {
        switch (file.name as NSString).pathExtension.lowercased() {
        case "mp4", "mov", "mkv", "avi", "3gp": "film"
        case "mp3", "wav", "m4a", "ogg", "flac": "music.note"
        case "pdf": "doc.richtext"
        case "zip", "rar", "7z", "tar", "gz": "doc.zipper"
        case "apk": "shippingbox"
        case "txt", "md", "json", "xml", "csv": "doc.text"
        default: "doc"
        }
    }
}
