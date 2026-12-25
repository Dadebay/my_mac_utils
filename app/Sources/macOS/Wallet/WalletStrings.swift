import GlassDoKit

/// Wallet Tracker'ın metinleri: üç dil tek yerde, görünümler `L10n.s` ile uğraşmıyor.
enum WL {
    static var pageTitle: String { "Wallet Tracker" }

    // Sekmeler
    static var tabMonth: String { L10n.s("Ay", "Month", "Месяц") }
    static var tabChart: String { L10n.s("Grafik", "Chart", "График") }
    static var tabReceivable: String { L10n.s("Alacaklar", "Owed to me", "Мне должны") }
    static var tabWish: String { L10n.s("Alınacaklar", "To buy", "Купить") }
    static var receivableTitle: String { L10n.s("Alacağım paralar", "Money owed to me", "Мне должны") }
    static var wishTitle: String { L10n.s("Alınacak şeyler", "Things to buy", "Список покупок") }

    // Başlık
    static var thisMonth: String { L10n.s("Bu ay", "This month", "Этот месяц") }
    static var months: String { L10n.s("Aylar", "Months", "Месяцы") }

    // Toplamlar
    static func total(_ currency: String) -> String { L10n.s("\(currency) toplamı", "\(currency) total", "Итого \(currency)") }
    static func versusPrevious(_ percent: Double) -> String {
        let value = String(format: "%+.0f%%", percent)
        return L10n.s("\(value) önceki aya göre", "\(value) vs last month", "\(value) к прошлому месяцу")
    }
    static var noPreviousMonth: String { L10n.s("Önceki ay yok", "No previous month", "Нет прошлого месяца") }

    // Tablo
    static var item: String { L10n.s("Kalem", "Item", "Статья") }
    static var who: String { L10n.s("Kim / Kaynak", "Who / Source", "Кто / Источник") }
    static var product: String { L10n.s("Ürün", "Product", "Товар") }
    static var amount: String { L10n.s("Tutar", "Amount", "Сумма") }
    static var currency: String { L10n.s("Para birimi", "Currency", "Валюта") }
    static var note: String { L10n.s("Not", "Note", "Заметка") }
    static var noteDate: String { L10n.s("Not / Tarih", "Note / Date", "Заметка / Дата") }
    static var priority: String { L10n.s("Öncelik", "Priority", "Приоритет") }
    static var emptyMonth: String { L10n.s("Bu ayda kayıt yok", "No entries this month", "В этом месяце записей нет") }
    static var emptyList: String { L10n.s("Henüz bir şey yok", "Nothing here yet", "Пока пусто") }
    static var emptyHint: String { L10n.s("Sağ alttaki + ile ilk satırı ekle.", "Add the first line with the + button.", "Добавьте первую строку кнопкой +.") }
    static var addLine: String { L10n.s("Satır ekle", "Add line", "Добавить строку") }
    static var dragToReorder: String { L10n.s("Sıralamak için sürükle", "Drag to reorder", "Перетащите, чтобы изменить порядок") }
    static var deleteLine: String { L10n.s("Satırı sil", "Delete line", "Удалить строку") }

    static var cancel: String { L10n.s("Vazgeç", "Cancel", "Отмена") }
    static var add: String { L10n.s("Ekle", "Add", "Добавить") }

    // Grafik
    static func yearTitle(_ year: Int) -> String { L10n.s("\(year) yılı", "Year \(year)", "\(year) год") }
    static var yearTotal: String { L10n.s("Yıl toplamı", "Year total", "Итого за год") }
    static var monthlyAverage: String { L10n.s("Aylık ortalama", "Monthly average", "В среднем за месяц") }
    static var topMonth: String { L10n.s("En çok harcanan ay", "Highest month", "Самый затратный месяц") }
    static var monthColumn: String { L10n.s("Ay", "Month", "Месяц") }

    // Tarih ve takvim
    static var date: String { L10n.s("Tarih", "Date", "Дата") }
    static var noDate: String { L10n.s("Tarih yok", "No date", "Без даты") }
    static var removeDate: String { L10n.s("Tarihi kaldır", "Remove date", "Убрать дату") }
    static var today: String { L10n.s("Bugün", "Today", "Сегодня") }
    static var scopeWeek: String { L10n.s("Haftalık", "Weekly", "Неделя") }
    static var scopeMonth: String { L10n.s("Aylık", "Monthly", "Месяц") }
    static var scopeYear: String { L10n.s("Yıllık", "Yearly", "Год") }
    static var weekdays: [String] {
        switch L10n.language {
        case .turkish: ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]
        case .english: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        case .russian: ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
        }
    }
    static var monthTotal: String { L10n.s("Aylık toplam", "Month total", "Итого за месяц") }
    static func spendingDays(_ n: Int) -> String {
        L10n.s("Harcama günleri: \(n)", "Days with spending: \(n)", "Дней с расходами: \(n)")
    }
    static func undatedLines(_ n: Int, _ tmt: String) -> String {
        L10n.s("Tarihsiz \(n) satır · \(tmt)", "\(n) lines without a date · \(tmt)", "Без даты: \(n) · \(tmt)")
    }
    static var undatedTitle: String { L10n.s("Tarihsiz satırlar", "Lines without a date", "Строки без даты") }
    static var setDate: String { L10n.s("Gün seç", "Set date", "Выбрать дату") }
    static var noEntriesDay: String { L10n.s("Bu günde harcama yok", "Nothing spent this day", "В этот день расходов нет") }
    static var addForDay: String { L10n.s("Bu güne satır ekle", "Add a line for this day", "Добавить строку на этот день") }
    static var openMonthList: String { L10n.s("Listeyi aç", "Open the list", "Открыть список") }
    static var empty: String { L10n.s("Boş", "Empty", "Пусто") }
    static func linesCount(_ n: Int) -> String { L10n.s("\(n) satır", "\(n) lines", "Строк: \(n)") }

    // Panel (ray ikonu)
    static var walletIconLabel: String { L10n.s("Cüzdan (harcama girişi)", "Wallet (expense entry)", "Кошелёк (ввод расходов)") }
    static var panelTitle: String { L10n.s("Cüzdan", "Wallet", "Кошелёк") }
    static var recent: String { L10n.s("Son eklenenler", "Recently added", "Недавние записи") }
    static var nothingYet: String { L10n.s("Bu ay henüz harcama yok", "No expenses yet this month", "В этом месяце расходов пока нет") }

    // Hızlı giriş
    static var quickMenu: String { L10n.s("Hızlı harcama…  (⌃⌥W)", "Quick expense…  (⌃⌥W)", "Быстрый расход…  (⌃⌥W)") }
    static var quickWhat: String { L10n.s("Ne aldın? (örn. Ekmek)", "What did you buy? (e.g. Bread)", "Что купили? (напр. Хлеб)") }
    static var quickNote: String { L10n.s("Not (isteğe bağlı)", "Note (optional)", "Заметка (необязательно)") }
    static var quickHint: String { L10n.s("Return — kaydet  ·  Esc — kapat", "Return — save  ·  Esc — close", "Return — сохранить  ·  Esc — закрыть") }
    static var quickSaved: String { L10n.s("Kaydedildi", "Saved", "Сохранено") }
}
