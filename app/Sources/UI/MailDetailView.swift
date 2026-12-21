import SwiftUI
import AppKit

struct MailDetailView: View {
    let mail: MailItem
    let analysis: MailAnalysis?
    @EnvironmentObject var store: MailStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if let a = analysis {
                    CategoryChip(category: a.category)
                    ImportanceBadge(importance: a.importance)
                    SourceBadge(source: a.source)
                    if !a.kind.isEmpty { TagPill(text: a.kind, color: Design.accent(for: a.category)) }
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20).padding(.top, 16)

            PageScroll {
                VStack(alignment: .leading, spacing: 12) {
                    Text(mail.cleanSubject)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)

                    HStack(spacing: 8) {
                        Text(mail.displaySender).font(.system(size: 12, weight: .medium))
                        Text(mail.senderAddress).font(.system(size: 11)).foregroundStyle(.secondary)
                        Spacer()
                        Text(Formatters.fullDateTime(mail.received))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }

                    if let a = analysis {
                        if a.category != .noise || a.isImportant {
                            aiBlock(a)
                        } else if a.hasUsefulDetails || !a.reasons.isEmpty || a.actionRequired {
                            aiBlock(a)
                        }
                    }

                    if let d = analysis?.primaryDeadline, let a = analysis {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("截止信息").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                                DeadlineBadge(level: a.urgency, text: Formatters.deadlineText(d, now: store.now))
                                Text(DigestBuilder.relativeDay(d.date, now: store.now)).font(.system(size: 10)).foregroundStyle(.tertiary)
                                Spacer()
                            }
                            Text("原文：“\(d.context)”").font(.system(size: 11)).foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    if let a = analysis, a.deadlines.count > 1 {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("其他提到的日期").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                            ForEach(a.deadlines.filter { $0.raw != a.primaryDeadline?.raw }, id: \.self) { d in
                                HStack(spacing: 6) {
                                    Image(systemName: "calendar").font(.system(size: 9)).foregroundStyle(.secondary)
                                    Text(DigestBuilder.shortDate(d.date)).font(.system(size: 11, weight: .medium))
                                    Text(d.context).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    if let a = analysis, duplicateHints(a).count > 0 {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("同一封/同一话题的其他邮件").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                            ForEach(duplicateHints(a), id: \.self) { t in
                                Text("• " + t).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }

                    Divider()

                    Text(mail.body ?? mail.preview)
                        .font(.system(size: 12.5))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }

            HStack {
                if let link = mail.webLink, let url = URL(string: link) {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("在 Outlook 中打开", systemImage: "safari")
                    }
                }
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.escape)
            }
            .padding(16)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 720, height: 640)
    }

    @ViewBuilder
    private func aiBlock(_ a: MailAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: a.source == .ai ? "sparkles" : "cpu")
                    .font(.system(size: 10))
                    .foregroundStyle(a.source == .ai ? .indigo : .secondary)
                Text(a.source == .ai ? "AI 分析" : "本地规则分析")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(a.source == .ai ? .indigo : .secondary)
                Spacer()
                if a.category == .noise {
                    TagPill(text: "群发/非个人邮件", color: .gray)
                }
                if a.actionRequired {
                    TagPill(text: "需要你行动", color: .green)
                }
            }
            if !a.trimmedSummary.isEmpty {
                Text(a.trimmedSummary)
                    .font(.system(size: 12.5))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if !a.trimmedAction.isEmpty {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "arrow.right.circle.fill").font(.system(size: 11)).foregroundStyle(.green)
                    Text(a.trimmedAction)
                        .font(.system(size: 12, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            if let a2 = optionalDetails(a) {
                Text(a2)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if !a.reasons.isEmpty {
                HStack(spacing: 5) {
                    ForEach(a.reasons, id: \.self) { r in
                        Text(r).font(.system(size: 10))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.1))
                            .clipShape(Capsule())
                    }
                    Spacer()
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((a.source == .ai ? Color.indigo : Color.secondary).opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func optionalDetails(_ a: MailAnalysis) -> String? {
        var parts: [String] = []
        if let c = a.courseCode, !c.isEmpty { parts.append("课程：" + c) }
        if let o = a.org, !o.isEmpty { parts.append("机构：" + o) }
        if let r = a.role, !r.isEmpty { parts.append("职位：" + r) }
        if let c = a.channel, !c.isEmpty { parts.append("申请渠道：" + c) }
        if let l = a.link, !l.isEmpty, l != "无", l.lowercased() != "none" { parts.append("链接：" + l) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func duplicateHints(_ a: MailAnalysis) -> [String] {
        // 同一会话或标题高度相似的其他邮件数量（从 MailStore 无法直接拿到，这里只做同线程说明）
        guard let cid = a.mail.conversationId, !cid.isEmpty else { return [] }
        return ["该邮件属于会话 \(cid.prefix(18))…，同一话题的后续回复可能在下方列表中"]
    }
}

private extension MailAnalysis {
    var hasUsefulDetails: Bool {
        !trimmedSummary.isEmpty || !trimmedAction.isEmpty || primaryDeadline != nil
    }
}
