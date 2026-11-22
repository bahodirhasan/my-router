import Foundation

/// Oddiy ikki tilli tarjima: o'zbekcha (asosiy) va inglizcha.
enum Lang {
    static let key = "appLanguage"
    static var isEN: Bool { UserDefaults.standard.string(forKey: key) == "en" }
    static var locale: Locale { Locale(identifier: isEN ? "en_US" : "uz_Latn_UZ") }
}

func tr(_ uz: String, _ en: String) -> String { Lang.isEN ? en : uz }

/// 46500 s -> "12 soat 55 daqiqa" / "12 h 55 min"
func formatDuration(_ seconds: Int) -> String {
    let d = seconds / 86400, h = (seconds % 86400) / 3600, m = (seconds % 3600) / 60
    if d > 0 { return tr("\(d) kun \(h) soat", "\(d) d \(h) h") }
    if h > 0 { return tr("\(h) soat \(m) daqiqa", "\(h) h \(m) min") }
    return tr("\(m) daqiqa", "\(m) min")
}

/// Router "1:18" (soat:daqiqa) formatini sekundga aylantiradi.
func parseHourMinute(_ s: String) -> Int? {
    let p = s.split(separator: ":").compactMap { Int($0) }
    guard p.count == 2 else { return nil }
    return p[0] * 3600 + p[1] * 60
}

/// "3 soat oldin" / "3 hours ago"
func relativeTime(_ date: Date) -> String {
    let f = RelativeDateTimeFormatter()
    f.locale = Lang.locale
    f.unitsStyle = .full
    if Lang.isEN { return f.localizedString(for: date, relativeTo: Date()) }
    // Tizimda o'zbek tarjimasi bo'lmasligi mumkin — o'zimiz yozamiz.
    let s = Int(Date().timeIntervalSince(date))
    if s < 60 { return "hozirgina" }
    if s < 3600 { return "\(s / 60) daqiqa oldin" }
    if s < 86400 { return "\(s / 3600) soat oldin" }
    return "\(s / 86400) kun oldin"
}

func shortDateTime(_ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Lang.locale
    f.setLocalizedDateFormatFromTemplate(Calendar.current.isDateInToday(date) ? "HH:mm" : "d MMM HH:mm")
    let t = f.string(from: date)
    return Calendar.current.isDateInToday(date) ? tr("bugun \(t)", "today \(t)") : t
}
