import AuthenticationServices
import GlassDoKit
import SwiftUI

/// Bağlı bütün Gmail hesaplarının tarihe göre sıralı tek listesi.
struct GmailView: View {
    @State private var store = GmailStore.shared
    /// `nil`: bütün hesaplar.
    @State private var selectedAccount: String?
    @State private var filter = GmailFilter.all
    @State private var checked: Set<String> = []
    @State private var removing: GmailAccount?
    @State private var errorText: String?
    @Environment(\.webAuthenticationSession) private var webAuthentication

    var body: some View {
        VStack(spacing: 0) {
            header
            if store.accounts.isEmpty {
                emptyState
            } else {
                HSplitView {
                    accountList
                        .frame(minWidth: 190, idealWidth: 240, maxWidth: 340)
                    messageList
                        .frame(minWidth: 290, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear { perform { try await store.open() } }
        .confirmationDialog(
            L10n.s("Hesap kaldırılsın mı?", "Remove this account?", "Удалить этот аккаунт?"),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { account in
            Button(L10n.s("Kaldır", "Remove", "Удалить"), role: .destructive) {
                if selectedAccount == account.email { selectedAccount = nil }
                perform { try await store.remove(account) }
            }
        } message: { account in
            Text(L10n.s(
                "\(account.email) GlassDo'dan kaldırılır ve erişim izni geri alınır. Maillerin silinmez.",
                "\(account.email) is removed from GlassDo and its access is revoked. Your mail stays.",
                "\(account.email) будет удалён из GlassDo, доступ отозван. Письма останутся."
            ))
        }
        .alert(L10n.s("Hata", "Error", "Ошибка"), isPresented: Binding(
            get: { errorText != nil }, set: { if !$0 { errorText = nil } }
        )) {
            Button(L10n.s("Tamam", "OK", "ОК"), role: .cancel) {}
        } message: {
            Text(errorText ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Gmail")
                .font(.app(size: 24, weight: .semibold))
                .fixedSize()
            if !store.accounts.isEmpty {
                Text(L10n.s(
                    "\(store.accounts.count) hesap · \(store.unreadCount) okunmamış",
                    "\(store.accounts.count) accounts · \(store.unreadCount) unread",
                    "Аккаунтов: \(store.accounts.count) · Непрочитанных: \(store.unreadCount)"
                ))
                .font(.app(.caption, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 0)

            if store.isRefreshing || store.isConnecting || store.isMarking {
                ProgressView().controlSize(.small)
            }
            if !store.accounts.isEmpty {
                PageHeaderIconButton(symbol: "arrow.clockwise", title: L10n.refreshLabel) {
                    perform { await store.refresh() }
                }
                .disabled(store.isRefreshing || store.isMarking)
                Button(action: connect) {
                    PageButtonLabel(title: L10n.s("Hesap Ekle", "Add Account", "Добавить аккаунт"), symbol: "plus")
                }
                .buttonStyle(.pressScale)
                .disabled(store.isConnecting)
            }
        }
        .pageHeader()
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            PageEmptyState(
                symbol: "envelope",
                title: L10n.s("Gmail hesabını bağla", "Connect your Gmail account", "Подключите аккаунт Gmail"),
                message: L10n.s(
                    "Bağladığın bütün hesapların mailleri burada tek listede görünür. GlassDo mail silmez ve göndermez.",
                    "Mail from every account you connect appears here in one list. GlassDo never deletes or sends mail.",
                    "Письма всех подключённых аккаунтов появятся здесь в одном списке. GlassDo не удаляет и не отправляет письма."
                )
            )
            .fixedSize(horizontal: false, vertical: true)
            Button(action: connect) {
                PageButtonLabel(title: L10n.s("Google ile Bağlan", "Connect with Google", "Подключить Google"), symbol: "person.badge.plus")
            }
            .buttonStyle(.pressScale)
            .disabled(store.isConnecting)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Hesaplar

    private var accountList: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                GmailAccountRow(
                    title: L10n.s("Tüm hesaplar", "All accounts", "Все аккаунты"),
                    unread: store.unreadCount, error: nil, isSelected: selectedAccount == nil
                ) { selectedAccount = nil }

                ForEach(store.accounts) { account in
                    GmailAccountRow(
                        title: account.email,
                        unread: store.inboxes[account.email]?.unreadCount ?? 0,
                        error: store.errors[account.email],
                        isSelected: selectedAccount == account.email
                    ) { selectedAccount = account.email }
                    .contextMenu {
                        Button(L10n.s("Yeniden Bağla", "Reconnect", "Подключить снова"), action: connect)
                        Button(L10n.s("Kaldır", "Remove", "Удалить"), role: .destructive) { removing = account }
                    }
                }
            }
            .padding(12)
        }
    }

    // MARK: - Mailler

    private var messageList: some View {
        let messages = store.messages(for: selectedAccount, filter: filter)
        return VStack(spacing: 0) {
            listToolbar(unread: messages.filter(\.isUnread))
            mailScroll(messages)
        }
    }

    /// Yalnızca görünen mailler işaretleniyor: başka hesapta ya da filtrede
    /// kalan bir seçim sessizce okundu sayılmasın.
    private func listToolbar(unread: [GmailMessage]) -> some View {
        let selected = unread.filter { checked.contains($0.id) }
        let allSelected = !unread.isEmpty && selected.count == unread.count
        return VStack(alignment: .leading, spacing: 10) {
            PillPicker(
                label: L10n.s("Mail filtresi", "Mail filter", "Фильтр писем"),
                options: GmailFilter.allCases, selection: $filter
            ) { option in
                switch option {
                case .all: L10n.s("Tümü", "All", "Все")
                case .unread: L10n.s("Okunmamış", "Unread", "Непрочитанные")
                case .read: L10n.s("Okunmuş", "Read", "Прочитанные")
                }
            }
            if !unread.isEmpty {
                HStack(spacing: 8) {
                    GmailCheckbox(
                        isOn: allSelected,
                        label: L10n.s("Okunmamışları seç", "Select unread", "Выбрать непрочитанные")
                    ) {
                        checked = allSelected ? [] : Set(unread.map(\.id))
                    }
                    Text(L10n.s("Okunmamışları seç (\(unread.count))", "Select unread (\(unread.count))", "Выбрать непрочитанные (\(unread.count))"))
                        .font(.app(size: 12.5, weight: .medium))
                        .lineLimit(1)
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                    if !selected.isEmpty {
                        Button {
                            perform {
                                try await store.markRead(selected)
                                checked = []
                            }
                        } label: {
                            PageButtonLabel(
                                title: L10n.s("Okundu yap (\(selected.count))", "Mark read (\(selected.count))", "Прочитано (\(selected.count))"),
                                symbol: "envelope.open"
                            )
                        }
                        .buttonStyle(.pressScale)
                        .disabled(store.isMarking || store.isRefreshing)
                    }
                }
                .frame(height: PageHeaderControlSurface.height)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22)
        .padding(.top, 12)
    }

    private func mailScroll(_ messages: [GmailMessage]) -> some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                if let selectedAccount, let error = store.errors[selectedAccount] {
                    Text(error)
                        .font(.app(size: 12))
                        .foregroundStyle(SystemPalette.danger)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                ForEach(messages) { message in
                    GmailMessageRow(message: message, isChecked: checked.contains(message.id)) {
                        checked.formSymmetricDifference([message.id])
                    } open: {
                        store.openInBrowser(message)
                    }
                }
            }
            .padding(12)
        }
        .overlay {
            if messages.isEmpty, !store.isRefreshing, selectedAccount.flatMap({ store.errors[$0] }) == nil {
                PageEmptyState(symbol: "envelope.open", title: L10n.s("Mail yok", "No mail", "Писем нет"))
            }
        }
    }

    // MARK: - Eylemler

    private func connect() {
        perform {
            try await store.connect { url, scheme in
                try await webAuthentication.authenticate(
                    using: url, callback: .customScheme(scheme), additionalHeaderFields: [:]
                )
            }
        }
    }

    /// Sayfadan çıkınca iptal olmuyor: yarım kalan yenileme her hesabı hatalı gösterirdi.
    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        _Concurrency.Task { @MainActor in
            do { try await action() }
            catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {}
            catch { errorText = error.localizedDescription }
        }
    }
}

// MARK: - Satırlar

private struct GmailAccountRow: View {
    let title: String
    let unread: Int
    let error: String?
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.app(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                if let error {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(SystemPalette.danger)
                        .accessibilityLabel(error)
                } else if unread > 0 {
                    Text(unread.formatted())
                        .font(.app(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 34)
            .background {
                if isSelected {
                    shape.fill(AppShellPalette.selected(colorScheme))
                        .overlay { shape.strokeBorder(Color.appAccent.opacity(0.20), lineWidth: 0.7) }
                } else if isHovering {
                    shape.fill(Color.primary.opacity(0.045))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(error ?? title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct GmailCheckbox: View {
    let isOn: Bool
    let label: String
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 15))
                .foregroundStyle(isOn ? Color.appAccent : Color.secondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct GmailMessageRow: View {
    let message: GmailMessage
    let isChecked: Bool
    let toggle: () -> Void
    let open: () -> Void

    @State private var isHovering = false

    private var dateText: String {
        let locale = Locale(identifier: L10n.language.rawValue)
        return Calendar.current.isDateInToday(message.date)
            ? message.date.formatted(.dateTime.hour().minute().locale(locale))
            : message.date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            GmailCheckbox(isOn: isChecked, label: L10n.s("Seç: \(message.subject)", "Select: \(message.subject)", "Выбрать: \(message.subject)"), toggle: toggle)
                .padding(.top, 4)
                // Yer korunuyor: okunmuş ve okunmamış satırlar aynı hizada.
                .opacity(message.isUnread ? 1 : 0)
                .disabled(!message.isUnread)
                .accessibilityHidden(!message.isUnread)
            openButton
        }
        .padding(.leading, 10)
        .background {
            if isHovering || isChecked {
                RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            }
        }
        .onHover { isHovering = $0 }
    }

    private var openButton: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 10) {
                Circle()
                    .fill(message.isUnread ? Color.appAccent : .clear)
                    .frame(width: 7, height: 7)
                    .padding(.top, 5)
                    .accessibilityLabel(L10n.s("Okunmamış", "Unread", "Не прочитано"))
                    .accessibilityHidden(!message.isUnread)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(message.sender)
                            .font(.app(size: 13, weight: message.isUnread ? .semibold : .medium))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text(dateText)
                            .font(.app(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    Text(message.subject.isEmpty ? L10n.s("(konu yok)", "(no subject)", "(без темы)") : message.subject)
                        .font(.app(size: 12.5, weight: message.isUnread ? .semibold : .regular))
                        .lineLimit(1)
                    Text(message.snippet)
                        .font(.app(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(message.account)
                        .font(.app(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.appAccent)
                        .lineLimit(1)
                }
            }
            .padding(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L10n.s("Gmail'de aç", "Open in Gmail", "Открыть в Gmail"))
    }
}
