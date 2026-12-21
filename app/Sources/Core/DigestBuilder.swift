import Foundation

// MARK: - 日报 / 周报 / 紧急事务 / 各类别重点

enum DigestBuilder {

    static let calendar = Calendar.current

    static func dayKey(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: 去重

    static func dedupe(_ mails: [MailItem]) -> [MailItem] {
        var best: [String: MailItem] = [:]
        for m in mails {
            let key = m.threadKey
            if let existing = best[key] {
                if m.received > existing.received { best[key] = m }
            } else {
                best[key] = m
            }
        }
        return best.values.sorted { $0.received > $1.received }
    }

    // MARK: 窗口

    static func windowStart(for kind: DigestKind, now: Date = Date()) -> Date {
        switch kind {
        case .daily:
            return max(calendar.startOfDay(for: now), now.addingTimeInterval(-24 * 3600))
        case .weekly:
            return now.addingTimeInterval(-7 * 86400)
        }
    }

    // MARK: 紧急事务

    /// 紧急事务的入选规则：
    /// - 非噪音、非其他、非活动类
    /// - 有明确截止时间
    /// - 过期 ≤3 天仍保留提醒；未来只保留窗口内的（日报 3 天 / 周报 7 天）
    static func urgentItems(_ analyses: [MailAnalysis], now: Date = Date(), horizonDays: Int = 21) -> [UrgentItem] {
        var items: [UrgentItem] = []
        for a in analyses {
            guard a.category != .noise, a.category != .other, a.category != .event else { continue }
            guard let d = a.primaryDeadline else { continue }
            let lvl = DeadlineParser.urgency(for: d, now: now)
            let startOfToday = calendar.startOfDay(for: now)
            let deadlineDay = calendar.startOfDay(for: d.date)
            let daysFromToday = calendar.dateComponents([.day], from: startOfToday, to: deadlineDay).day ?? 0

            switch lvl {
            case .overdue:
                if daysFromToday < -3 { continue }
            case .critical, .soon:
                break
            case .watch:
                if daysFromToday > horizonDays { continue }
            case .later:
                continue
            }

            let reason: String
            let s = a.trimmedSummary
            reason = s.count > 42 ? String(s.prefix(42)) + "…" : s

            var act = a.trimmedAction
            if act.isEmpty || act.count > 34 {
                act = defaultAction(for: a)
            }
            items.append(UrgentItem(mail: a.mail, deadline: d, level: lvl, reason: reason, action: act, category: a.category))
        }
        // 排序：越紧急越靠前（overdue → critical → soon → watch），同级按截止时间
        let order: [UrgencyLevel: Int] = [.overdue: 0, .critical: 1, .soon: 2, .watch: 3, .later: 4]
        items.sort {
            let l = order[$0.level] ?? 9, r = order[$1.level] ?? 9
            if l != r { return l < r }
            return ($0.deadline?.date ?? .distantFuture) < ($1.deadline?.date ?? .distantFuture)
        }
        return items
    }

    static func defaultAction(for a: MailAnalysis) -> String {
        switch a.category {
        case .course: return a.actionRequired ? "按邮件要求处理课程事项" : "查看课程通知"
        case .career: return a.actionRequired ? "在截止前报名/投递" : "查看岗位详情"
        case .admin: return a.actionRequired ? "按通知要求完成办理" : "查看行政通知"
        case .event: return "查看活动详情并按需报名"
        case .personal: return "回复对方"
        default: return "查看邮件"
        }
    }

    // MARK: 列表辅助

    static func inWindow(_ analyses: [MailAnalysis], since start: Date, now: Date = Date()) -> [MailAnalysis] {
        analyses.filter { $0.mail.received >= start && $0.mail.received <= now }
    }

    /// 重点邮件：重要度 ≥4 的非噪音邮件（不要求在窗口内时传 windowStart = .distantPast）
    static func highlights(_ analyses: [MailAnalysis], since start: Date, now: Date = Date(), limit: Int = 5) -> [MailAnalysis] {
        inWindow(analyses, since: start, now: now)
            .filter { $0.category != .noise && $0.importance >= 4 }
            .sorted(by: importanceThenDeadline)
            .prefix(limit).map { $0 }
    }

    /// 需要你处理：actionRequired 的非噪音邮件，按重要度与截止时间
    static func actionItems(_ analyses: [MailAnalysis], since start: Date, now: Date = Date(), limit: Int = 6) -> [MailAnalysis] {
        inWindow(analyses, since: start, now: now)
            .filter { $0.category != .noise && $0.actionRequired }
            .sorted(by: importanceThenDeadline)
            .prefix(limit).map { $0 }
    }

    static func categoryItems(_ analyses: [MailAnalysis], category: MailCategory, since start: Date = .distantPast, now: Date = Date()) -> [MailAnalysis] {
        inWindow(analyses, since: start, now: now)
            .filter { $0.category == category }
            .sorted(by: importanceThenDeadline)
    }

    static func importanceThenDeadline(_ a: MailAnalysis, _ b: MailAnalysis) -> Bool {
        if a.importance != b.importance { return a.importance > b.importance }
        let da = a.primaryDeadline?.date ?? .distantFuture
        let db = b.primaryDeadline?.date ?? .distantFuture
        if da != db { return da < db }
        return a.mail.received > b.mail.received
    }

    /// 分类页"智能排序"：重要度优先；同级里未过期的临近截止在前，其余按收到时间从新到旧
    static func smartOrder(_ a: MailAnalysis, _ b: MailAnalysis, now: Date = Date()) -> Bool {
        if a.importance != b.importance { return a.importance > b.importance }
        let today = calendar.startOfDay(for: now)
        let da = a.primaryDeadline?.date, db = b.primaryDeadline?.date
        let aa = da.map { $0 >= today } ?? false
        let ab = db.map { $0 >= today } ?? false
        if aa != ab { return aa }
        if aa, ab, let x = da, let y = db, x != y { return x < y }
        return a.mail.received > b.mail.received
    }

    // MARK: 构建汇总

    static func buildDigest(kind: DigestKind, analyses: [MailAnalysis], urgent: [UrgentItem], now: Date = Date()) -> Digest {
        let start = windowStart(for: kind, now: now)
        let win = inWindow(analyses, since: start, now: now)
        let noiseCount = win.filter { $0.category == .noise }.count
        let actionable = win.filter { $0.category != .noise && $0.category != .other && ($0.importance >= 3 || $0.actionRequired) }.count

        var counts: [MailCategory: Int] = [:]
        for a in win { counts[a.category, default: 0] += 1 }
        var senders: [String: Int] = [:]
        for a in win where a.category != .noise { senders[a.mail.displaySender, default: 0] += 1 }
        let topSenders = senders.sorted { $0.value > $1.value }.prefix(3).map { ($0.key, $0.value) }

        // 窗口内的紧急事务：有截止日在本窗口范围内，或邮件本身在窗口内收到
        var scopedUrgent = urgent.filter { item in
            guard let d = item.deadline?.date else { return false }
            let deadlineIn = d >= start && d <= now.addingTimeInterval(Double(kind.windowDays) * 86400)
            return deadlineIn || item.mail.received >= start
        }
        // 去重：同一标题前 18 字 + 同一天
        var seen = Set<String>()
        scopedUrgent = scopedUrgent.filter { item in
            let t = String(item.mail.cleanSubject.prefix(18))
            let k = t + "|" + dayKey(item.deadline?.date ?? item.mail.received)
            return seen.insert(k).inserted
        }
        scopedUrgent.sort {
            let order: [UrgencyLevel: Int] = [.overdue: 0, .critical: 1, .soon: 2, .watch: 3, .later: 4]
            let l = order[$0.level] ?? 9, r = order[$1.level] ?? 9
            if l != r { return l < r }
            return ($0.deadline?.date ?? .distantFuture) < ($1.deadline?.date ?? .distantFuture)
        }

        let stats = DigestStats(total: win.count, actionable: actionable, urgent: scopedUrgent.count,
                                noise: noiseCount, categoryCounts: counts, topSenders: topSenders)

        var sections: [DigestSection] = []

        // ① 限时截止
        let urgentLines = scopedUrgent.prefix(5).map { item -> String in
            let dl = item.deadline.map { DigestBuilder.formatDeadline($0) } ?? "无截止时间"
            return "【\(item.category.title)】\(item.mail.cleanSubject)：\(item.action)（\(dl)）"
        }
        if !urgentLines.isEmpty {
            sections.append(DigestSection(title: "限时截止", symbol: "clock.badge.exclamationmark", lines: Array(urgentLines)))
        }

        // ② 需要你处理（没有截止时间的那部分）
        let urgentMailIDs = Set(scopedUrgent.map { $0.mail.id })
        let actionLines = actionItems(analyses, since: start, now: now, limit: 8)
            .filter { !urgentMailIDs.contains($0.mail.id) }
            .prefix(4)
            .map { "【\($0.category.title)】\($0.trimmedSummary) → \($0.trimmedAction.isEmpty ? defaultAction(for: $0) : $0.trimmedAction)" }
        if !actionLines.isEmpty {
            sections.append(DigestSection(title: "需要你处理", symbol: "checklist", lines: Array(actionLines)))
        }

        // ③ 重点
        let shownIDs = urgentMailIDs.union(Set(actionItems(analyses, since: start, now: now, limit: 8).map { $0.mail.id }))
        let focusLines = highlights(analyses, since: start, now: now, limit: 8)
            .filter { !shownIDs.contains($0.mail.id) }
            .prefix(5)
            .map { "【\($0.category.title)】\($0.trimmedSummary)" }
        if !focusLines.isEmpty {
            sections.append(DigestSection(title: "值得重点看", symbol: "star.fill", lines: Array(focusLines)))
        }

        // ④ 分类概览
        let catLines = MailCategory.allCases.compactMap { c -> String? in
            let n = counts[c] ?? 0
            guard n > 0 else { return nil }
            return "\(c.title) \(n) 封"
        }
        if !catLines.isEmpty {
            sections.append(DigestSection(title: "分类概览", symbol: "chart.pie.fill", lines: catLines))
        }

        let headline = ruleHeadline(kind: kind, stats: stats, urgentCount: scopedUrgent.count, now: now)

        return Digest(kind: kind, generatedAt: now, windowStart: start, windowEnd: now, headline: headline,
                      stats: stats, sections: sections)
    }

    private static func ruleHeadline(kind: DigestKind, stats: DigestStats, urgentCount: Int, now: Date) -> String {
        let windowText = kind == .daily ? "过去 24 小时" : "近 7 天"
        if stats.total == 0 {
            return "\(windowText)内暂无新邮件"
        }
        var parts: [String] = ["\(windowText)收到 \(stats.total) 封"]
        if urgentCount > 0 { parts.append("\(urgentCount) 件临近截止") }
        if stats.actionable > 0 { parts.append("\(stats.actionable) 封值得处理") }
        if stats.noise > 0 { parts.append("\(stats.noise) 封群发可略过") }
        return parts.joined(separator: "，")
    }

    // MARK: 日期文案

    static func formatDeadline(_ d: Deadline) -> String {
        let f = LLMService.hkDateFormatter(d.hasTime ? "M月d日 HH:mm" : "M月d日")
        return f.string(from: d.date)
    }

    static func shortDate(_ date: Date) -> String {
        LLMService.hkDateFormatter("M/d").string(from: date)
    }

    static func relativeDay(_ date: Date, now: Date = Date()) -> String {
        let cal = calendar
        let d0 = cal.startOfDay(for: date)
        let n0 = cal.startOfDay(for: now)
        let diff = cal.dateComponents([.day], from: n0, to: d0).day ?? 0
        switch diff {
        case 0: return "今天"
        case 1: return "明天"
        case 2: return "后天"
        case -1: return "昨天"
        case 3...: return "\(diff) 天后"
        default: return "\(-diff) 天前"
        }
    }

    /// 徽标文案：如 "3 天后"、"已过期 2 天"、"今天 23:59"
    static func deadlineBadge(_ d: Deadline, now: Date = Date()) -> String {
        let f = LLMService.hkDateFormatter(d.hasTime ? "HH:mm" : "M月d日")
        switch DeadlineParser.urgency(for: d, now: now) {
        case .overdue:
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: d.date), to: calendar.startOfDay(for: now)).day ?? 0
            return days >= 1 ? "已过期 \(days) 天" : "已过期"
        case .critical, .soon:
            return relativeDay(d.date, now: now) + " " + f.string(from: d.date)
        case .watch:
            return "\(relativeDay(d.date, now: now)) · \(formatDeadline(d))"
        case .later:
            return formatDeadline(d)
        }
    }
}
