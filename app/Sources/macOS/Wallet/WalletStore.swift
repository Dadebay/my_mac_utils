import Foundation
import Observation
import SwiftUI

/// Wallet Tracker'ın bütün verisi. Her değişiklik, son tuştan kısa süre sonra
/// Application Support altındaki `wallet.json`'a yazılıyor: toplamlar hep
/// canlı, çıkışta hiçbir şey kaybolmuyor.
@Observable
@MainActor
final class WalletStore {
    static let shared = WalletStore()

    var entries: [WalletEntry] = [] { didSet { scheduleSave() } }
    /// Kullanıcının elle eklediği aylar (henüz boş olsalar da listede dursunlar).
    var knownMonths: [String] = [] { didSet { scheduleSave() } }
    /// Liste görünümünde açık olan ay.
    var month = WalletMonth.current
    private(set) var storageError: String?
    /// Okunamayan dosyayı yeni veya boş kayıtlarla ezme.
    private(set) var canSave = true

    @ObservationIgnored private var saveTask: _Concurrency.Task<Void, Never>?
    @ObservationIgnored private let fileURL: URL

    private struct Snapshot: Codable {
        var entries: [WalletEntry]
        var knownMonths: [String]?
        var notionImported: Bool?
        /// Notion'dan aktarılan veri sürümü; yeni satırlar eklenince artıyor ve eksikler tamamlanıyor.
        var seedVersion: Int?
    }

    init(fileURL: URL? = nil) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GlassDo", isDirectory: true)
        self.fileURL = fileURL ?? base.appendingPathComponent("wallet.json")

        var needsSave = false
        do {
          try FileManager.default.createDirectory(at: self.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
          if FileManager.default.fileExists(atPath: self.fileURL.path) {
            let data = try Data(contentsOf: self.fileURL)
            let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
            var loaded = Self.withDates(snapshot.entries)
            if (snapshot.seedVersion ?? 0) < Self.seedVersion {
                // Notion'dan gelen eski değeri güncelle: Noyabr "Et Pul" önceden 2000'di, Notion'da 860.
                for k in loaded.indices where loaded[k].month == "2026-11" && loaded[k].title == "Et Pul"
                    && loaded[k].amount == 2000 && loaded[k].note.hasPrefix("Et - Onki puly 400 man taze 1600") {
                    loaded[k].amount = 860
                    loaded[k].note = "Et - Onki puly 400 man taze 460 man 19.11.2026"
                }
                // Eksik satırları (ay + ad + tutar aynıysa atlayarak) ekliyor.
                let have = Set(loaded.map { "\($0.month)|\($0.title)|\($0.amount)" })
                loaded += Self.withDates(Self.notionData.filter { !have.contains("\($0.month)|\($0.title)|\($0.amount)") })
                needsSave = true
            }
            entries = loaded
            knownMonths = snapshot.knownMonths ?? []
          } else {
            entries = Self.withDates(Self.notionData)
          }
        } catch {
            canSave = false
            storageError = error.localizedDescription
        }
        if needsSave { scheduleSave() }
    }

    /// Notion'dan aktarılan verinin sürümü.
    private static let seedVersion = 3

    /// Tarihi olmayan aylık satırlara, notlarındaki "02.11.2026" gibi bir tarihi (ay tutuyorsa) veriyor.
    private static func withDates(_ list: [WalletEntry]) -> [WalletEntry] {
        list.map { entry in
            var e = entry
            if e.date == nil, let key = WalletMonth(raw: e.month),
               let day = WalletCalendar.parseDay(in: e.note), WalletCalendar.month(of: day) == key {
                e.date = day
            }
            return e
        }
    }

    // MARK: Toplamlar

    func entries(in key: WalletMonth) -> [WalletEntry] {
        entries.filter { $0.month == key.raw }
    }

    func entries(section: String) -> [WalletEntry] {
        entries.filter { $0.month == section }
    }

    func total(_ key: WalletMonth, _ currency: WalletCurrency) -> Double {
        total(section: key.raw, currency)
    }

    func total(section: String, _ currency: WalletCurrency) -> Double {
        entries.filter { $0.month == section && $0.currency == currency }.reduce(0) { $0 + $1.amount }
    }

    func yearTotal(_ year: Int, _ currency: WalletCurrency) -> Double {
        (1...12).reduce(0) { $0 + total(WalletMonth(year: year, month: $1), currency) }
    }

    // MARK: Satırlar

    /// [section]'a boş bir satır ekler: bir ayın anahtarı ya da `WalletSection`.
    @discardableResult
    func addEntry(section: String? = nil, currency: WalletCurrency = .tmt) -> UUID {
        let entry = WalletEntry(month: section ?? month.raw, currency: currency)
        entries.append(entry)
        return entry.id
    }

    /// Sürükle-bırak sıralaması: [id] satırını [target] satırının önüne ya da arkasına taşır.
    /// Satırlar tek bir dizide durduğu için, aynı listedeki satırların birbirine göre sırası değişiyor.
    func move(_ id: UUID, relativeTo target: UUID, after: Bool) {
        guard id != target,
              let from = entries.firstIndex(where: { $0.id == id }),
              entries.contains(where: { $0.id == target }) else { return }
        var list = entries
        let item = list.remove(at: from)
        guard let to = list.firstIndex(where: { $0.id == target }) else { return }
        list.insert(item, at: after ? to + 1 : to)
        entries = list
    }

    func delete(_ id: UUID) {
        entries.removeAll { $0.id == id }
    }

    /// Tek bir satıra bağlanan değer: alan düzenlenince toplamlar da anında değişiyor.
    func binding(for id: UUID) -> Binding<WalletEntry> {
        Binding(
            get: { self.entries.first { $0.id == id } ?? WalletEntry(month: "") },
            set: { new in
                if let i = self.entries.firstIndex(where: { $0.id == id }) {
                    self.entries[i] = new
                }
            }
        )
    }

    // MARK: Aylar

    /// Satırı olan ya da elle eklenen her ay, yeniden eskiye.
    var allMonths: [WalletMonth] {
        var keys = Set(entries.compactMap { WalletMonth(raw: $0.month) })
        keys.formUnion(knownMonths.compactMap { WalletMonth(raw: $0) })
        keys.insert(WalletMonth.current)
        return keys.sorted(by: >)
    }

    /// Ayı oluşturur ve gösterir. [source] verilirse satırları kopyalanır
    /// (tutarlar kalır, notlar temizlenir): kira, abonelik gibi tekrar edenler için.
    func createMonth(_ key: WalletMonth, copyFrom source: WalletMonth?) {
        if !knownMonths.contains(key.raw) { knownMonths.append(key.raw) }
        if let source, entries(in: key).isEmpty {
            let copies = entries(in: source).map {
                WalletEntry(month: key.raw, title: $0.title, amount: $0.amount, currency: $0.currency)
            }
            entries.append(contentsOf: copies)
        }
        month = key
    }

    /// Hızlı girişten gelen satır: her zaman gerçek, geçerli aya ve bugüne yazılıyor.
    @discardableResult
    func addQuickExpense(title: String, amount: Double, currency: WalletCurrency, note: String) -> Bool {
        guard canSave else { return false }
        let key = WalletMonth.current
        let previousMonths = knownMonths
        if !knownMonths.contains(key.raw) { knownMonths.append(key.raw) }
        let entry = WalletEntry(month: key.raw, title: title, amount: amount, currency: currency, note: note, date: Date())
        entries.append(entry)
        if save() { return true }
        // Form yalnızca diske yazıldıktan sonra temizlenir; tekrar denemek çift kayıt oluşturmaz.
        entries.removeAll { $0.id == entry.id }
        knownMonths = previousMonths
        saveTask?.cancel()
        return false
    }

    // MARK: Günler (takvim)

    /// Verilen gündeki satırlar (aylık satırlar; alacak ve alınacak listeleri değil).
    func entries(on day: Date) -> [WalletEntry] {
        entries.filter { e in
            WalletMonth(raw: e.month) != nil && e.date.map { WalletCalendar.isSameDay($0, day) } == true
        }
    }

    /// Bir ayın satırları, ayın gününe göre gruplu.
    func entriesByDay(in key: WalletMonth) -> [Int: [WalletEntry]] {
        var result: [Int: [WalletEntry]] = [:]
        for e in entries(in: key) {
            if let d = e.date { result[WalletCalendar.cal.component(.day, from: d), default: []].append(e) }
        }
        return result
    }

    /// O ayda tarihi olmayan satırlar.
    func undated(in key: WalletMonth) -> [WalletEntry] {
        entries(in: key).filter { $0.date == nil }
    }

    func total(_ list: [WalletEntry], _ currency: WalletCurrency) -> Double {
        list.filter { $0.currency == currency }.reduce(0) { $0 + $1.amount }
    }

    /// Verisi olan yıllar ve bu yıl, yeniden eskiye değil eskiden yeniye.
    func years(including extra: Int) -> [Int] {
        var set = Set(entries.compactMap { WalletMonth(raw: $0.month)?.year })
        set.insert(WalletMonth.current.year)
        set.insert(extra)
        return set.sorted()
    }

    // MARK: Kayıt

    private func scheduleSave() {
        guard canSave else { return }
        saveTask?.cancel()
        saveTask = _Concurrency.Task {
            try? await _Concurrency.Task.sleep(for: .milliseconds(400))
            guard !_Concurrency.Task.isCancelled else { return }
            save()
        }
    }

    @discardableResult
    func save() -> Bool {
        saveTask?.cancel()
        guard canSave else { return false }
        let snapshot = Snapshot(entries: entries, knownMonths: knownMonths, notionImported: true, seedVersion: Self.seedVersion)
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
            storageError = nil
            return true
        } catch {
            storageError = error.localizedDescription
            return false
        }
    }

    // MARK: Notion'dan aktarılan veri

    /// Notion sayfasındaki ("Money - Bende 2200$ var") bütün tablolar: aylık giderler (Awgust,
    /// Sentýabr, Oktyabr, Noyabr 2026), "Alacağym pullar" ve "Almaly zatlar". Notlardaki
    /// "21.09.2026" gibi tarihler satırın gününe çevriliyor.
    private static var notionData: [WalletEntry] {
        typealias Row = (String, Double, WalletCurrency, String)
        func rows(_ month: String, _ items: [Row]) -> [WalletEntry] {
            items.map {
                WalletEntry(month: month, title: $0.0.trimmingCharacters(in: .whitespaces), amount: $0.1, currency: $0.2, note: $0.3)
            }
        }
        let t = WalletCurrency.tmt
        let d = WalletCurrency.usd

        let august: [Row] = [
            ("VPN Umka", 130, t, ""), ("Codex", 400, t, ""), ("taze jay moyyssy", 300, t, ""),
            ("Kofya ise", 200, t, ""), ("Happ VPN", 18, d, ""), ("otursyk klasdaşlar", 700, t, ""),
            ("dermanlar", 6000, t, ""), ("Open VPN", 10, d, ""), ("Macbook puly", 830, d, ""),
            ("HAPP Umka", 130, t, ""), ("göçmek üçin gerek zatlar", 2000, t, ""),
            ("20Gb internet", 200, t, ""), ("Gulum okuw tölegi", 4000, t, ""),
        ]
        let september: [Row] = [
            ("Happ", 17, d, ""), ("Oy goslary", 2000, t, ""), ("Claude", 20, d, ""), ("Oy üçin", 500, t, ""),
            ("Produkta", 500, t, "21.09.2026"), ("Sfaner", 4400, t, "20.09.2026"),
            ("Maşyn üçin goş", 300, t, "18.09.2026"), ("VPN UMKA", 140, t, "22.09.2026"),
            ("Produkta", 1000, t, "28.09.2026"), ("Oýdakiler", 400, t, "26.09.2026"),
            ("Wifi + Suw", 300, t, "28.09.2026"), ("Maşyn içi kowrik", 500, t, "29.09.2026"),
            ("USB hub", 500, t, "29.09.2026"), ("Rovac Nika", 700, t, "30.09.2026"),
        ]
        let october: [Row] = [
            ("Radar", 300, t, ""), ("Zagran + Benzin", 200, t, ""), ("Rovach Nika", 500, t, ""),
            ("Biletler", 300, t, ""), ("Gys esik Gulum", 4000, t, ""), ("Gulum dermanlar", 2300, t, ""),
            ("Masyn zat", 350, t, ""), ("Produkda", 250, t, ""), ("Oydakilere pul", 600, t, ""),
            ("Bank kommisiya", 300, t, ""), ("Gulum crypt", 25, d, ""), ("Dostluk komandirowka", 100, d, ""),
            ("Oye produkta", 2000, t, ""), ("Ozume esik", 2000, t, ""), ("Gulum derman", 1000, t, ""),
            ("Giden pul", 5000, t, "Sfaner Oy produkda wifi sowalga"), ("Happ", 10, d, "umka"),
        ]
        let november: [Row] = [
            ("Gulum esik", 1000, t, "02.11.2026"), ("Ozume esik", 1000, t, ""),
            ("Doglan gun", 1000, t, "17.11.2026"), ("Fen - Gos oye", 1000, t, ""),
            ("Et Pul", 860, t, "Et - Onki puly 400 man taze 460 man 19.11.2026"),
        ]
        let receivable: [Row] = [
            ("Suleyman Salon", 500, d, ""),
            ("Akbulut aýlyk (Awgust + Sentaybr + Oktyabr)", 1500, d, "Awgust: 500$\nSentyabr 500$"),
            ("Kakajan", 800, d, "Omur boyy bergisi"),
        ]
        let wish: [Row] = [
            ("Massaz maşyn", 70, d, ""), ("Jump 1 ýyllyk", 25, d, ""), ("Oknat VPN 1 ýyllyk", 240, d, ""),
            ("Claude 1 ýyllyk", 200, d, ""), ("Kofe maşyn", 500, d, ""), ("iPhone", 500, d, ""),
            ("SOLANO alyp goýmaly", 1000, d, ""),
        ]
        return rows("2026-08", august) + rows("2026-09", september) + rows("2026-10", october)
            + rows("2026-11", november) + rows(WalletSection.receivable, receivable) + rows(WalletSection.wish, wish)
    }
}
