import SwiftUI

struct UrgentView: View {
    @EnvironmentObject var store: MailStore

    private var groups: [(UrgencyLevel, [UrgentItem])] {
        let order: [UrgencyLevel] = [.critical, .soon, .watch, .overdue]
        return order.compactMap { lvl in
            let items = store.urgent.filter { $0.level == lvl }
            return items.isEmpty ? nil : (lvl, items)
        }
    }

    /// 近 7 天内需要你行动、但没有明确截止时间的邮件
    private var pendingActions: [MailAnalysis] {
        let urgentIDs = Set(store.urgent.map { $0.mail.id })
        let weekStart = Calendar.current.date(byAdding: .day, value: -7, to: store.now) ?? store.now
        return store.analyses
            .filter { $0.category != .noise && $0.category != .other && $0.actionRequired && !urgentIDs.contains($0.mail.id) }
            .filter { $0.mail.received >= weekStart }
            .sorted(by: DigestBuilder.importanceThenDeadline)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "紧急事务", subtitle: subtitle,
                       symbol: "flame.fill", tint: .red)
            if store.urgent.isEmpty && pendingActions.isEmpty {
                emptyState
            } else {
                PageScroll {
                    VStack(alignment: .leading, spacing: 18) {
                        if !store.urgent.isEmpty {
                            Text("系统从邮件与 AI 分析中识别出截止时间，按紧急程度排序；已过期的旧事项放在最后，供你回顾确认。")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                        }
                        ForEach(groups, id: \.0) { lvl, items in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(systemName: lvl.symbol).font(.system(size: 11)).foregroundStyle(Design.color(for: lvl))
                                    Text(lvl.label).font(.system(size: 12, weight: .semibold))
                                    Text("\(items.count)").font(.system(size: 11)).foregroundStyle(.secondary)
                                    if lvl == .overdue {
                                        Text("已过期 · 仅供参考").font(.system(size: 10.5)).foregroundStyle(.tertiary)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 4)
                                ForEach(items) { item in
                                    Button { store.selected = item.mail } label: {
                                        Card(padding: 14) {
                                            HStack(alignment: .top, spacing: 12) {
                                                RoundedRectangle(cornerRadius: 2)
                                                    .fill(Design.color(for: item.level).opacity(0.7))
                                                    .frame(width: 3)
                                                VStack(alignment: .leading, spacing: 5) {
                                                    Text(item.mail.cleanSubject)
                                                        .font(.system(size: 13.5, weight: .semibold))
                                                        .foregroundStyle(.primary)
                                                        .multilineTextAlignment(.leading)
                                                    Text(item.reason)
                                                        .font(.system(size: 11.5))
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(2)
                                                        .multilineTextAlignment(.leading)
                                                    HStack(spacing: 4) {
                                                        Image(systemName: "arrow.right.circle.fill").font(.system(size: 10))
                                                        Text(item.action).font(.system(size: 11.5, weight: .medium))
                                                    }
                                                    .foregroundStyle(Design.accent(for: item.category))
                                                    HStack(spacing: 8) {
                                                        CategoryChip(category: item.category, compact: true)
                                                        Text(item.mail.displaySender)
                                                            .font(.system(size: 10.5)).foregroundStyle(.tertiary)
                                                        if let d = item.deadline {
                                                            Text(d.context)
                                                                .font(.system(size: 10.5)).foregroundStyle(.tertiary)
                                                                .lineLimit(1)
                                                        }
                                                    }
                                                }
                                                Spacer()
                                                VStack(alignment: .trailing, spacing: 6) {
                                                    DeadlineBadge(level: item.level,
                                                                  text: item.deadline.map { Formatters.deadlineText($0, now: store.now) } ?? "—")
                                                    if let dl = item.deadline {
                                                        Text(DigestBuilder.relativeDay(dl.date, now: store.now))
                                                            .font(.system(size: 10)).foregroundStyle(.tertiary)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        if !pendingActions.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(systemName: "checklist").font(.system(size: 11)).foregroundStyle(.green)
                                    Text("需要你行动（无明确截止时间）").font(.system(size: 12, weight: .semibold))
                                    Text("\(pendingActions.count)").font(.system(size: 11)).foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(.horizontal, 4)
                                Card(padding: 6) {
                                    VStack(spacing: 0) {
                                        ForEach(Array(pendingActions.prefix(12).enumerated()), id: \.element.mail.id) { idx, a in
                                            if idx > 0 { Divider().padding(.horizontal, 10) }
                                            Button { store.selected = a.mail } label: {
                                                ActionRowView(analysis: a, compact: false)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 1100, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var subtitle: String {
        if store.urgent.isEmpty && pendingActions.isEmpty { return "暂无临近截止的事务" }
        let c = store.urgent.filter { $0.level == .critical }.count
        if c > 0 { return "共 \(store.urgent.count) 项限时事务，其中 \(c) 项在 48 小时内" }
        if store.urgent.isEmpty { return "\(pendingActions.count) 项需要你行动，没有临近截止的事务" }
        return "共 \(store.urgent.count) 项限时事务，\(pendingActions.count) 项待行动"
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 34))
                .foregroundStyle(.green.opacity(0.8))
            Text("没有临近的截止事项").font(.system(size: 14, weight: .medium))
            Text("大模型与本地规则会从邮件中识别截止日期\n（支持 “by Dec 12”, “12月12日前” 等写法），并区分「必须行动」与「群发通知」")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

struct PageHeader: View {
    let title: String
    let subtitle: String
    let symbol: String
    var tint: Color = .accentColor

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 17, weight: .bold, design: .rounded))
                Text(subtitle).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }
}
