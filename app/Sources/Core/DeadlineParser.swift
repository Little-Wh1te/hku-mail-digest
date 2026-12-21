import Foundation

/// 从邮件正文中抽取"截止日期"。同时支持英文与中文、绝对日期与相对日期。
enum DeadlineParser {

    // MARK: 关键词

    private static let keywordPattern =
        #"(?i)\b(deadline|due(?:\s+(?:date|time|by))?|by|before|no\s+later\s+than|submit|submission|register(?:\s+by)?|registration|apply|application|closes?|closing|ends?|until|expires?)\b|截止|截至|前|之前|不迟于|报名|提交|限期|到期"#

    private static let strongKeywordPattern =
        #"(?i)\b(deadline|due|submit|submission|register|registration|closes?|no\s+later\s+than|apply)\b|截止|截至|不迟于|报名"#

    private static let timeOnlyPattern =
        #"(?i)\b(1[0-2]|0?[1-9])(?::([0-5][0-9]))?\s*(a\.?m\.?|p\.?m\.?)\b|\b([01]?\d|2[0-3]):([0-5]\d)\b|\b(noon|midnight|midday)\b"#

    // MARK: 日期正则

    private static let monthNames: [String: Int] = [
        "jan": 1, "january": 1, "feb": 2, "february": 2, "mar": 3, "march": 3,
        "apr": 4, "april": 4, "may": 5, "jun": 6, "june": 6, "jul": 7, "july": 7,
        "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9, "oct": 10,
        "october": 10, "nov": 11, "november": 11, "dec": 12, "december": 12
    ]

    private static let isoPattern =
        #"\b(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})\b"#
    private static let dmyPattern =
        #"\b(\d{1,2})[/-](\d{1,2})[/-](20\d{2})\b"#
    private static let cnFullPattern =
        #"(20\d{2})\s*年\s*(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]"#
    private static let cnShortPattern =
        #"(?<!\d)(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]"#
    private static let dMonthYPattern =
        #"(?i)\b(\d{1,2})(?:st|nd|rd|th)?\s+(jan|january|feb|february|mar|march|apr|april|may|jun|june|jul|july|aug|august|sep|sept|september|oct|october|nov|november|dec|december)\.?,?\s*(20\d{2})?\b"#
    private static let monthDYPattern =
        #"(?i)\b(jan|january|feb|february|mar|march|apr|april|may|jun|june|jul|july|aug|august|sep|sept|september|oct|october|nov|november|dec|december)\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b,?\s*(20\d{2})?\b"#
    private static let monthOnlyPattern =
        #"(?i)\b(jan|january|feb|february|mar|march|apr|april|may|jun|june|jul|july|aug|august|sep|sept|september|oct|october|nov|november|dec|december)\.?\s+(\d{1,2})(?:st|nd|rd|th)?\s*:"#

    // MARK: 入口

    /// - Parameters:
    ///   - text: 正文纯文本
    ///   - reference: 邮件接收时间（用于推断年份与相对日期）
    static func extract(from text: String, reference: Date, extraKeywords: String? = nil) -> [Deadline] {
        guard text.count > 8 else { return [] }
        var candidates: [Candidate] = []

        let kwPattern = extraKeywords.map { keywordPattern + "|" + $0 } ?? keywordPattern
        let allowBareList = matchCount(#"(?i)(due time|deadlines?\s*[:：]|key dates|important dates|important deadlines)"#, in: text) > 0
        for sentence in sentences(in: text) {
            let hasKeyword = matchCount(kwPattern, in: sentence) > 0
            let strong = matchCount(strongKeywordPattern, in: sentence) > 0
            let time = firstTime(in: sentence)

            for m in matches(isoPattern, in: sentence) {
                guard let y = int(m, 1, sentence), let mo = int(m, 2, sentence), let d = int(m, 3, sentence) else { continue }
                if let date = makeDate(y, mo, d) {
                    candidates.append(Candidate(date: date, hasTime: time != nil, raw: m[0], sentence: sentence,
                                               weight: (hasKeyword ? 2 : 0) + (strong ? 1 : 0)))
                }
            }
            for m in matches(dmyPattern, in: sentence) {
                guard let d = int(m, 1, sentence), let mo = int(m, 2, sentence), let y = int(m, 3, sentence) else { continue }
                if let date = makeDate(y, mo, d) {
                    candidates.append(Candidate(date: date, hasTime: time != nil, raw: m[0], sentence: sentence,
                                               weight: (hasKeyword ? 2 : 0) + (strong ? 1 : 0)))
                }
            }
            for m in matches(cnFullPattern, in: sentence) {
                guard let y = int(m, 1, sentence), let mo = int(m, 2, sentence), let d = int(m, 3, sentence) else { continue }
                if let date = makeDate(y, mo, d) {
                    candidates.append(Candidate(date: date, hasTime: time != nil, raw: m[0], sentence: sentence,
                                               weight: (hasKeyword ? 2 : 0) + 1))
                }
            }
            if hasKeyword || strong {
                for m in matches(cnShortPattern, in: sentence) {
                    guard let mo = int(m, 1, sentence), let d = int(m, 2, sentence) else { continue }
                    if let date = resolveYear(month: mo, day: d, reference: reference) {
                        candidates.append(Candidate(date: date, hasTime: time != nil, raw: m[0], sentence: sentence, weight: 3))
                    }
                }
            }
            for m in matches(dMonthYPattern, in: sentence) {
                guard let d = int(m, 1, sentence),
                      let mo = monthNames[m[2].lowercased()] else { continue }
                let y = int(m, 3, sentence)
                if let date = resolve(month: mo, day: d, year: y, reference: reference) {
                    candidates.append(Candidate(date: date, hasTime: time != nil, raw: m[0], sentence: sentence,
                                               weight: (hasKeyword ? 2 : 0) + (strong ? 1 : 0) + (y != nil ? 1 : 0)))
                }
            }
            for m in matches(monthDYPattern, in: sentence) {
                guard let mo = monthNames[m[1].lowercased()],
                      let d = int(m, 2, sentence) else { continue }
                let y = int(m, 3, sentence)
                if let date = resolve(month: mo, day: d, year: y, reference: reference) {
                    candidates.append(Candidate(date: date, hasTime: time != nil, raw: m[0], sentence: sentence,
                                               weight: (hasKeyword ? 2 : 0) + (strong ? 1 : 0) + (y != nil ? 1 : 0)))
                }
            }
            // "Dec 10: Case 1" 这类列表式截止日（无 by/due 字样）
            for m in matches(monthOnlyPattern, in: sentence) {
                guard let mo = monthNames[m[1].lowercased()],
                      let d = int(m, 2, sentence) else { continue }
                if let date = resolve(month: mo, day: d, year: nil, reference: reference) {
                    candidates.append(Candidate(date: date, hasTime: false, raw: m[0], sentence: sentence, weight: 1))
                }
            }

            if let rel = relativeDate(in: sentence, reference: reference) {
                candidates.append(Candidate(date: rel, hasTime: time != nil, raw: "相对日期", sentence: sentence,
                                           weight: hasKeyword ? 3 : 1))
            }
        }

        // 过滤：无关键词且权重低的候选，仅保留"仍然在未来"的明确日期
        var kept = candidates.filter { c in
            if c.weight >= 2 { return true }
            // "Dec 10: Case 1" 这类列表式日期，仅在全文有 Due time / Deadlines 表头时接受
            return allowBareList && c.weight >= 1
        }
        // 同一时刻去重，保留权重高者
        var byDay: [Date: Candidate] = [:]
        for c in kept {
            let key = Calendar.current.startOfDay(for: c.date)
            if let old = byDay[key] {
                if c.weight > old.weight { byDay[key] = c }
            } else {
                byDay[key] = c
            }
        }
        kept = byDay.values.sorted { $0.date < $1.date }
        if let first = kept.first, let time = firstTime(in: first.sentence) {
            kept[0].date = apply(time: time, to: kept[0].date)
            kept[0].hasTime = true
        }
        return kept.prefix(3).map {
            Deadline(date: $0.date,
                     raw: cleanRaw($0.raw, sentence: $0.sentence),
                     context: clip($0.sentence, 150),
                     hasTime: $0.hasTime)
        }
    }

    // MARK: 内部

    private struct Candidate {
        var date: Date
        var hasTime: Bool
        var raw: String
        var sentence: String
        var weight: Int
    }

    private static func sentences(in text: String) -> [String] {
        var out: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ch == "." || ch == "。" || ch == "!" || ch == "！" || ch == "?" || ch == "？" || ch == "\n" {
                let t = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { out.append(t) }
                current = ""
            }
            if current.count > 600 { // 超长段落切开，避免跨段匹配
                out.append(current); current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { out.append(tail) }
        return out
    }

    private static func clip(_ s: String, _ n: Int) -> String {
        var t = s.replacingOccurrences(of: "\n", with: " ")
        t = t.replacingOccurrences(of: "  ", with: " ")
        return t.count > n ? String(t.prefix(n)) + "…" : t
    }

    private static func cleanRaw(_ raw: String, sentence: String) -> String {
        var s = raw.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:"))
        if s.isEmpty { s = clip(sentence, 40) }
        return s
    }

    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return re.matches(in: text, options: [], range: range).map { m in
            (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                guard r.location != NSNotFound, let rr = Range(r, in: text) else { return "" }
                return String(text[rr])
            }
        }
    }

    private static func matchCount(_ pattern: String, in text: String) -> Int {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return 0 }
        return re.numberOfMatches(in: text, options: [], range: NSRange(text.startIndex..., in: text))
    }

    private static func int(_ m: [String], _ i: Int, _ s: String) -> Int? {
        guard m.count > i, !m[i].isEmpty else { return nil }
        return Int(m[i])
    }

    private static func makeDate(_ y: Int, _ mo: Int, _ d: Int, h: Int = 9, min: Int = 0) -> Date? {
        guard (1...12).contains(mo), (1...31).contains(d), y >= 2000, y <= 2100 else { return nil }
        var c = DateComponents()
        c.year = y; c.month = mo; c.day = d; c.hour = h; c.minute = min
        c.timeZone = TimeZone.current
        guard let date = Calendar.current.date(from: c) else { return nil }
        // 校验（避免 2/30 之类）
        let got = Calendar.current.dateComponents([.month, .day], from: date)
        guard got.month == mo, got.day == d else { return nil }
        return date
    }

    /// 有年份
    private static func resolve(month: Int, day: Int, year: Int?, reference: Date) -> Date? {
        if let y = year { return makeDate(y, month, day) }
        return resolveYear(month: month, day: day, reference: reference)
    }

    /// 无年份：按邮件时间推断（过了 45 天以上视为下一年）
    private static func resolveYear(month: Int, day: Int, reference: Date) -> Date? {
        let cal = Calendar.current
        let refYear = cal.component(.year, from: reference)
        for y in [refYear, refYear + 1] {
            if let d = makeDate(y, month, day) {
                if d >= reference.addingTimeInterval(-86400 * 45) { return d }
            }
        }
        return makeDate(refYear + 1, month, day)
    }

    private static func relativeDate(in sentence: String, reference: Date) -> Date? {
        let lower = sentence.lowercased()
        let cal = Calendar.current
        let base = cal.startOfDay(for: reference)
        if lower.contains("today") || sentence.contains("今天") || sentence.contains("今日") {
            return base
        }
        if lower.contains("tomorrow") || sentence.contains("明天") || sentence.contains("明日") {
            return cal.date(byAdding: .day, value: 1, to: base)
        }
        let weekdays = ["sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4,
                        "thursday": 5, "friday": 6, "saturday": 7]
        for (name, wd) in weekdays {
            if lower.contains("next \(name)") {
                return nextWeekday(wd, from: base, forceNextWeek: true)
            }
            if lower.contains("this \(name)") || lower.contains("by \(name)") || lower.contains("on \(name)") {
                return nextWeekday(wd, from: base, forceNextWeek: false)
            }
        }
        let cnWeek = ["一": 2, "二": 3, "三": 4, "四": 5, "五": 6, "六": 7, "日": 1]
        for (ch, wd) in cnWeek {
            if sentence.contains("下周\(ch)") || sentence.contains("下星期\(ch)") {
                return nextWeekday(wd, from: base, forceNextWeek: true)
            }
            if sentence.contains("本周\(ch)") || sentence.contains("这周\(ch)") || sentence.contains("星期\(ch)") {
                return nextWeekday(wd, from: base, forceNextWeek: false)
            }
        }
        return nil
    }

    private static func nextWeekday(_ target: Int, from base: Date, forceNextWeek: Bool) -> Date? {
        let cal = Calendar.current
        let current = cal.component(.weekday, from: base)
        var delta = (target - current + 7) % 7
        if delta == 0 { delta = 7 }
        if forceNextWeek && delta < 7 && cal.component(.weekday, from: base) != target { delta += 0 }
        var d = cal.date(byAdding: .day, value: delta, to: base)
        if forceNextWeek {
            let wd = cal.component(.weekday, from: d ?? base)
            if wd != target { d = cal.date(byAdding: .day, value: 7, to: d ?? base) }
        }
        return d
    }

    private static func firstTime(in sentence: String) -> (Int, Int)? {
        guard let m = matches(timeOnlyPattern, in: sentence).first else { return nil }
        let g = m.map { $0.lowercased() }
        func g0(_ i: Int) -> String { i < g.count ? g[i] : "" }
        if g0(6) == "noon" || g0(6) == "midday" { return (12, 0) }
        if g0(6) == "midnight" { return (23, 59) }
        if !g0(1).isEmpty && (g0(3).contains("a") || g0(3).contains("p")) {
            var h = Int(g0(1)) ?? 0
            let mm = Int(g0(2).isEmpty ? "0" : g0(2)) ?? 0
            if g0(3).contains("p") && h < 12 { h += 12 }
            if g0(3).contains("a") && h == 12 { h = 0 }
            return (h, mm)
        }
        if !g0(4).isEmpty && !g0(5).isEmpty {
            return (Int(g0(4)) ?? 0, Int(g0(5)) ?? 0)
        }
        return nil
    }

    private static func apply(time: (Int, Int), to date: Date) -> Date {
        let cal = Calendar.current
        var c = cal.dateComponents([.year, .month, .day], from: date)
        c.hour = time.0; c.minute = time.1
        c.timeZone = TimeZone.current
        return cal.date(from: c) ?? date
    }

    /// 计算紧急度
    static func urgency(for deadline: Deadline?, now: Date = Date()) -> UrgencyLevel {
        guard let d = deadline else { return .later }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d.date)).day ?? 99
        if days < 0 { return .overdue }
        if days <= 2 { return .critical }
        if days <= 7 { return .soon }
        if days <= 21 { return .watch }
        return .later
    }
}
