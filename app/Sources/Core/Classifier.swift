import Foundation

// MARK: - 本地规则分类器（AI 不可用时的回退，也是 AI 结果的兜底）

enum Classifier {

    // 群发 / 噪音发件人（这些地址几乎只会发摘要类邮件）
    static let bulkSenders: Set<String> = [
        "bulkemail@info.hku.hk", "soconnect@cedars.hku.hk", "esgri@hku.hk",
        "fbecomm@hku.hk", "noreply@keynotes.hku.hk", "noreply@pkusimulator.com"
    ]

    // 与求职相关、但单封价值高的发件人
    static let jobSenders: Set<String> = [
        "tpgfbecareer@hku.hk", "careers@cedars.hku.hk", "bscareers@hku.hk"
    ]

    // 课程与教务
    static let academicSenders: Set<String> = [
        "msmkt@hku.hk", "moodle@info.hku.hk", "exam@hku.hk", "reg1@hku.hk",
        "no_reply_sisacc1@hku.hk", "nsman@hku.hk",
        "fbefacse@hku.hk", "mscglobalmodules@hku.hk", "fbe.mastersupport@hku.hk",
        "fbe.masterenrichment@hku.hk"
    ]

    static let financeSenders: Set<String> = ["feo_student@info.hku.hk"]

    /// 规则引擎内部使用的旧式标签（v1 的九分法），只用于给回退结果挑类别与文案
    private enum RuleClass { case noise, job, jobDigest, academic, finance, admin, event, personal, other }
    private enum RuleKind { case cancellation, scheduleChange, venue, attendance, exam, enrollment, grade, assignment, admin }

    // MARK: 主题特征

    private static let noiseSubject =
        #"(?i)(daily notices|weekly events digest|daily jobs\s*&\s*career events|e-newsletter|ngo report|latest internships and job opportunities|upcoming company events|newsletter|digest|verification code|digital receipt|submission confirmation|sign-in code|yenching university|与你共享|shared .* with you|out of office)"#

    private static let jobStrongSubject =
        #"(?i)(internship|vacanc|job opening|hiring|recruit(?:ment)? talk|company visit|business trek|campus talk|career fair|placement|graduate (?:programme|program|scheme|trainee)|management trainee|talent programme|position\s*[::]|apply now|cdt event|employer)"#

    private static let jobDigestSubject =
        #"(?i)(latest internships and job opportunities|upcoming company events|daily jobs|weekly job|job digest|job opportunities.*(?:19|20)\d\d|career resources|linkedin activation|exclusive for masters)"#

    private static let eventSubject =
        #"(?i)(coffee rave|bowling|gathering|mixer|party|lunch banquet|wellness corner|christmas|bakery|windbreaker|cultural day|house casual|social|tour|visit day|open day)"#

    private static let academicStrongSubject =
        #"(?i)(course (?:cancellation|cancellation|enrollment|enrolment)|add-?drop|attendance|timetable|examination|exam|grade|result|moodle|lecture|module \d|turnitin|assignment|submission|teaching plan|schedule update|venue change|proposal|capstone|orientation|personal particulars)"#

    private static let academicEventSubject =
        #"(?i)(briefing|info(?:rmation)? session|seminar|workshop|webinar|sharing)"#

    private static let actionWords =
        #"(?i)\b(action (?:is )?required|please (?:submit|complete|confirm|register|reply|pay|update|note|check|make)|you (?:are|will) (?:required|need)|must|urgent|important|reminder|deadline|due|warning|invoice|payment|overdue|outstanding|no later than|failure to|penalty|will be dropped|automatically dropped)\b|请|须|必须|务必|截止|逾期|警告|欠款|缴费"#

    private static let courseCodePattern = #"\b(MSMK|MSBA|MSMF|MECON|MSTAT)\s?(\d{4})(?![0-9])"#

    // MARK: 主入口

    static func analyze(_ mail: MailItem, now: Date = Date()) -> MailAnalysis {
        let subject = mail.cleanSubject
        let subjectClean = stripDateStamps(subject)
        let addr = mail.senderEmail
        let text = bodyText(mail)
        let head = subjectClean + "\n" + String(text.prefix(1500))

        var klass: RuleClass = .other
        var kind: RuleKind?
        var reasons: [String] = []

        let bulk = bulkSenders.contains(addr) || matches(noiseSubject, subjectClean)
        let jobSender = jobSenders.contains(addr)
        let academicSender = academicSenders.contains(addr)
        let code = courseCode(in: subject + " " + text)

        // ① 群发摘要 → 噪音（优先，避免把 "11 DEC 2026" 当截止日）
        if bulk {
            klass = .noise
            reasons.append("群发摘要")
        }

        // ② 缴费
        if klass != .noise && (financeSenders.contains(addr) ||
            (matches(#"(?i)(invoice|hku charges|payment due|outstanding balance|settle)"#, subjectClean)
             && !matches(#"(?i)scholarship"#, subjectClean))) {
            klass = .finance
            reasons.append("缴费/账单")
        }

        // ③ 求职：看主题，不看正文（正文页脚几乎都含 career 字样）
        if klass != .noise && klass != .finance {
            let isDigest = matches(jobDigestSubject, subjectClean)
            let isStrong = matches(jobStrongSubject, subjectClean)
            if isDigest && !isStrong {
                klass = .jobDigest
                reasons.append("招聘汇总")
            } else if isStrong || (jobSender && matches(#"(?i)(register|visit|trek|talk|fair|workshop|final call|limited|invitation|opportunit)"#, subjectClean)) {
                klass = .job
                reasons.append("招聘/职业活动")
            }
        }

        // ④ 学业：课程代码优先，其次是教务发件人 + 学业主题
        if klass != .noise && klass != .finance && klass != .job && klass != .jobDigest {
            let codeHit = code != nil && (matches(academicStrongSubject, subjectClean) || academicSender)
            if codeHit || (academicSender && matches(academicStrongSubject, subjectClean)) {
                klass = .academic
                kind = academicKind(subjectClean, text)
                reasons.append("课程事务")
            } else if academicSender && matches(academicEventSubject, subjectClean) {
                klass = .event
                reasons.append("学术活动")
            } else if academicSender {
                klass = .event
                reasons.append("院系活动")
            }
        }

        // ⑤ 活动（社交/院系）
        if klass == .other || klass == .event {
            if matches(eventSubject, subjectClean) { klass = .event }
        }

        // ⑥ 校方行政
        if klass == .other {
            if matches(#"(?i)(registry|election|personal particulars|scam|alert|survey|president|senate|faculty board|insurance|student account)"#, head) {
                klass = .admin
                reasons.append("校方通知")
            }
        }

        // ⑦ 个人往来
        if klass == .other {
            let isPeer = addr.hasSuffix("@connect.hku.hk")
            let isReply = matches(#"^(re|fw|fwd|回复|转发)\s*[:：]"#, subjectClean)
            if isPeer || (isReply && !bulk) {
                klass = .personal
                reasons.append("个人往来")
            }
        }

        // ⑧ 截止日期（带类别上下文）
        var extra: String?
        switch kind {
        case .enrollment, .cancellation?: extra = "begin|start(s|ing)?|opens?|commence|from|effective"
        case .exam?: extra = "held|venue|date|on"
        case .scheduleChange, .venue?: extra = "rescheduled?|moved?|changed? to|instead"
        default: extra = nil
        }
        var deadlines: [Deadline] = []
        if klass != .noise {
            deadlines = DeadlineParser.extract(from: subjectClean + "\n" + text, reference: mail.received, extraKeywords: extra)
        }
        if klass == .admin && !matches(#"(?i)(deadline|due|register by|registration|before|no later than|submit)"#, subjectClean + " " + String(text.prefix(800))) {
            deadlines = []
        }
        let primary = pickPrimary(deadlines, now: now)

        // ⑨ 是否需要你本人行动
        var action = matches(actionWords, subjectClean + " " + String(text.prefix(2000)))
        if kind == .attendance || kind == .cancellation || kind == .enrollment || kind == .exam { action = true }
        if klass == .finance { action = true }
        if let p = primary, DeadlineParser.urgency(for: p, now: now).rawValue <= 3 { action = true }
        if klass == .noise { action = false }

        // ⑩ 评分
        var score = 0.0
        switch klass {
        case .noise: score -= 8
        case .jobDigest: score -= 1
        case .job: score += 1.2
        case .academic: score += 3
        case .finance: score += 5
        case .admin: score += 2
        case .event: score -= 1.5
        case .personal: score += 1.5
        case .other: score += 0
        }
        switch kind {
        case .attendance?: score += 4
        case .cancellation?: score += 3
        case .exam?: score += 2
        case .enrollment?: score += 2
        case .assignment?: score += 1.5
        case .grade?: score += 1
        default: break
        }
        if action { score += 1.5 }
        if let p = primary {
            switch DeadlineParser.urgency(for: p, now: now) {
            case .critical: score += 5
            case .soon: score += 3
            case .watch: score += 1.5
            case .overdue: score += 0.5
            case .later: break
            }
        }
        if mail.hasAttachments { score += 0.3 }
        if !mail.isRead { score += 0.5 }
        let age = max(0, Calendar.current.dateComponents([.day], from: mail.received, to: now).day ?? 0)
        score -= min(Double(age) * 0.05, 1.5)

        // 映射到 v2 的七类
        let category: MailCategory
        switch klass {
        case .noise: category = .noise
        case .job, .jobDigest: category = .career
        case .academic: category = .course
        case .finance, .admin: category = .admin
        case .event: category = .event
        case .personal: category = .personal
        case .other: category = .other
        }

        let importance: Int
        switch score {
        case 6...: importance = 5
        case 4..<6: importance = 4
        case 2.4..<4: importance = 3
        case 1..<2.4: importance = 2
        default: importance = 1
        }

        let kindLabel = ruleKindLabel(klass: klass, kind: kind)
        let summary = ruleSummary(mail: mail, klass: klass, subject: subjectClean, text: text)
        let act = ruleAction(klass: klass, kind: kind, actionRequired: action)

        var org = ""
        var role = ""
        var channel = ""
        var link: String?
        if klass == .job {
            let c = companyName(subject: subjectClean, text: text, sender: mail.displaySender, addr: addr)
            org = c == "未标注公司" ? "" : c
            let r = roleName(subject: subjectClean, text: text)
            role = r == "—" ? "" : r
            channel = channelName(text: text, sender: addr)
            link = firstRelevantLink(text)
        } else if klass == .admin || klass == .academic || klass == .finance {
            link = firstRelevantLink(text)
        }

        return MailAnalysis(mail: mail, category: category, kind: kindLabel,
                            summary: summary, action: act, actionRequired: action,
                            importance: importance, deadlines: deadlines, primaryDeadline: primary,
                            courseCode: code, org: org.isEmpty ? nil : org, role: role.isEmpty ? nil : role,
                            channel: channel.isEmpty ? nil : channel, link: link,
                            source: .rule, reasons: reasons, score: score)
    }

    // MARK: AI 结果 → MailAnalysis

    /// 把大模型返回的结构化结果转成界面使用的 MailAnalysis。
    /// 对 noise 做强制降权：不进入紧急事务，不给截止徽标与行动建议。
    static func analysis(from mail: MailItem, result: LLMResult, now: Date = Date()) -> MailAnalysis {
        let cat = result.resolvedCategory
        let isNoise = cat == .noise
        let importance = isNoise ? min(2, result.resolvedImportance) : result.resolvedImportance

        var parsed: [Deadline] = []
        if !isNoise {
            for d in result.deadlines {
                if let dl = parseLLMDeadline(d)  { parsed.append(dl) }
            }
            parsed.sort { $0.date < $1.date }
            // 去重（同一时刻只留一条）
            var seen = Set<Date>()
            parsed = parsed.filter { seen.insert($0.date).inserted }
            parsed = Array(parsed.prefix(3))
        }
        let primary = pickPrimary(parsed, now: now)
        let actionRequired = isNoise ? false : result.actionRequired
        let summary = result.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = result.kind.trimmingCharacters(in: .whitespacesAndNewlines)
        let action = isNoise ? "" : result.action.trimmingCharacters(in: .whitespacesAndNewlines)

        var score = Double(importance) * 10.0
        if actionRequired { score += 2 }
        if let p = primary, DeadlineParser.urgency(for: p, now: now).rawValue <= 2 { score += 3 }

        func clean(_ s: String) -> String? {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty || t == "—" || t == "-" || t.lowercased() == "n/a" || t.lowercased() == "none" { return nil }
            return t
        }
        let link = clean(result.link).flatMap { $0.hasPrefix("http") ? $0 : nil }

        return MailAnalysis(mail: mail, category: cat,
                            kind: kind.isEmpty ? cat.title : kind,
                            summary: summary.isEmpty ? ruleSummary(mail: mail, klass: .other, subject: mail.cleanSubject, text: bodyText(mail)) : summary,
                            action: action, actionRequired: actionRequired, importance: importance,
                            deadlines: parsed, primaryDeadline: primary,
                            courseCode: clean(result.courseCode), org: clean(result.org), role: clean(result.role),
                            channel: clean(result.channel), link: link,
                            source: .ai, reasons: [], score: score)
    }

    static func parseLLMDeadline(_ d: LLMDeadline) -> Deadline? {
        let s = d.date.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let hasTime = s.contains(":")
        let formats = hasTime ? ["yyyy-MM-dd HH:mm", "yyyy-M-d HH:mm", "yyyy/MM/dd HH:mm", "yyyy-MM-dd'T'HH:mm"]
                              : ["yyyy-MM-dd", "yyyy-M-d", "yyyy/MM/dd"]
        var parsed: Date?
        for f in formats {
            let df = LLMService.hkDateFormatter(f)
            if let x = df.date(from: s) { parsed = x; break }
        }
        guard let date = parsed else { return nil }
        let raw = (d.raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let ctx = raw.isEmpty ? s : raw
        return Deadline(date: date, raw: raw.isEmpty ? s : raw, context: ctx, hasTime: hasTime)
    }

    /// 首选截止日期：优先最近的未来日期；都已过期则取最近过期日
    static func pickPrimary(_ ds: [Deadline], now: Date) -> Deadline? {
        guard !ds.isEmpty else { return nil }
        let future = ds.filter { $0.date >= Calendar.current.startOfDay(for: now) }
        if let f = future.min(by: { $0.date < $1.date }) { return f }
        return ds.min(by: { $0.date > $1.date })
    }

    // MARK: 规则文案

    private static func ruleKindLabel(klass: RuleClass, kind: RuleKind?) -> String {
        switch klass {
        case .noise: return "每日简报"
        case .finance: return "缴费账单"
        case .job: return "岗位机会"
        case .jobDigest: return "招聘汇编"
        case .academic:
            switch kind {
            case .cancellation: return "课程取消"
            case .scheduleChange: return "调课改期"
            case .venue: return "教室变更"
            case .attendance: return "考勤提醒"
            case .exam: return "考试安排"
            case .enrollment: return "选课注册"
            case .grade: return "成绩通知"
            case .assignment: return "作业截止"
            default: return "教务通知"
            }
        case .admin: return "校方通知"
        case .event: return "活动邀请"
        case .personal: return "个人往来"
        case .other: return "其他"
        }
    }

    private static func ruleSummary(mail: MailItem, klass: RuleClass, subject: String, text: String) -> String {
        if klass == .noise { return subject.isEmpty ? "群发通知" : String(subject.prefix(44)) }
        let line = summaryLine(subject: subject, text: text)
        let clean = line.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return String(clean.prefix(80))
    }

    private static func ruleAction(klass: RuleClass, kind: RuleKind?, actionRequired: Bool) -> String {
        guard actionRequired else { return "" }
        switch klass {
        case .finance: return "登录 HKU Portal → SIS 缴费"
        case .academic:
            switch kind {
            case .attendance: return "核对考勤记录，如有误回信申诉"
            case .cancellation: return "留意 Add-Drop 窗口，改选替代课"
            case .exam: return "核对时间地点，安排复习"
            case .assignment: return "按截止时间提交作业/提案"
            case .enrollment: return "在选课系统完成操作"
            default: return "查看邮件并按要求处理"
            }
        case .job, .jobDigest: return "按邮件渠道报名/投递"
        case .admin: return "按通知要求核对或登记"
        case .personal: return "回复对方"
        case .event: return "按需报名参加"
        default: return "查看邮件并按要求处理"
        }
    }

    // MARK: 主题清洗

    /// 去掉主题里的日期戳：`(11 DEC 2026)`、`(Dec 14-20, 2026)`、`(Dec 9)`
    static func stripDateStamps(_ s: String) -> String {
        let pattern = #"\s*[\(（][^\)）]{0,40}(?:JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC|20\d{2}|\d{1,2}\s*月)[^\)）]{0,40}[\)）]"#
        var out = s
        if let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            out = re.stringByReplacingMatches(in: out, options: [], range: NSRange(out.startIndex..., in: out), withTemplate: "")
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 找公司 / 岗位 / 渠道

    private static func companyName(subject: String, text: String, sender: String, addr: String) -> String {
        // 1) 标题里的明确公司：Company Visit – JD Hong Kong
        let subjectPatterns = [
            #"(?i)(?:^|\]\s*)([A-Z][A-Za-z0-9&.'’\- ]{2,40}?)\s+(?:club visit|company visit|site visit|campus talk)"#,
            #"(?i)(?:company visit|business trek|recruitment talk|campus talk|club visit|court visit)\s*[-–—:|]\s*([^\(（|]{2,60})"#,
            #"(?i)(?:internship|position|vacancy|opening|opportunity)\s*[-–—:]\s*([^\(（|]{2,60})"#,
            #"(?i)\bat\s+([A-Z][A-Za-z0-9&.'’\- ]{2,40}?)(?:\s*[\(（,|]|$)"#
        ]
        for p in subjectPatterns {
            if let m = firstMatch(p, subject) {
                let c = cleanupCompany(m[1])
                if isValidCompany(c) { return c }
            }
        }
        // 2) 正文里的 Company / Employer 字段
        if let m = firstMatch(#"(?i)(?:company|organisation|organization|employer)\s*[::]\s*([^\n]{2,50})"#, text) {
            let c = cleanupCompany(m[1])
            if isValidCompany(c) { return c }
        }
        // 3) 发件人是机构（CEDARS/CDT）时，标题里常直接写公司名
        if matches(#"(?i)(cedars|cdt|tpgfbecareer|bscareers)"#, addr) {
            let parts = subject.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            if let last = parts.last {
                let c = cleanupCompany(last.replacingOccurrences(of: "Register Now", with: ""))
                if isValidCompany(c) { return c }
            }
        }
        // 兜底：从标题里取第一个像公司名的短语
        let stripped = subject.replacingOccurrences(of: "[CDT Event]", with: "")
            .replacingOccurrences(of: "Register Now", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " |-–—:"))
        if let m = firstMatch(#"([A-Z][A-Za-z0-9&.'’\-]{2,}(?:\s+[A-Z][A-Za-z0-9&.'’\-]{1,}){0,3})"#, stripped) {
            let c2 = cleanupCompany(m[1])
            if isValidCompany(c2) { return c2 }
        }
        if isValidCompany(sender) { return sender }
        return "未标注公司"
    }

    private static func cleanupCompany(_ raw: String) -> String {
        var s = raw
        for junk in ["Register Now", "Final Call", "Limited Spots Left", "Limited Spots", "Exclusive for Masters’ Student",
                     "Invitation to", "New", "HKUBS", "CDT", "|", "!", "❗"] {
            s = s.replacingOccurrences(of: junk, with: " ")
        }
        s = s.replacingOccurrences(of: "  ", with: " ")
        s = s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—:,.")))
        return s
    }

    private static func isValidCompany(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.count < 2 || t.count > 60 { return false }
        let low = t.lowercased()
        let bad = ["register", "final call", "limited", "your ", "our ", "this ", "the ", "click", "apply",
                   "career", "internship", "opportunity", "position", "job", "event", "workshop", "talk",
                   "deadline", "ddl", "reminder", "invitation", "notice", "update", "intro", "join"]
        if bad.contains(where: { low.hasPrefix($0) }) { return false }
        // 纯数字/日期
        if t.range(of: #"^\d"#, options: .regularExpression) != nil { return false }
        if t.contains(":") || t.contains("：") { return false }
        if t.uppercased() == t && t.count > 6 { return false }
        let alnum = t.filter { $0.isLetter || $0.isNumber }
        if alnum.count < 3 { return false }
        return true
    }

    private static func roleName(subject: String, text: String) -> String {
        let roles = ["Internship", "Intern", "Graduate Programme", "Graduate Program", "Management Trainee",
                     "Summer Analyst", "Analyst", "Associate", "Executive", "Manager", "Consultant",
                     "Trainee", "Officer", "Specialist", "Assistant"]
        for kw in roles where subject.range(of: kw, options: .caseInsensitive) != nil { return kw }
        if let m = firstMatch(#"(?i)(?:position|role|title)\s*[::]\s*([^\n]{2,40})"#, text) {
            let r = m[1].trimmingCharacters(in: .whitespaces)
            if r.count >= 3 { return r }
        }
        if matches(#"(?i)(company visit|business trek|campus talk|site visit|club visit)"#, subject) { return "活动/参访" }
        return "—"
    }

    private static func channelName(text: String, sender: String) -> String {
        let low = text.lowercased()
        if low.contains("tpg.hkubs.hku.hk") { return "HKUBS TPG Portal" }
        if low.contains("talentlink") || low.contains("jobs.hku.hk") { return "HKU TalentLink" }
        if low.contains("linkedin.com") { return "LinkedIn" }
        if low.contains("hkuportal") { return "HKU Portal" }
        if let link = firstRelevantLink(text), let host = URL(string: link)?.host {
            return host.replacingOccurrences(of: "www.", with: "")
        }
        if sender.contains("tpgfbecareer") || sender.contains("cdt") { return "CDT（邮件报名）" }
        if sender.hasSuffix("@hku.hk") { return "邮件报名（回复发件人）" }
        return "邮件正文"
    }

    static func firstRelevantLink(_ text: String) -> String? {
        let blocked = ["qualtrics.com", "visaforchina", "facebook.com", "twitter.com", "x.com/", "instagram.com",
                       "youtube.com", "maps.google", "apple.com", "wa.me", "t.me", "weibo.com"]
        let preferred = [#"https?://[^\s<>"'）)]*forms\.(office|microsoft)\.com[^\s<>"'）)]*"#,
                         #"https?://[^\s<>"'）)]*docs\.google\.com/forms[^\s<>"'）)]*"#,
                         #"https?://[^\s<>"'）)]*eventbrite[^\s<>"'）)]*"#,
                         #"https?://[^\s<>"'）)]*(?:apply|career|job|register|talent|recruit)[^\s<>"'）)]*"#,
                         #"https?://[^\s<>"'）)]+"#]
        for p in preferred {
            guard let re = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]) else { continue }
            for m in re.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text)) {
                guard let r = Range(m.range, in: text) else { continue }
                let link = String(text[r])
                if link.count < 14 { continue }
                if blocked.contains(where: { link.lowercased().contains($0) }) { continue }
                return link
            }
        }
        return nil
    }

    // MARK: 学业类型（规则）

    private static func academicKind(_ subject: String, _ text: String) -> RuleKind? {
        // 主题优先：主题里出现的关键信号最可靠
        if let k = kindRule(subject) { return k }
        return kindRule(subject + " " + String(text.prefix(1500)))
    }

    private static func kindRule(_ s: String) -> RuleKind? {
        if matches(#"(?i)(cancel+ed|course cancellation|取消)"#, s) { return .cancellation }
        if matches(#"(?i)(venue change|change of venue|room change|教室|场地|moved to)"#, s) { return .venue }
        if matches(#"(?i)(reschedul|schedule (?:update|change)|postpone|make-?up class|改期|补课|调课)"#, s) { return .scheduleChange }
        if matches(#"(?i)(attendance|考勤|出席率|sign in|sign-in)"#, s) { return .attendance }
        if matches(#"(?i)(examination|exam(?:ination)? arrangement|final exam|考期|考试)"#, s) { return .exam }
        if matches(#"(?i)(add-?drop|enrol|enrollment|registration notice|选课|注册|dropped)"#, s) { return .enrollment }
        if matches(#"(?i)(course result|grade|成绩|transcript)"#, s) { return .grade }
        if matches(#"(?i)(assignment|proposal|submission|deadline|due |turnitin|作业|提交)"#, s) { return .assignment }
        return nil
    }

    // MARK: 工具

    static func bodyText(_ mail: MailItem) -> String {
        if let b = mail.body, !b.isEmpty { return b }
        return mail.preview
    }

    static func courseCode(in text: String) -> String? {
        firstMatch(courseCodePattern, text).flatMap { m in
            m.count > 2 ? "\(m[1])\(m[2])" : nil
        }
    }

    static func matches(_ pattern: String, _ text: String) -> Bool {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return false }
        return re.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func firstMatch(_ pattern: String, _ text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        guard let m = re.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            guard r.location != NSNotFound, let rr = Range(r, in: text) else { return "" }
            return String(text[rr])
        }
    }

    static func summaryLine(subject: String, text: String) -> String {
        let sentences = text.split(whereSeparator: { ".。\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count > 12 }
        if let hit = sentences.first(where: {
            matches(#"(?i)(cancel|reschedul|deadline|due|submit|register|venue|warning|exam|attendance)"#, $0)
        }) {
            return String(hit.prefix(140))
        }
        if let first = sentences.first { return String(first.prefix(140)) }
        return subject
    }
}
