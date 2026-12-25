import Foundation
import GlassDoKit

enum WalletCurrency: String, Codable, CaseIterable, Identifiable {
    case tmt = "TMT"
    case usd = "USD"

    var id: String { rawValue }

    /// Sayının yanında görünen yazı.
    var symbol: String { self == .tmt ? "TMT" : "$" }
}

/// Bir ayın gider satırı (Notion'daki "Kalem / Tutar / Para birimi / Not").
struct WalletEntry: Identifiable, Codable, Hashable {
    var id = UUID()
    /// Aylık gider için `WalletMonth.raw` ("2026-11"); diğer iki liste için `WalletSection`.
    var month: String
    var title = ""
    var amount: Double = 0
    var currency: WalletCurrency = .tmt
    var note = ""
    /// Harcamanın günü (takvim görünümü bunu kullanıyor). Eski satırlarda yok; o zaman
    /// notundaki `02.11.2026` gibi bir tarih okunuyor, o da yoksa "tarihsiz" sayılıyor.
    var date: Date?
}

/// Aya bağlı olmayan iki liste: Notion'daki "Alacağym pullar" ve "Almaly zatlar".
enum WalletSection {
    static let receivable = "alacak"
    static let wish = "almaly"
}

/// Bir takvim ayı. Sıralanabilir, böylece aylar sırayla gezilebiliyor.
struct WalletMonth: Hashable, Comparable, Codable, Identifiable {
    var year: Int
    var month: Int

    var id: String { raw }
    var raw: String { String(format: "%04d-%02d", year, month) }
    private var index: Int { year * 12 + (month - 1) }

    static func < (lhs: WalletMonth, rhs: WalletMonth) -> Bool { lhs.index < rhs.index }

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    init?(raw: String) {
        let parts = raw.split(separator: "-")
        guard parts.count == 2, let y = Int(parts[0]), let m = Int(parts[1]), (1...12).contains(m) else { return nil }
        self.init(year: y, month: m)
    }

    static var current: WalletMonth {
        let c = Calendar.current.dateComponents([.year, .month], from: Date())
        return WalletMonth(year: c.year ?? 2026, month: c.month ?? 1)
    }

    func adding(_ months: Int) -> WalletMonth {
        let i = index + months
        return WalletMonth(year: Int((Double(i) / 12).rounded(.down)), month: ((i % 12) + 12) % 12 + 1)
    }

    private static let namesTR = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
    private static let namesEN = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    private static let namesRU = ["Январь", "Февраль", "Март", "Апрель", "Май", "Июнь", "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"]
    private static let shortsTR = ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"]
    private static let shortsEN = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let shortsRU = ["Янв", "Фев", "Мар", "Апр", "Май", "Июн", "Июл", "Авг", "Сен", "Окт", "Ноя", "Дек"]

    var name: String {
        switch L10n.language {
        case .turkish: Self.namesTR[month - 1]
        case .english: Self.namesEN[month - 1]
        case .russian: Self.namesRU[month - 1]
        }
    }

    var short: String {
        switch L10n.language {
        case .turkish: Self.shortsTR[month - 1]
        case .english: Self.shortsEN[month - 1]
        case .russian: Self.shortsRU[month - 1]
        }
    }

    var title: String { "\(name) \(year)" }
}

/// Sayı yazısı: tam sayılarda ondalık yok, binlikler arasında boşluk.
enum WalletFormat {
    private static let formatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = " "
        f.decimalSeparator = ","
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        return f
    }()

    static func number(_ value: Double) -> String {
        formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func money(_ value: Double, _ currency: WalletCurrency) -> String {
        currency == .usd ? "$\(number(value))" : "\(number(value)) TMT"
    }
}

/// Pazartesi başlayan takvim yardımcıları ve not içindeki tarihi okuma.
enum WalletCalendar {
    static var cal: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2
        return c
    }

    static func weekStart(_ date: Date) -> Date {
        cal.dateInterval(of: .weekOfYear, for: date)?.start ?? cal.startOfDay(for: date)
    }

    static func date(_ month: WalletMonth, day: Int) -> Date? {
        cal.date(from: DateComponents(year: month.year, month: month.month, day: day))
    }

    static func daysIn(_ month: WalletMonth) -> Int {
        guard let first = date(month, day: 1) else { return 30 }
        return cal.range(of: .day, in: .month, for: first)?.count ?? 30
    }

    /// Ayın ilk gününden önce kaç boş hücre (pazartesi = 0).
    static func leadingBlanks(_ month: WalletMonth) -> Int {
        guard let first = date(month, day: 1) else { return 0 }
        return (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
    }

    static func month(of date: Date) -> WalletMonth {
        let c = cal.dateComponents([.year, .month], from: date)
        return WalletMonth(year: c.year ?? 2026, month: c.month ?? 1)
    }

    static func isSameDay(_ a: Date, _ b: Date) -> Bool { cal.isDate(a, inSameDayAs: b) }

    /// "02.11.2026" gibi bir tarihi metnin içinden okur.
    static func parseDay(in text: String) -> Date? {
        guard let r = text.range(of: #"\b(\d{1,2})\.(\d{1,2})\.(\d{4})\b"#, options: .regularExpression) else { return nil }
        let parts = text[r].split(separator: ".").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return cal.date(from: DateComponents(year: parts[2], month: parts[1], day: parts[0]))
    }

    static func shortDay(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: L10n.language.rawValue)))
    }

    static func longDay(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: L10n.language.rawValue)))
    }
}
