import Foundation

/// Router sahifalaridagi `new Ctor("a","b",...)` ko'rinishidagi JS ma'lumotlarini o'qiydi.
enum JSParser {
    /// Berilgan konstruktor chaqiruvlarining barcha argumentlari (faqat satr va son literal'lar).
    static func calls(_ ctor: String, in text: String) -> [[String]] {
        var result: [[String]] = []
        let needle = "new \(ctor)("
        var search = text.startIndex..<text.endIndex
        while let r = text.range(of: needle, range: search) {
            var i = r.upperBound
            var args: [String] = []
            var done = false
            while i < text.endIndex && !done {
                let c = text[i]
                if c == "\"" || c == "'" {
                    let quote = c
                    var s = ""
                    i = text.index(after: i)
                    while i < text.endIndex && text[i] != quote {
                        if text[i] == "\\" {
                            let n = text.index(after: i)
                            guard n < text.endIndex else { break }
                            switch text[n] {
                            case "x":
                                let hexEnd = text.index(n, offsetBy: 3, limitedBy: text.endIndex) ?? text.endIndex
                                let hex = String(text[text.index(after: n)..<hexEnd])
                                if let v = UInt32(hex, radix: 16), let u = Unicode.Scalar(v) { s.unicodeScalars.append(u) }
                                i = hexEnd
                                continue
                            case "n": s += "\n"
                            case "t": s += "\t"
                            default: s.append(text[n])
                            }
                            i = text.index(after: n)
                            continue
                        }
                        s.append(text[i])
                        i = text.index(after: i)
                    }
                    args.append(s)
                    if i < text.endIndex { i = text.index(after: i) }
                    continue
                } else if c == ")" {
                    done = true
                } else if c.isNumber || c == "-" {
                    var s = ""
                    while i < text.endIndex, text[i].isNumber || text[i] == "." || text[i] == "-" {
                        s.append(text[i]); i = text.index(after: i)
                    }
                    args.append(s)
                    continue
                } else if c.isLetter {
                    // null, true va h.k. — konstruktorlar ichida faqat literal kutamiz
                    var s = ""
                    while i < text.endIndex, text[i].isLetter { s.append(text[i]); i = text.index(after: i) }
                    args.append(s)
                    continue
                }
                if !done { i = text.index(after: i) }
            }
            if !args.isEmpty && !(args.allSatisfy { $0.isEmpty }) { result.append(args) }
            search = (i < text.endIndex ? i : text.endIndex)..<text.endIndex
        }
        return result
    }

    static func variable(_ name: String, in text: String) -> String? {
        let pattern = "var\\s+\(NSRegularExpression.escapedPattern(for: name))\\s*=\\s*['\"]?([^'\";\\n]*)"
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    static func token(in html: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: "id=\"hwonttoken\"\\s+value=\"([^\"]+)\""),
              let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let r = Range(m.range(at: 1), in: html) else { return nil }
        return String(html[r])
    }
}

extension Array where Element == String {
    subscript(safe i: Int) -> String { indices.contains(i) ? self[i] : "" }
}
