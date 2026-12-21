import SwiftUI

// MARK: - 可点击的邮件行

struct TappableMailRow: View {
    let mail: MailItem
    let analysis: MailAnalysis?
    var showPreview: Bool = true
    var showCategory: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            MailRow(mail: mail, analysis: analysis, showPreview: showPreview, showCategory: showCategory)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 紧急事务行

struct UrgentRowView: View {
    let item: UrgentItem
    var compact: Bool = true
    @EnvironmentObject var store: MailStore

    var body: some View {
        HStack(alignment: .top, spacing: compact ? 10 : 14) {
            VStack(alignment: .leading, spacing: 5) {
                DeadlineBadge(level: item.level, text: item.deadline.map { DigestBuilder.deadlineBadge($0, now: store.now) } ?? "无截止时间")
                CategoryChip(category: item.category, compact: true)
            }
            .frame(width: compact ? 106 : 124, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.mail.cleanSubject)
                    .font(.system(size: compact ? 13 : 14, weight: .semibold))
                    .lineLimit(compact ? 1 : 2)
                    .multilineTextAlignment(.leading)
                Text(item.reason)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 4) {
                    Image(systemName: "arrow.right.circle.fill").font(.system(size: 10))
                    Text(item.action).font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(Design.accent(for: item.category))
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

// MARK: - 需要行动但没有截止时间的邮件行

struct ActionRowView: View {
    let analysis: MailAnalysis
    var compact: Bool = true

    var body: some View {
        HStack(alignment: .top, spacing: compact ? 10 : 14) {
            VStack(alignment: .leading, spacing: 5) {
                CategoryChip(category: analysis.category, compact: true)
                ImportanceBadge(importance: analysis.importance, compact: true)
            }
            .frame(width: compact ? 106 : 124, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                Text(analysis.mail.cleanSubject)
                    .font(.system(size: compact ? 13 : 14, weight: .semibold))
                    .lineLimit(compact ? 1 : 2)
                    .multilineTextAlignment(.leading)
                Text(analysis.trimmedSummary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 4) {
                    Image(systemName: "arrow.right.circle.fill").font(.system(size: 10))
                    Text(analysis.trimmedAction.isEmpty ? DigestBuilder.defaultAction(for: analysis) : analysis.trimmedAction)
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(Design.accent(for: analysis.category))
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

// MARK: - 空状态提示

struct EmptyHint: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 6)
    }
}

// MARK: - AI 状态标签

struct AIStateChip: View {
    let state: MailStore.AIState
    let analyzed: Int

    var body: some View {
        switch state {
        case .running(let done, let total):
            TagPill(text: total > 0 ? "AI 分析中 \(done)/\(total)" : "AI 分析中…", color: .indigo)
        case .done:
            TagPill(text: "AI 已分析 \(analyzed) 封", color: .indigo)
        case .failed:
            TagPill(text: "AI 分析失败", color: .red)
        case .needsKey:
            TagPill(text: "未配置 AI 密钥", color: .orange)
        case .idle:
            TagPill(text: "等待 AI 分析", color: .indigo)
        case .off:
            TagPill(text: "本地规则", color: .secondary)
        }
    }
}

// MARK: - 分类磁贴

struct CategoryTile: View {
    let category: MailCategory
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Design.categoryTint(category))
                    Image(systemName: category.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Design.accent(for: category))
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(count)")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    Text(category.title)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
