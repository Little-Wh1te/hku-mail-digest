import SwiftUI

/// 按新分类法浏览邮件。课程学习 / 求职实习 / 行政事务 / 活动讲座 / 个人通信 / 通知推广 / 其他
struct CategoryView: View {
    let category: MailCategory
    @EnvironmentObject var store: MailStore
    @State private var query = ""
    @State private var importanceFilter: ImportanceFilter = .all
    @State private var sort: SortMode = .smart

    enum ImportanceFilter: String, CaseIterable, Identifiable {
        case all, high, action
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return "全部"
            case .high: return "重要（4 星以上）"
            case .action: return "需要我行动"
            }
        }
    }

    enum SortMode: String, CaseIterable, Identifiable {
        case smart, newest, deadline
        var id: String { rawValue }
        var title: String {
            switch self {
            case .smart: return "智能排序"
            case .newest: return "最新收到"
            case .deadline: return "临近截止"
            }
        }
    }

    private var items: [MailAnalysis] {
        var list = store.analyses.filter { $0.category == category }
        if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            let q = query.lowercased()
            list = list.filter {
                $0.mail.cleanSubject.lowercased().contains(q)
                    || $0.mail.senderName.lowercased().contains(q)
                    || $0.mail.senderAddress.lowercased().contains(q)
                    || $0.trimmedSummary.lowercased().contains(q)
                    || $0.mail.preview.lowercased().contains(q)
            }
        }
        switch importanceFilter {
        case .all: break
        case .high: list = list.filter { $0.importance >= 4 }
        case .action: list = list.filter { $0.actionRequired && $0.category != .noise }
        }
        switch sort {
        case .smart: return list.sorted { DigestBuilder.smartOrder($0, $1, now: store.now) }
        case .newest: return list.sorted { $0.mail.received > $1.mail.received }
        case .deadline:
            return list.sorted { a, b in
                switch (a.primaryDeadline?.date, b.primaryDeadline?.date) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return a.mail.received > b.mail.received
                }
            }
        }
    }

    private func count(_ f: ImportanceFilter) -> Int {
        store.analyses.filter { $0.category == category }.filter {
            switch f {
            case .all: return true
            case .high: return $0.importance >= 4
            case .action: return $0.actionRequired && $0.category != .noise
            }
        }.count
    }

    private var highCount: Int { count(.high) }
    private var actionCount: Int { count(.action) }

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: 16) {
                header
                if items.isEmpty {
                    Card(padding: 26) {
                        VStack(spacing: 8) {
                            Image(systemName: category == .noise ? "megaphone" : category.symbol)
                                .font(.system(size: 26))
                                .foregroundStyle(Design.accent(for: category).opacity(0.6))
                            Text(emptyText)
                                .font(.system(size: 13, weight: .medium))
                            Text(category.blurb)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    Card(padding: 8) {
                        VStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.mail.id) { idx, a in
                                if idx > 0 { Divider().padding(.horizontal, 10) }
                                TappableMailRow(mail: a.mail, analysis: a) { store.selected = a.mail }
                            }
                        }
                    }
                    Text("共 \(items.count) 封 · 排序：\(sort.title)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 4)
                }
            }
            .padding(26)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var emptyText: String {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { return "没有匹配「\(query)」的邮件" }
        switch importanceFilter {
        case .high: return "这个分类里还没有 4 星以上的重要邮件"
        case .action: return "这个分类里没有需要你行动的邮件"
        case .all: return "这个分类暂时是空的"
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Design.categoryTint(category))
                    Image(systemName: category.symbol)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Design.accent(for: category))
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(category.title)
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                        Text("\(store.analyses.filter { $0.category == category }.count) 封")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Text(category.blurb)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 6) {
                    TagPill(text: "重要 \(highCount)", color: .orange)
                    TagPill(text: "需行动 \(actionCount)", color: .green)
                    if category == .noise {
                        TagPill(text: "不提醒 · 不计入紧急", color: .secondary)
                    }
                }
            }

            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField("搜索标题、发件人或摘要", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
                .frame(width: 230)

                Picker("重要程度", selection: $importanceFilter) {
                    ForEach(ImportanceFilter.allCases) { f in
                        Text(f.title).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)

                Spacer()

                Picker("排序", selection: $sort) {
                    ForEach(SortMode.allCases) { s in
                        Text(s.title).tag(s)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(width: 110)
            }
        }
    }
}
