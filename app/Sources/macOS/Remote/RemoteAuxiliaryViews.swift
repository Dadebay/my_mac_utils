import AppKit
import GlassDoKit
import SwiftUI

struct RemoteHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var archive: RemoteLegacyArchive?
    @State private var search = ""
    @State private var errorText: String?

    private var matches: [RemoteHistoryEntry] {
        let all = archive?.history ?? []
        return search.isEmpty ? all : all.filter { $0.command.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(L10n.s("Komut Geçmişi", "Command History", "История команд"))
                    .font(.app(size: 24, weight: .semibold))
                Spacer()
                Text(L10n.s(
                    "\(matches.count) komut · \(archive?.sessionLogs.count ?? 0) oturum günlüğü",
                    "\(matches.count) commands · \(archive?.sessionLogs.count ?? 0) session logs",
                    "\(matches.count) команд · \(archive?.sessionLogs.count ?? 0) журналов"
                ))
                    .foregroundStyle(.secondary)
                Button(L10n.s("Kapat", "Close", "Закрыть")) { dismiss() }
            }
            TextField(L10n.s("Geçmişte ara", "Search history", "Поиск в истории"), text: $search)
                .textFieldStyle(.roundedBorder)
            if let errorText {
                PageEmptyState(symbol: "exclamationmark.lock", title: L10n.s("Geçmiş Açılamadı", "Could Not Open History", "Не удалось открыть историю"), message: errorText)
            } else if matches.isEmpty {
                PageEmptyState(symbol: "clock", title: L10n.s("Komut bulunamadı", "No commands found", "Команды не найдены"))
            } else {
                List(matches.reversed()) { entry in
                    HStack(alignment: .top) {
                        Text(entry.command)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                            .lineLimit(3)
                        Spacer()
                        if let exitCode = entry.exitCode {
                            Text("\(exitCode)").font(.app(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 700, minHeight: 500)
        .onAppear {
            do { archive = try RemoteLegacyArchiveStore.load() }
            catch { errorText = error.localizedDescription }
        }
    }
}

struct RemoteSnippetsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var store = RemoteHostStore.shared
    @State private var sessions = RemoteSessions.shared
    @State private var selectedID: String?
    @State private var title = ""
    @State private var command = ""
    @State private var errorText: String?

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading) {
                HStack {
                    Text(L10n.s("Parçacıklar", "Snippets", "Команды"))
                        .font(.app(size: 13, weight: .semibold))
                    Spacer()
                    Button { clearEditor() } label: { Image(systemName: "plus") }
                }
                List(store.snippets, selection: $selectedID) { snippet in
                    Text(snippet.title).tag(snippet.id)
                }
            }
            .frame(width: 210)
            .padding(16)
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                TextField(L10n.s("Başlık", "Title", "Название"), text: $title)
                TextEditor(text: $command)
                    .font(.system(.body, design: .monospaced))
                    .border(.quaternary)
                if let errorText { Text(errorText).foregroundStyle(.red).font(.app(size: 11)) }
                HStack {
                    Button(L10n.s("Sil", "Delete", "Удалить"), role: .destructive) {
                        guard let selectedID else { return }
                        do { try store.removeSnippet(selectedID); clearEditor() }
                        catch { errorText = error.localizedDescription }
                    }
                    .disabled(selectedID == nil)
                    Spacer()
                    Button(L10n.s("Oturuma Gönder", "Send to Session", "Отправить в сеанс")) { sendToSession() }
                        .disabled(sessions.selected == nil || command.isEmpty)
                        .help(L10n.s("Komutu açık oturumda çalıştırır", "Runs the command in the open session", "Выполняет команду в открытом сеансе"))
                    Button(L10n.s("Kaydet", "Save", "Сохранить")) { save() }
                    Button(L10n.s("Kapat", "Close", "Закрыть")) { dismiss() }
                }
            }
            .padding(16)
        }
        .frame(minWidth: 680, minHeight: 440)
        .onChange(of: selectedID) { _, id in
            guard let snippet = store.snippets.first(where: { $0.id == id }) else { return }
            title = snippet.title
            command = snippet.command
        }
    }

    private func clearEditor() {
        selectedID = nil
        title = ""
        command = ""
        errorText = nil
    }

    private func save() {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorText = L10n.s("Başlık ve komut gerekli.", "A title and command are required.", "Нужны название и команда.")
            return
        }
        do {
            let snippet = RemoteSnippet(id: selectedID ?? UUID().uuidString, title: title, command: command)
            try store.upsert(snippet)
            selectedID = snippet.id
            errorText = nil
        } catch { errorText = error.localizedDescription }
    }

    private func sendToSession() {
        guard let session = sessions.selected else { return }
        let bytes = Array((command + "\r").utf8)
        session.terminal.process.send(data: bytes[...])
    }
}
