import SwiftUI

struct AllMailView: View {
    @EnvironmentObject var store: MailStore
    @State private var query = ""
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable, Identifiable {
        case all, high, action, noise
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return "全部"
            case .high: return "重要"
            case .action: return "需行动"
            case .noise: return "群发"
            }
        }
    }

    private var rows: [MailAnalysis] {
        var list = store.analyses
        switch filter {
        case .all: break
        case .high: list = list.filter { $0.importance >= 4 }
        case .action: list = list.filter { $0.actionRequired && $0.category != .noise }
        case .noise: list = list.filter { $0.category == .noise }
        }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            list = list.filter {
                $0.mail.cleanSubject.lowercased().contains(q)
                    || $0.mail.senderName.lowercased().contains(q)
                    || $0.mail.senderAddress.lowercased().contains(q)
                    || $0.mail.preview.lowercased().contains(q)
                    || $0.trimmedSummary.lowercased().contains(q)
            }
        }
        return list.sorted { $0.mail.received > $1.mail.received }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "全部邮件",
                       subtitle: "已加载 \(store.mails.count) 封 · AI 已分析 \(store.analyses.filter { $0.source == .ai }.count) 封 · 群发 \(store.analyses.filter { $0.category == .noise }.count) 封",
                       symbol: "tray.full.fill", tint: .teal)

            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.secondary)
                    TextField("搜索主题、发件人、摘要", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .frame(width: 220)

                ForEach(Filter.allCases) { f in
                    Button { filter = f } label: {
                        Text(f.title)
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(filter == f ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.07))
                            .foregroundStyle(filter == f ? Color.accentColor : Color.primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Text("\(rows.count) 封")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)

            if rows.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary)
                    Text("没有符合条件的邮件")
                        .font(.system(size: 13, weight: .medium))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(40)
            } else {
                PageScroll {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(rows, id: \.mail.id) { a in
                            Button { store.selected = a.mail } label: {
                                MailRow(mail: a.mail, analysis: a)
                                    .padding(.horizontal, 20)
                            }
                            .buttonStyle(.plain)
                            Divider().padding(.leading, 20)
                        }
                    }
                    .padding(.bottom, 20)
                }
            }
        }
    }
}
