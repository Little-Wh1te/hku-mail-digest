import Foundation

// MARK: - 邮件模型

struct MailItem: Identifiable, Codable, Hashable {
    let id: String
    var subject: String
    var senderName: String
    var senderAddress: String
    var received: Date
    var preview: String
    var body: String?
    var hasAttachments: Bool
    var isRead: Bool
    var importance: String
    var conversationId: String?
    var webLink: String?
    var toAddresses: [String]

    var senderDomain: String {
        guard let at = senderAddress.firstIndex(of: "@") else { return "" }
        return String(senderAddress[senderAddress.index(after: at)...]).lowercased()
    }

    var senderEmail: String { senderAddress.lowercased() }

    /// 用于合并"同一对话"的稳定键
    var threadKey: String { conversationId ?? id }

    var displaySender: String {
        let n = senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { return senderAddress }
        // 有些群发把邮箱塞进显示名
        if n.contains("@") && n.count > 30 { return senderAddress }
        return n
    }

    var cleanSubject: String {
        var s = subject.replacingOccurrences(of: "\n", with: " ")
        s = s.replacingOccurrences(of: "\r", with: "")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 紧急度

enum UrgencyLevel: Int, Codable, CaseIterable {
    case overdue = 0      // 已过期（仍展示，提示确认）
    case critical = 1     // ≤ 2 天
    case soon = 2         // ≤ 7 天
    case watch = 3        // ≤ 21 天
    case later = 4        // > 21 天

    var label: String {
        switch self {
        case .overdue: return "已过期"
        case .critical: return "紧急"
        case .soon: return "次紧急"
        case .watch: return "需关注"
        case .later: return "后续"
        }
    }

    var symbol: String {
        switch self {
        case .overdue: return "exclamationmark.triangle.fill"
        case .critical: return "flame.fill"
        case .soon: return "clock.badge.exclamationmark.fill"
        case .watch: return "calendar"
        case .later: return "calendar.badge.clock"
        }
    }
}

struct Deadline: Codable, Hashable {
    var date: Date
    var raw: String            // 原文片段，如 "by 10:00am, January 14, 2027"
    var context: String        // 上下文句子，便于解释
    var hasTime: Bool
}

// MARK: - 智能分类（v2）

/// 以「邮件要你做什么」为第一维度的七类分类法。
/// 重要度（importance）、是否需行动（actionRequired）、截止时间（deadlines）
/// 是独立于类别的第二维度：任何类别里的紧急邮件都会进入「紧急事务」与首页。
enum MailCategory: String, Codable, CaseIterable, Hashable, Identifiable {
    case course     // 课程学习
    case career     // 求职实习
    case admin      // 行政事务
    case event      // 活动讲座
    case personal   // 个人通信
    case noise      // 通知推广
    case other      // 其他

    var id: String { rawValue }

    var title: String {
        switch self {
        case .course: return "课程学习"
        case .career: return "求职实习"
        case .admin: return "行政事务"
        case .event: return "活动讲座"
        case .personal: return "个人通信"
        case .noise: return "通知推广"
        case .other: return "其他"
        }
    }

    var symbol: String {
        switch self {
        case .course: return "book.fill"
        case .career: return "briefcase.fill"
        case .admin: return "building.columns.fill"
        case .event: return "calendar"
        case .personal: return "person.2.fill"
        case .noise: return "megaphone.fill"
        case .other: return "tray.fill"
        }
    }

    /// 分类卡片/侧栏使用的一句话说明
    var blurb: String {
        switch self {
        case .course: return "课程通知、作业考试、选课与考勤"
        case .career: return "岗位、宣讲会、企业参访与职业活动"
        case .admin: return "学费奖助、签证住宿、选举与校园服务"
        case .event: return "讲座、社团、文体与社交"
        case .personal: return "老师同学的直接往来与小组讨论"
        case .noise: return "每日简报、周报汇编、回执验证码与推广"
        case .other: return "暂未归类的邮件"
        }
    }

    /// 是否属于「可整批略过」的邮件（不进入紧急事务与 AI 概览的重点）
    var isLowPriority: Bool { self == .noise }
}

enum AnalysisSource: String, Codable {
    case ai
    case rule

    var label: String { self == .ai ? "AI 分析" : "本地规则" }

    var symbol: String { self == .ai ? "sparkles" : "cpu" }
}

/// 单封邮件的分析结果。AI 可用时来自大模型，否则由本地规则生成（同一结构）。
struct MailAnalysis: Identifiable {
    let mail: MailItem
    let category: MailCategory
    let kind: String            // 2–6 字的具体类型标签，如 "作业截止"、"课程取消"
    let summary: String         // 一句话概括
    let action: String          // 建议行动，可为空串
    let actionRequired: Bool
    let importance: Int         // 1–5
    let deadlines: [Deadline]
    let primaryDeadline: Deadline?
    let courseCode: String?
    let org: String?
    let role: String?
    let channel: String?
    let link: String?
    let source: AnalysisSource
    let reasons: [String]       // 本地规则的判断依据（AI 结果为空）
    let score: Double           // 排序分（AI 结果按重要度换算）

    var id: String { mail.id }
    var urgency: UrgencyLevel { DeadlineParser.urgency(for: primaryDeadline) }
    var trimmedSummary: String {
        let s = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? mail.preview : s
    }
    var trimmedAction: String { action.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isImportant: Bool { importance >= 4 }
}

struct UrgentItem: Identifiable {
    var id: String { mail.id + "|" + (deadline?.date.description ?? "") }
    let mail: MailItem
    let deadline: Deadline?
    let level: UrgencyLevel
    let reason: String          // 为什么被列为紧急
    let action: String          // 建议动作
    let category: MailCategory
    var daysLeft: Int? {
        guard let d = deadline else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()),
                                               to: Calendar.current.startOfDay(for: d.date)).day
    }
}

// MARK: - 日报 / 周报

struct DigestSection: Identifiable {
    var id: String { title }
    let title: String
    let symbol: String
    let lines: [String]
}

struct Digest {
    let kind: DigestKind
    let generatedAt: Date
    let windowStart: Date
    let windowEnd: Date
    let headline: String
    let stats: DigestStats
    let sections: [DigestSection]
    var aiHeadline: String?
    var aiOverview: String?
    var aiGeneratedAt: Date?

    var plainText: String {
        var out = "【\(kind.title)】\(aiHeadline ?? headline)\n"
        if let ov = aiOverview, !ov.isEmpty { out += "AI 概览：\(ov)\n" }
        out += "统计：邮件 \(stats.total) 封｜需处理 \(stats.actionable) 项｜紧急 \(stats.urgent) 项"
        for c in MailCategory.allCases where (stats.categoryCounts[c] ?? 0) > 0 {
            out += "｜\(c.title) \(stats.categoryCounts[c] ?? 0)"
        }
        out += "\n"
        for s in sections where !s.lines.isEmpty {
            out += "\n▍\(s.title)\n"
            for l in s.lines { out += "• \(l)\n" }
        }
        return out
    }
}

enum DigestKind: String {
    case daily, weekly
    var title: String { self == .daily ? "日报" : "周报" }
    var windowDays: Int { self == .daily ? 1 : 7 }
}

struct DigestStats {
    var total = 0
    var actionable = 0
    var urgent = 0
    var noise = 0
    var categoryCounts: [MailCategory: Int] = [:]
    var topSenders: [(String, Int)] = []
}

// MARK: - 大模型结果

/// 大模型返回的单封邮件结果（同时用于落盘缓存）。
struct LLMDeadline: Codable, Hashable {
    var date: String   // "YYYY-MM-DD" 或 "YYYY-MM-DD HH:mm"（香港时间）
    var raw: String?

    init(date: String, raw: String? = nil) {
        self.date = date
        self.raw = raw
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = (try? c.decode(String.self, forKey: .date)) ?? ""
        raw = try? c.decodeIfPresent(String.self, forKey: .raw)
    }
}

struct LLMResult: Codable, Hashable {
    var id: String?
    var category: String
    var kind: String
    var summary: String
    var action: String
    var actionRequired: Bool
    var importance: Int
    var deadlines: [LLMDeadline]
    var courseCode: String
    var org: String
    var role: String
    var channel: String
    var link: String

    init(id: String? = nil, category: String, kind: String = "", summary: String = "",
         action: String = "", actionRequired: Bool = false, importance: Int = 2,
         deadlines: [LLMDeadline] = [], courseCode: String = "", org: String = "",
         role: String = "", channel: String = "", link: String = "") {
        self.id = id
        self.category = category
        self.kind = kind
        self.summary = summary
        self.action = action
        self.actionRequired = actionRequired
        self.importance = importance
        self.deadlines = deadlines
        self.courseCode = courseCode
        self.org = org
        self.role = role
        self.channel = channel
        self.link = link
    }

    enum CodingKeys: String, CodingKey {
        case id, category, kind, summary, action, importance, deadlines, org, role, channel, link
        case actionRequired = "action_required"
        case courseCode = "course_code"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try? c.decodeIfPresent(String.self, forKey: .id)
        category = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? "other"
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? ""
        summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? ""
        action = (try? c.decodeIfPresent(String.self, forKey: .action)) ?? ""
        if let b = try? c.decodeIfPresent(Bool.self, forKey: .actionRequired) {
            actionRequired = b
        } else if let s = try? c.decodeIfPresent(String.self, forKey: .actionRequired) {
            actionRequired = ["true", "yes", "1"].contains(s.lowercased())
        } else {
            actionRequired = false
        }
        if let i = try? c.decodeIfPresent(Int.self, forKey: .importance) {
            importance = i
        } else if let s = try? c.decodeIfPresent(String.self, forKey: .importance), let i = Int(s) {
            importance = i
        } else if let d = try? c.decodeIfPresent(Double.self, forKey: .importance) {
            importance = Int(d.rounded())
        } else {
            importance = 2
        }
        deadlines = (try? c.decodeIfPresent([LLMDeadline].self, forKey: .deadlines)) ?? []
        courseCode = (try? c.decodeIfPresent(String.self, forKey: .courseCode)) ?? ""
        org = (try? c.decodeIfPresent(String.self, forKey: .org)) ?? ""
        role = (try? c.decodeIfPresent(String.self, forKey: .role)) ?? ""
        channel = (try? c.decodeIfPresent(String.self, forKey: .channel)) ?? ""
        link = (try? c.decodeIfPresent(String.self, forKey: .link)) ?? ""
    }

    var resolvedCategory: MailCategory {
        MailCategory(rawValue: category.lowercased().trimmingCharacters(in: .whitespaces)) ?? .other
    }
    var resolvedImportance: Int { max(1, min(5, importance)) }
}

/// AI 概览（日报/周报各自一份）
struct LLMOverview: Codable, Hashable {
    var signature: String
    var headline: String
    var overview: String
    var generatedAt: Date
}
