import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: MailStore
    @Binding var tab: Tab?

    private var dailyStart: Date { store.daily?.windowStart ?? store.now.addingTimeInterval(-86400) }
    private var dailyHighlights: [MailAnalysis] { DigestBuilder.highlights(store.analyses, since: dailyStart, limit: 99) }
    private var dailyActions: [MailAnalysis] { DigestBuilder.actionItems(store.analyses, since: dailyStart, limit: 99) }

    /// 没有截止时间、但仍需你行动的邮件（近 7 天）
    private var pendingActions: [MailAnalysis] {
        let urgentIDs = Set(store.urgent.map { $0.mail.id })
        let weekStart = Calendar.current.date(byAdding: .day, value: -7, to: store.now) ?? store.now
        return store.analyses
            .filter { $0.category != .noise && $0.category != .other && $0.actionRequired && !urgentIDs.contains($0.mail.id) }
            .filter { $0.mail.received >= weekStart }
            .sorted(by: DigestBuilder.importanceThenDeadline)
    }

    private var categoryCounts: [MailCategory: Int] {
        var c: [MailCategory: Int] = [:]
        for a in store.analyses { c[a.category, default: 0] += 1 }
        return c
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: store.now)
        switch h {
        case 5..<12: return "早上好"
        case 12..<18: return "下午好"
        default: return "晚上好"
        }
    }

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: 20) {
                header
                overviewCard
                prioritySection
                highlightsSection
                categorySection
                weeklySection
                footerNote
            }
            .padding(26)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: 顶部

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(greeting)，你的邮件已整理好")
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                Text("\(Formatters.dayTitle(store.now)) · 共 \(store.mails.count) 封邮件" + aiSummaryText)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await store.refresh(userInitiated: true) }
            } label: {
                HStack(spacing: 5) {
                    if store.phase.isLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(store.phase.isLoading ? "更新中…" : "刷新")
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .disabled(store.phase.isLoading)
            .keyboardShortcut("r", modifiers: .command)
            .help("立即刷新邮件（⌘R）")
        }
    }

    private var aiSummaryText: String {
        switch store.aiState {
        case .done: return " · AI 已分析 \(store.aiAnalyzedCount) 封"
        case .running: return " · AI 分析中"
        case .needsKey: return " · 未配置 AI 密钥，使用本地规则"
        case .failed: return " · AI 分析失败，使用本地规则"
        case .off: return " · 本地规则分类"
        case .idle: return ""
        }
    }

    // MARK: AI 概览卡

    private var overviewCard: some View {
        Card(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(LinearGradient(colors: [.indigo, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                        Image(systemName: "sparkles")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("AI 每日概览")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                        Text("大模型阅读近期邮件后给出的结论与建议")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    AIStateChip(state: store.aiState, analyzed: store.aiAnalyzedCount)
                }

                overviewContent

                Divider()

                HStack(spacing: 26) {
                    Spacer(minLength: 0)
                    StatChip(value: "\(store.daily?.stats.total ?? 0)", label: "24h 新邮件", color: .accentColor, symbol: "tray.full.fill")
                    Spacer(minLength: 0)
                    StatChip(value: "\(dailyHighlights.count)", label: "重点", color: .orange, symbol: "star.fill")
                    Spacer(minLength: 0)
                    StatChip(value: "\(store.urgent.filter { $0.level != .overdue }.count)", label: "限时紧急", color: .red, symbol: "clock.badge.exclamationmark")
                    Spacer(minLength: 0)
                    StatChip(value: "\(store.daily?.stats.actionable ?? 0)", label: "值得处理", color: .green, symbol: "checkmark.circle.fill")
                    Spacer(minLength: 0)
                    StatChip(value: "\(store.daily?.stats.noise ?? 0)", label: "群发可略过", color: .gray, symbol: "megaphone.fill")
                    Spacer(minLength: 0)
                }
            }
        }
    }

    @ViewBuilder
    private var overviewContent: some View {
        if let ov = store.overviews[.daily] {
            VStack(alignment: .leading, spacing: 8) {
                Text(ov.headline)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Text(ov.overview)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Text("AI 生成于 \(Formatters.clock(ov.generatedAt)) · 基于 \(store.aiAnalyzedCount) 封邮件")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        } else {
            switch store.aiState {
            case .running(let done, let total):
                VStack(alignment: .leading, spacing: 8) {
                    if total > 0 {
                        ProgressView(value: Double(done), total: Double(max(total, 1)))
                            .progressViewStyle(.linear)
                            .tint(.indigo)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Text(total > 0 ? "大模型正在阅读并分类邮件 \(done)/\(total)…" : "正在准备大模型分析…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            case .needsKey:
                HStack(spacing: 10) {
                    Image(systemName: "key.horizontal.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("还没有配置大模型密钥").font(.system(size: 13, weight: .semibold))
                        Text("当前使用本地规则完成分类与摘要。配置后可获得更准确的分类、摘要与行动建议。")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("前往设置") { tab = .settings }.buttonStyle(.borderedProminent).controlSize(.small)
                }
            case .failed(let msg):
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("大模型分析失败，已自动回退到本地规则").font(.system(size: 13, weight: .semibold))
                        Text(msg).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(3)
                    }
                    Spacer()
                    Button("重试") { store.rerunAIAnalysis() }.buttonStyle(.bordered).controlSize(.small)
                }
            case .idle:
                EmptyHint(symbol: "hourglass", text: "等待大模型分析…")
            case .done:
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.daily?.headline ?? "暂无概览")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                    Text("AI 概览暂未生成，当前显示规则汇总。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    if let e = store.aiError, !e.isEmpty {
                        Text(e).font(.system(size: 10.5)).foregroundStyle(.orange).lineLimit(2)
                    }
                }
            case .off:
                HStack(spacing: 10) {
                    Image(systemName: "cpu").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.daily?.headline ?? "暂无概览").font(.system(size: 15, weight: .semibold, design: .rounded))
                        Text("大模型分析未启用，当前为本地规则分类。可在设置中开启并填入密钥。")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("前往设置") { tab = .settings }.buttonStyle(.bordered).controlSize(.small)
                }
            }
        }
    }

    // MARK: 需要优先处理

    private var priorityEntries: [(id: String, urgent: UrgentItem?, action: MailAnalysis?)] {
        var out: [(id: String, urgent: UrgentItem?, action: MailAnalysis?)] = []
        // 首页优先展示还没过期的；已过期的事项收在「紧急事务」页底部
        let upcoming = store.urgent.filter { $0.level != .overdue }
        for u in (upcoming.isEmpty ? store.urgent : upcoming).prefix(4) { out.append((u.id, u, nil)) }
        for a in pendingActions.prefix(3) { out.append(("action|" + a.mail.id, nil, a)) }
        if out.count > 6 { out = Array(out.prefix(6)) }
        return out
    }

    private var prioritySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "需要优先处理", symbol: "flame.fill", accent: .red,
                          trailing: "\(store.urgent.count + pendingActions.count) 项")
            if priorityEntries.isEmpty {
                Card(padding: 14) {
                    EmptyHint(symbol: "checkmark.seal.fill", text: "近期没有临近截止或需要你行动的事项，安心处理重要邮件即可。")
                }
            } else {
                Card(padding: 6) {
                    VStack(spacing: 0) {
                        ForEach(Array(priorityEntries.enumerated()), id: \.element.id) { idx, entry in
                            if idx > 0 { Divider().padding(.horizontal, 10) }
                            if let u = entry.urgent {
                                Button { store.selected = u.mail } label: {
                                    UrgentRowView(item: u)
                                }
                                .buttonStyle(.plain)
                            } else if let a = entry.action {
                                Button { store.selected = a.mail } label: {
                                    ActionRowView(analysis: a)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        if store.urgent.count > 4 {
                            Divider().padding(.horizontal, 10)
                            Button {
                                tab = .urgent
                            } label: {
                                HStack {
                                    Spacer()
                                    Text("查看全部 \(store.urgent.count) 项紧急事务")
                                        .font(.system(size: 11.5, weight: .medium))
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 10, weight: .semibold))
                                    Spacer()
                                }
                                .foregroundStyle(.red)
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: 重点

    private var highlightsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "过去 24 小时的重点", symbol: "star.fill", accent: .orange,
                          trailing: dailyHighlights.isEmpty ? nil : "\(dailyHighlights.count) 封")
            if dailyHighlights.isEmpty {
                Card(padding: 14) {
                    EmptyHint(symbol: "tray", text: "过去 24 小时还没有被判定为「重要」的新邮件。")
                }
            } else {
                Card(padding: 8) {
                    VStack(spacing: 0) {
                        ForEach(Array(dailyHighlights.prefix(4).enumerated()), id: \.element.mail.id) { idx, a in
                            if idx > 0 { Divider().padding(.horizontal, 10) }
                            TappableMailRow(mail: a.mail, analysis: a) { store.selected = a.mail }
                        }
                    }
                }
            }
        }
    }

    // MARK: 分类一览

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "按类别浏览", symbol: "square.grid.2x2.fill", accent: .accentColor,
                          trailing: "共 \(store.mails.count) 封")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                ForEach(MailCategory.allCases) { c in
                    CategoryTile(category: c, count: categoryCounts[c] ?? 0) {
                        tab = .category(c)
                    }
                }
            }
        }
    }

    // MARK: 本周回顾

    @ViewBuilder
    private var weeklySection: some View {
        if let w = store.weekly {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "本周回顾", symbol: "calendar", accent: .indigo, trailing: "近 7 天")
                Card(padding: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 26) {
                            StatChip(value: "\(w.stats.total)", label: "收到", color: .accentColor, symbol: "tray.full.fill")
                            StatChip(value: "\(w.stats.actionable)", label: "值得处理", color: .green, symbol: "checkmark.circle.fill")
                            StatChip(value: "\(w.stats.urgent)", label: "限时截止", color: .orange, symbol: "clock.fill")
                            StatChip(value: "\(w.stats.noise)", label: "群发可略过", color: .gray, symbol: "megaphone.fill")
                            Spacer()
                            if let ov = store.overviews[.weekly] {
                                Text("AI 生成于 \(Formatters.clock(ov.generatedAt))")
                                    .font(.system(size: 10)).foregroundStyle(.tertiary)
                            }
                        }
                        Divider()
                        if let ov = store.overviews[.weekly] {
                            Text(ov.headline)
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .fixedSize(horizontal: false, vertical: true)
                            Text(ov.overview)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        } else {
                            Text(w.headline)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                            if let first = w.sections.first(where: { $0.title == "限时截止" }) ?? w.sections.first(where: { $0.title == "值得重点看" }) {
                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(first.lines.prefix(3), id: \.self) { line in
                                        Text("• " + line).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                            }
                        }
                        let counts = w.stats.categoryCounts
                        HStack(spacing: 6) {
                            ForEach(MailCategory.allCases) { c in
                                if let n = counts[c], n > 0 {
                                    TagPill(text: "\(c.title) \(n)", color: Design.accent(for: c))
                                }
                            }
                            Spacer()
                        }
                    }
                }
            }
        }
    }

    private var footerNote: some View {
        HStack(spacing: 5) {
            Image(systemName: "lock.shield")
            Text("所有邮件只保存在本机；仅在你启用 AI 分析后，邮件节选才会发送给你配置的大模型接口。")
            Spacer()
        }
        .font(.system(size: 10))
        .foregroundStyle(.tertiary)
        .padding(.top, 2)
    }
}
