import SwiftUI

// MARK: - 设计常量

enum Design {
    static let cardRadius: CGFloat = 14
    static let spacing: CGFloat = 16

    static func accent(for category: MailCategory) -> Color {
        switch category {
        case .course: return .blue
        case .career: return .purple
        case .admin: return .orange
        case .event: return .pink
        case .personal: return .teal
        case .noise: return .gray
        case .other: return .secondary
        }
    }

    static func color(for level: UrgencyLevel) -> Color {
        switch level {
        case .overdue: return .gray
        case .critical: return .red
        case .soon: return .orange
        case .watch: return .yellow
        case .later: return .secondary
        }
    }

    static func importanceColor(_ n: Int) -> Color {
        switch n {
        case 5: return .red
        case 4: return .orange
        case 3: return .blue
        default: return .secondary
        }
    }

    static func importanceLabel(_ n: Int) -> String {
        switch n {
        case 5: return "必须处理"
        case 4: return "重要"
        case 3: return "值得一看"
        case 2: return "可略读"
        default: return "可忽略"
        }
    }

    static func categoryTint(_ c: MailCategory) -> Color {
        accent(for: c).opacity(0.13)
    }
}

// MARK: - 卡片容器

struct Card<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Design.cardRadius, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Design.cardRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )
    }
}

// MARK: - 标题

struct SectionHeader: View {
    let title: String
    let symbol: String
    var accent: Color = .accentColor
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent)
            Text(title)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
            Spacer()
            if let t = trailing {
                Text(t)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - 统计小标签

struct StatChip: View {
    let value: String
    let label: String
    var color: Color = .secondary
    var symbol: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if let s = symbol {
                    Image(systemName: s).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
                }
                Text(value)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
            }
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 62, alignment: .leading)
    }
}

// MARK: - 徽标组件

struct CategoryChip: View {
    let category: MailCategory
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: category.symbol)
                .font(.system(size: compact ? 9 : 10, weight: .semibold))
            Text(category.title)
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
        }
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 2 : 3)
        .background(Design.categoryTint(category))
        .foregroundStyle(Design.accent(for: category))
        .clipShape(Capsule())
    }
}

struct ImportanceBadge: View {
    let importance: Int
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                Circle()
                    .fill(i < importance ? Design.importanceColor(importance) : Color.secondary.opacity(0.22))
                    .frame(width: compact ? 5 : 6, height: compact ? 5 : 6)
            }
            if !compact {
                Text(Design.importanceLabel(importance))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Design.importanceColor(importance))
            }
        }
    }
}

struct SourceBadge: View {
    let source: AnalysisSource
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: source.symbol)
                .font(.system(size: compact ? 9 : 10, weight: .semibold))
            if !compact {
                Text(source.label).font(.system(size: 10, weight: .medium))
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(source == .ai ? Color.indigo.opacity(0.13) : Color.secondary.opacity(0.12))
        .foregroundStyle(source == .ai ? Color.indigo : Color.secondary)
        .clipShape(Capsule())
        .help(source == .ai ? "由大模型分析" : "由本地规则分类（未使用大模型）")
    }
}

struct TagPill: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

// MARK: - 截止日徽标

struct DeadlineBadge: View {
    let level: UrgencyLevel
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: level.symbol)
                .font(.system(size: 10, weight: .bold))
            Text(text)
                .font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Design.color(for: level).opacity(0.15))
        .foregroundStyle(Design.color(for: level))
        .clipShape(Capsule())
    }
}

// MARK: - 邮件行

struct MailRow: View {
    let mail: MailItem
    let analysis: MailAnalysis?
    var showPreview: Bool = true
    var showCategory: Bool = true
    @EnvironmentObject var store: MailStore

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill((analysis.map { Design.accent(for: $0.category) } ?? .secondary).opacity(mail.isRead ? 0.35 : 0.9))
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(mail.displaySender)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    if !mail.isRead {
                        Circle().fill(Color.accentColor).frame(width: 5, height: 5)
                    }
                    if mail.hasAttachments {
                        Image(systemName: "paperclip").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let a = analysis, a.importance >= 4 {
                        ImportanceBadge(importance: a.importance, compact: true)
                    }
                    Text(Formatters.shortDateTime(mail.received, now: store.now))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Text(mail.cleanSubject)
                    .font(.system(size: 13, weight: mail.isRead ? .regular : .semibold))
                    .lineLimit(2)
                if showPreview {
                    Text(analysis?.trimmedSummary ?? mail.preview)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let a = analysis {
                    HStack(spacing: 6) {
                        if showCategory {
                            CategoryChip(category: a.category, compact: true)
                        }
                        if let d = a.primaryDeadline {
                            DeadlineBadge(level: DeadlineParser.urgency(for: d, now: store.now),
                                          text: DigestBuilder.deadlineBadge(d, now: store.now))
                        }
                        if a.importance >= 4 && a.category != .noise {
                            TagPill(text: a.kind, color: Design.accent(for: a.category))
                        }
                        if a.source == .rule && a.category != .noise {
                            SourceBadge(source: .rule, compact: true)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

// MARK: - 格式化

enum Formatters {
    static let zh: Locale = Locale(identifier: "zh_Hans_HK")

    static func shortDateTime(_ d: Date, now: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = zh
        f.timeZone = .current
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: now) {
            f.dateFormat = "HH:mm"
        } else if cal.isDate(d, inSameDayAs: cal.date(byAdding: .day, value: -1, to: now) ?? now) {
            return "昨天"
        } else if let days = cal.dateComponents([.day], from: d, to: now).day, days < 7 {
            f.dateFormat = "EEE"
        } else {
            f.dateFormat = "M/d"
        }
        return f.string(from: d)
    }

    static func deadlineText(_ d: Deadline, now: Date = Date()) -> String {
        DigestBuilder.deadlineBadge(d, now: now)
    }

    static func relative(_ d: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = zh
        f.unitsStyle = .short
        return f.localizedString(for: d, relativeTo: Date())
    }

    static func dayTitle(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = zh
        f.dateFormat = "M月d日 EEEE"
        return f.string(from: d)
    }

    static func clock(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = zh
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

    static func fullDateTime(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = zh
        f.dateFormat = "M月d日 HH:mm"
        return f.string(from: d)
    }
}

// MARK: - 滚动容器（截图模式下退化为普通容器，便于离屏渲染）

struct PageScroll<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        #if SNAPSHOT
        content
        #else
        ScrollView { content }
        #endif
    }
}
