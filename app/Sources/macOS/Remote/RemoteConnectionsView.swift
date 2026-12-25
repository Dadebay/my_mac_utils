import AppKit
import GlassDoKit
import SwiftUI

private enum RemoteText {
    static var servers: String { L10n.s("Sunucular", "Servers", "Серверы") }
    static var add: String { L10n.s("Yeni", "New", "Новый") }
    static var search: String { L10n.s("Sunucu ara", "Search servers", "Поиск серверов") }
    static var history: String { L10n.s("Geçmiş", "History", "История") }
    static var snippets: String { L10n.s("Parçacıklar", "Snippets", "Команды") }
    static var edit: String { L10n.s("Düzenle", "Edit", "Изменить") }
    static var ssh: String { L10n.s("SSH ile Bağlan", "Connect with SSH", "Подключиться по SSH") }
    static var sftp: String { L10n.s("SFTP ile Bağlan", "Connect with SFTP", "Подключиться по SFTP") }
    static var newSSH: String { L10n.s("Yeni SSH", "New SSH", "Новый SSH") }
    static var newSFTP: String { L10n.s("Yeni SFTP", "New SFTP", "Новый SFTP") }
    static var openTerminal: String { L10n.s("Terminal Aç", "Open Terminal", "Открыть терминал") }
    static var openSFTP: String { L10n.s("SFTP Aç", "Open SFTP", "Открыть SFTP") }
    static var selectServer: String { L10n.s("Sunucu seç", "Select a server", "Выберите сервер") }
    static var ready: String { L10n.s("Bağlantıya hazır", "Ready to connect", "Готов к подключению") }
    static var address: String { L10n.s("Adres", "Address", "Адрес") }
    static var user: String { L10n.s("Kullanıcı", "User", "Пользователь") }
    static var authentication: String { L10n.s("Kimlik doğrulama", "Authentication", "Аутентификация") }
    static var privateKey: String { L10n.s("Özel anahtar", "Private key", "Закрытый ключ") }
    static var passwordOrAgent: String { L10n.s("Parola veya SSH agent", "Password or SSH agent", "Пароль или SSH-агент") }
    static var unspecified: String { L10n.s("Belirtilmedi", "Not set", "Не задан") }
    static var delete: String { L10n.s("Sil", "Delete", "Удалить") }
    static var cancel: String { L10n.s("Vazgeç", "Cancel", "Отмена") }
    static var save: String { L10n.s("Kaydet", "Save", "Сохранить") }
    static var error: String { L10n.s("Hata", "Error", "Ошибка") }
    static var done: String { L10n.s("Tamam", "OK", "ОК") }
    static var closeSession: String { L10n.s("Oturumu kapat", "Close session", "Закрыть сеанс") }
    static var addServer: String { L10n.s("Sunucu Ekle", "Add Server", "Добавить сервер") }
    static var editServer: String { L10n.s("Sunucuyu Düzenle", "Edit Server", "Изменить сервер") }
    static var name: String { L10n.s("Ad", "Name", "Имя") }
    static var port: String { L10n.s("Port", "Port", "Порт") }
    static var group: String { L10n.s("Grup", "Group", "Группа") }
    static var newPassword: String { L10n.s("Yeni parola (boşsa değişmez)", "New password (leave blank to keep)", "Новый пароль (пусто — без изменений)") }
    static var keyFile: String { L10n.s("Özel anahtar dosyası", "Private key file", "Файл закрытого ключа") }
    static var choose: String { L10n.s("Seç…", "Choose…", "Выбрать…") }
    static var agentForwarding: String { L10n.s("SSH agent yönlendirme", "Forward SSH agent", "Перенаправлять SSH-агент") }
    static var portForwarding: String { L10n.s("Port Yönlendirme", "Port Forwarding", "Проброс портов") }
    static var kind: String { L10n.s("Tür", "Type", "Тип") }
    static var local: String { L10n.s("Yerel", "Local", "Локальный") }
    static var remote: String { L10n.s("Uzak", "Remote", "Удалённый") }
    static var dynamic: String { L10n.s("Dinamik", "Dynamic", "Динамический") }
    static var bindAddress: String { L10n.s("Bağlama adresi", "Bind address", "Адрес привязки") }
    static var listenPort: String { L10n.s("Dinlenen port", "Listen port", "Порт прослушивания") }
    static var targetAddress: String { L10n.s("Hedef adres", "Target host", "Целевой адрес") }
    static var targetPort: String { L10n.s("Hedef port", "Target port", "Целевой порт") }
    static var addForward: String { L10n.s("Yönlendirme Ekle", "Add Forward", "Добавить проброс") }
}

struct RemoteConnectionsView: View {
    private enum SecretKind { case password, keyPassphrase }
    @State private var store = RemoteHostStore.shared
    @State private var sessions = RemoteSessions.shared
    @State private var selectedHostID: String?
    @State private var search = ""
    @State private var editingHost: RemoteHost?
    @State private var confirmDelete = false
    @State private var pendingSecret: SecretKind?
    @State private var showingHistory = false
    @State private var showingSnippets = false
    @State private var errorText: String?
    @State private var hoveredHostID: String?
    @FocusState private var searchFocused: Bool
    @FocusState private var listFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var filteredHosts: [RemoteHost] {
        store.hosts.filter {
            search.isEmpty || $0.displayName.localizedCaseInsensitiveContains(search)
                || $0.address.localizedCaseInsensitiveContains(search)
                || $0.group.localizedCaseInsensitiveContains(search)
                || $0.tags.contains(where: { $0.localizedCaseInsensitiveContains(search) })
        }.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    private var selectedHost: RemoteHost? { store.hosts.first { $0.id == selectedHostID } }

    var body: some View {
        VStack(spacing: 0) {
            header
            HSplitView {
                hostSidebar
                    .frame(minWidth: 190, idealWidth: 250, maxWidth: 360)
                terminalArea
                    .frame(minWidth: 290, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .pageSubtitle("SSH · SFTP")
        .onAppear {
            store.reload()
            if selectedHostID == nil {
                // Başka sayfadan dönünce açık terminalin sunucusunu koru.
                // İlk satırı seçmek, terminal ile üstteki adresi farklı gösteriyordu.
                selectedHostID = filteredHosts.first { $0.id == sessions.selected?.host.id }?.id
                    ?? filteredHosts.first?.id
            }
        }
        .sheet(item: $editingHost) { host in
            RemoteHostEditor(host: host) { edited, password in
                try store.upsert(edited, password: password)
                selectedHostID = edited.id
            }
        }
        .sheet(isPresented: $showingHistory) { RemoteHistoryView() }
        .sheet(isPresented: $showingSnippets) { RemoteSnippetsView() }
        .confirmationDialog(L10n.s("Sunucu silinsin mi?", "Delete this server?", "Удалить этот сервер?"), isPresented: $confirmDelete) {
            Button(RemoteText.delete, role: .destructive) {
                guard let selectedHostID else { return }
                do {
                    try store.remove(selectedHostID)
                    self.selectedHostID = filteredHosts.first?.id
                } catch { errorText = error.localizedDescription }
            }
        } message: {
            Text(L10n.s(
                "Bu sunucunun GlassDo kaydı ve kayıtlı parolası silinir. Termius verileri etkilenmez.",
                "This removes the server and its saved password from GlassDo. Termius data stays intact.",
                "Сервер и пароль будут удалены из GlassDo. Данные Termius сохранятся."
            ))
        }
        .confirmationDialog(L10n.s("Gizli bilgi oturuma gönderilsin mi?", "Send the saved secret to this session?", "Отправить секрет в сеанс?"), isPresented: Binding(
            get: { pendingSecret != nil }, set: { if !$0 { pendingSecret = nil } }
        )) {
            Button(L10n.s("Gönder", "Send", "Отправить")) { sendSavedSecret() }
        } message: {
            Text(L10n.s(
                "Yalnızca SSH veya SFTP parola isterken gönder. Oturumda başka bir komut açıksa parola o komuta yazılır.",
                "Send only when SSH or SFTP asks for a password. Otherwise it may be typed into another command.",
                "Отправляйте только при запросе пароля SSH или SFTP: иначе он попадёт в другую команду."
            ))
        }
        .alert(RemoteText.error, isPresented: Binding(
            get: { errorText != nil }, set: { if !$0 { errorText = nil } }
        )) {
            Button(RemoteText.done, role: .cancel) { errorText = nil }
        } message: {
            Text(errorText ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(RemoteText.servers)
                .font(.app(size: 24, weight: .semibold))
                .fixedSize()
            Text(L10n.s(
                "\(store.hosts.count) sunucu · \(sessions.sessions.count) açık oturum",
                "\(store.hosts.count) servers · \(sessions.sessions.count) open sessions",
                "\(store.hosts.count) серверов · \(sessions.sessions.count) открытых сеансов"
            ))
            .font(.app(.caption, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)

            Spacer(minLength: 0)

            PageHeaderIconButton(symbol: "clock.arrow.circlepath", title: RemoteText.history) { showingHistory = true }
            PageHeaderIconButton(symbol: "text.book.closed", title: RemoteText.snippets) { showingSnippets = true }
            Button { editingHost = RemoteHost() } label: {
                PageButtonLabel(title: RemoteText.add, symbol: "plus")
            }
            .buttonStyle(.pressScale)
            .help(RemoteText.addServer)
            .accessibilityLabel(RemoteText.addServer)
        }
        .pageHeader()
    }

    private var hostSidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.tertiary)
                TextField(RemoteText.search, text: $search)
                    .textFieldStyle(.plain)
                    .font(.app(size: 12.5))
                    .focused($searchFocused)
                    .onExitCommand { search = "" }
            }
            .padding(.horizontal, 10)
            .frame(height: PageHeaderControlSurface.height)
            .background { PageHeaderControlSurface(isFocused: searchFocused) }
            .padding(12)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredHosts) { hostRow($0) }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
                // Satıra tıklanınca liste odak alıyor; ok tuşlarıyla gezilebiliyor.
                .focusable()
                .focusEffectDisabled()
                .focused($listFocused)
                .onMoveCommand(perform: moveSelection)
                .onChange(of: selectedHostID) { _, id in
                    if listFocused, let id { proxy.scrollTo(id) }
                }
            }
            .overlay(alignment: .top) {
                if filteredHosts.isEmpty, !search.isEmpty {
                    Text(L10n.s("Sunucu bulunamadı", "No matching server", "Сервер не найден"))
                        .font(.app(.body))
                        .foregroundStyle(.secondary)
                        .padding(.top, 12)
                }
            }

            if let loadError = store.loadError {
                Text(loadError)
                    .font(.app(size: 11))
                    .foregroundStyle(SystemPalette.danger)
                    .padding(12)
            }
        }
    }

    private func hostRow(_ host: RemoteHost) -> some View {
        let isSelected = selectedHostID == host.id
        let hasSession = sessions.sessions.contains { $0.host.id == host.id }
        let shape = RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)

        return Button {
            selectedHostID = host.id
            listFocused = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "server.rack")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.appAccent : Color.secondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill((isSelected ? Color.appAccent : Color.secondary).opacity(0.14)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(host.displayName).font(.app(size: 13, weight: .medium)).lineLimit(1)
                    Text([host.username, host.address].filter { !$0.isEmpty }.joined(separator: "@"))
                        .font(.app(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if !host.group.isEmpty {
                        Text(host.group).font(.app(size: 10)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if hasSession {
                    Circle().fill(SystemPalette.positive).frame(width: 7, height: 7)
                        .help(L10n.s("Açık oturum", "Open session", "Открытый сеанс"))
                        .accessibilityLabel(L10n.s("Açık oturum", "Open session", "Открытый сеанс"))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background {
                if isSelected {
                    shape.fill(AppShellPalette.selected(colorScheme))
                        .overlay { shape.strokeBorder(Color.appAccent.opacity(0.20), lineWidth: 0.7) }
                } else if hoveredHostID == host.id {
                    shape.fill(Color.primary.opacity(0.045))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture(count: 2).onEnded { open(host, kind: .ssh) })
        .onHover { inside in
            if inside { hoveredHostID = host.id } else if hoveredHostID == host.id { hoveredHostID = nil }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            Button(RemoteText.ssh) { open(host, kind: .ssh) }
            Button(RemoteText.sftp) { open(host, kind: .sftp) }
            Divider()
            Button(RemoteText.edit) { editingHost = host }
        }
    }

    private func moveSelection(_ direction: MoveCommandDirection) {
        let hosts = filteredHosts
        guard direction == .up || direction == .down, !hosts.isEmpty else { return }
        guard let index = hosts.firstIndex(where: { $0.id == selectedHostID }) else {
            selectedHostID = hosts[0].id
            return
        }
        let next = index + (direction == .down ? 1 : -1)
        if hosts.indices.contains(next) { selectedHostID = hosts[next].id }
    }

    private var terminalArea: some View {
        VStack(spacing: 0) {
            // Oturum yokken sunucunun kimliği ve düğmeleri alttaki kartta.
            if sessions.selected != nil {
                sessionBar
                hairline
            }
            if !sessions.sessions.isEmpty {
                sessionTabs
                hairline
            }

            if let session = sessions.selected {
                RemoteTerminalSurface(session: session)
                    .id(session.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let host = selectedHost {
                ScrollView {
                    hostCard(host).padding(16)
                }
            } else {
                PageEmptyState(symbol: "server.rack", title: RemoteText.selectServer, message: L10n.s(
                    "Soldan sunucu seç veya Yeni ile kayıt ekle.",
                    "Choose a server on the left, or add one with New.",
                    "Выберите сервер слева или добавьте новый."
                ))
            }
        }
    }

    private var hairline: some View {
        Rectangle()
            .fill(AppShellPalette.hairline(colorScheme))
            .frame(height: 1)
    }

    private var sessionBar: some View {
        HStack(spacing: 8) {
            if let host = selectedHost {
                VStack(alignment: .leading, spacing: 2) {
                    Text(host.displayName).font(.app(size: 13, weight: .semibold)).lineLimit(1)
                    Text("\(host.username.isEmpty ? RemoteText.unspecified : host.username) · \(host.address):\(String(host.port))")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                Button { open(host, kind: .ssh) } label: {
                    PageButtonLabel(title: "SSH", symbol: "plus")
                }
                .buttonStyle(.pressScale)
                .keyboardShortcut(.return, modifiers: .command)
                .help(RemoteText.newSSH)
                .accessibilityLabel(RemoteText.newSSH)
                Button { open(host, kind: .sftp) } label: {
                    PageButtonLabel(title: "SFTP", symbol: "plus", isPrimary: false)
                }
                .buttonStyle(.pressScale)
                .help(RemoteText.newSFTP)
                .accessibilityLabel(RemoteText.newSFTP)
                hostMenu(host)
            } else {
                Text(RemoteText.selectServer).font(.app(size: 13, weight: .semibold))
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func hostMenu(_ host: RemoteHost) -> some View {
        Menu {
            Button(RemoteText.edit) { editingHost = host }
            Button(L10n.s("Kayıtlı Parolayı Oturuma Gönder", "Send Saved Password to Session", "Отправить пароль в сеанс")) { pendingSecret = .password }
                .disabled(sessions.selected?.host.id != host.id)
            if host.identityKeyID != nil {
                Button(L10n.s("Anahtar Parolasını Oturuma Gönder", "Send Key Passphrase to Session", "Отправить пароль ключа в сеанс")) { pendingSecret = .keyPassphrase }
                    .disabled(sessions.selected?.host.id != host.id)
            }
            Divider()
            Button(RemoteText.delete, role: .destructive) { confirmDelete = true }
        } label: {
            PageHeaderIcon(symbol: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.s("Diğer işlemler", "More actions", "Другие действия"))
        .accessibilityLabel(L10n.s("Diğer işlemler", "More actions", "Другие действия"))
    }

    private var sessionTabs: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(sessions.sessions) { sessionTab($0) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .scrollIndicators(.hidden)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func sessionTab(_ session: RemoteSession) -> some View {
        let isSelected = sessions.selectedID == session.id
        let shape = RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)

        return HStack(spacing: 6) {
            Button {
                sessions.selectedID = session.id
                selectedHostID = session.host.id
            } label: {
                Label(session.title, systemImage: session.kind == .ssh ? "terminal" : "folder")
                    .font(.app(size: 11.5, weight: .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            Button {
                sessions.close(session.id)
                if let selected = sessions.selected { selectedHostID = selected.host.id }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(RemoteText.closeSession)
            .accessibilityLabel("\(RemoteText.closeSession): \(session.title)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: 26)
        .background {
            if isSelected {
                shape.fill(AppShellPalette.selected(colorScheme))
                    .overlay { shape.strokeBorder(Color.appAccent.opacity(0.20), lineWidth: 0.7) }
            } else {
                shape.fill(Color.primary.opacity(0.045))
            }
        }
    }

    private func hostCard(_ host: RemoteHost) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "server.rack")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.appAccent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.appAccent.opacity(0.14)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(host.displayName).font(.app(size: 19, weight: .semibold)).lineLimit(1)
                    Text(RemoteText.ready).font(.app(.caption, weight: .medium)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                hostMenu(host)
            }

            VStack(spacing: 0) {
                infoRow(RemoteText.address, "\(host.address):\(String(host.port))", isMonospaced: true)
                SettingsRowDivider()
                infoRow(RemoteText.user, host.username.isEmpty ? RemoteText.unspecified : host.username)
                SettingsRowDivider()
                infoRow(
                    RemoteText.authentication,
                    host.identityKeyID != nil || host.identityFile != nil ? RemoteText.privateKey : RemoteText.passwordOrAgent
                )
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { connectButtons(host) }
                VStack(alignment: .leading, spacing: 8) { connectButtons(host) }
            }

            Text(L10n.s("Sunucuya çift tıklayarak da bağlanabilirsin.", "Double-click a server to connect.", "Дважды нажмите на сервер для подключения."))
                .font(.app(.caption))
                .foregroundStyle(.secondary)
        }
        .dashboardCard()
    }

    @ViewBuilder
    private func connectButtons(_ host: RemoteHost) -> some View {
        Button { open(host, kind: .ssh) } label: {
            PageButtonLabel(title: RemoteText.openTerminal, symbol: "terminal")
        }
        .buttonStyle(.pressScale)
        .keyboardShortcut(.return, modifiers: .command)
        Button { open(host, kind: .sftp) } label: {
            PageButtonLabel(title: RemoteText.openSFTP, symbol: "folder", isPrimary: false)
        }
        .buttonStyle(.pressScale)
    }

    private func infoRow(_ label: String, _ value: String, isMonospaced: Bool = false) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(value)
                .font(isMonospaced ? .system(.body, design: .monospaced) : .app(.headline))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .font(.app(.headline))
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func open(_ host: RemoteHost, kind: RemoteSession.Kind) {
        do {
            try sessions.open(host, kind: kind)
            selectedHostID = host.id
        }
        catch { errorText = error.localizedDescription }
    }

    private func sendSavedSecret() {
        defer { pendingSecret = nil }
        do {
            guard let session = sessions.selected, session.host.id == selectedHostID else { return }
            guard session.terminal.process.running else {
                errorText = L10n.s("Oturum artık açık değil.", "The session is no longer open.", "Сеанс уже закрыт.")
                return
            }
            let secret: String?
            switch pendingSecret {
            case .password:
                secret = try RemoteCredentialStore.password(for: session.host.id)
            case .keyPassphrase:
                secret = try session.host.identityKeyID.flatMap { try RemoteCredentialStore.keyPassphrase(for: $0) }
            case nil:
                return
            }
            guard let secret else {
                errorText = L10n.s("Bu sunucu için ilgili kayıtlı parola yok.", "No matching saved password for this server.", "Для этого сервера нет сохранённого пароля.")
                return
            }
            let bytes = Array((secret + "\r").utf8)
            session.terminal.process.send(data: bytes[...])
        } catch { errorText = error.localizedDescription }
    }
}

private struct RemoteHostEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var host: RemoteHost
    @State private var password = ""
    @State private var errorText: String?
    let onSave: (RemoteHost, String?) throws -> Void

    init(host: RemoteHost, onSave: @escaping (RemoteHost, String?) throws -> Void) {
        _host = State(initialValue: host)
        self.onSave = onSave
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(host.address.isEmpty ? RemoteText.addServer : RemoteText.editServer)
                .font(.app(size: 24, weight: .semibold))
            Form {
                TextField(RemoteText.name, text: $host.label)
                TextField(RemoteText.address, text: $host.address)
                TextField(RemoteText.user, text: $host.username)
                TextField(RemoteText.port, value: $host.port, format: .number)
                TextField(RemoteText.group, text: $host.group)
                SecureField(RemoteText.newPassword, text: $password)
                HStack {
                    TextField(RemoteText.keyFile, text: Binding(
                        get: { host.identityFile ?? "" },
                        set: { host.identityFile = $0.isEmpty ? nil : $0 }
                    ))
                    Button(RemoteText.choose) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = false
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK { host.identityFile = panel.url?.path }
                    }
                }
                Toggle(RemoteText.agentForwarding, isOn: $host.agentForward)
                Section(RemoteText.portForwarding) {
                    ForEach($host.forwards) { $forward in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Picker(RemoteText.kind, selection: $forward.kind) {
                                    Text(RemoteText.local).tag(RemoteForward.Kind.local)
                                    Text(RemoteText.remote).tag(RemoteForward.Kind.remote)
                                    Text(RemoteText.dynamic).tag(RemoteForward.Kind.dynamic)
                                }
                                Button(role: .destructive) {
                                    host.forwards.removeAll { $0.id == forward.id }
                                } label: { Image(systemName: "trash") }
                            }
                            HStack {
                                TextField(RemoteText.bindAddress, text: $forward.bindAddress)
                                TextField(RemoteText.listenPort, value: $forward.localPort, format: .number)
                            }
                            if forward.kind != .dynamic {
                                HStack {
                                    TextField(RemoteText.targetAddress, text: $forward.targetHost)
                                    TextField(RemoteText.targetPort, value: $forward.targetPort, format: .number)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Button(RemoteText.addForward) {
                        host.forwards.append(RemoteForward(kind: .local, localPort: 8080, targetHost: "127.0.0.1", targetPort: 80))
                    }
                }
            }
            if let errorText { Text(errorText).foregroundStyle(.red).font(.app(size: 11)) }
            HStack {
                Spacer()
                Button(RemoteText.cancel) { dismiss() }
                Button(RemoteText.save) {
                    do {
                        try onSave(host, password.isEmpty ? nil : password)
                        dismiss()
                    } catch { errorText = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 620, height: 540)
    }
}
