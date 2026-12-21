import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

#if !SNAPSHOT
@main
struct HKUMailDigestApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = MailStore()

    var body: some Scene {
        WindowGroup("HKU 邮件摘要") {
            RootView()
                .environmentObject(store)
                .frame(minWidth: 1060, minHeight: 720)
                .onAppear { store.bootstrap() }
        }
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(after: .newItem) {
                Button("刷新邮件") {
                    Task { await store.refresh(userInitiated: true) }
                }
                .keyboardShortcut("r", modifiers: .command)
                Button("重新运行 AI 分析") {
                    store.rerunAIAnalysis()
                }
                .keyboardShortcut("j", modifiers: [.command, .shift])
            }
        }
    }
}
#endif

// MARK: - 导航

enum Tab: Hashable, Identifiable {
    case home, urgent, all, settings
    case category(MailCategory)

    var id: String {
        switch self {
        case .home: return "home"
        case .urgent: return "urgent"
        case .all: return "all"
        case .settings: return "settings"
        case .category(let c): return "cat-\(c.rawValue)"
        }
    }

    var title: String {
        switch self {
        case .home: return "概览"
        case .urgent: return "紧急事务"
        case .all: return "全部邮件"
        case .settings: return "设置"
        case .category(let c): return c.title
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .urgent: return "flame.fill"
        case .all: return "tray.full.fill"
        case .settings: return "gearshape.fill"
        case .category(let c): return c.symbol
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: MailStore
    @State private var tab: Tab? = RootView.initialTab

    /// 截图/调试：可通过 HKU_DEMO_TAB 指定初始页（home / urgent / all / settings / category-course …）
    private static var initialTab: Tab {
        guard let raw = ProcessInfo.processInfo.environment["HKU_DEMO_TAB"], !raw.isEmpty else { return .home }
        if raw == "urgent" { return .urgent }
        if raw == "all" { return .all }
        if raw == "settings" { return .settings }
        if raw.hasPrefix("category-") {
            let name = String(raw.dropFirst("category-".count))
            if let c = MailCategory.allCases.first(where: { $0.rawValue == name }) { return .category(c) }
        }
        return .home
    }

    private var categoryCounts: [MailCategory: Int] {
        var c: [MailCategory: Int] = [:]
        for a in store.analyses { c[a.category, default: 0] += 1 }
        return c
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $tab) {
                Section("总览") {
                    ForEach([Tab.home, .urgent, .all]) { t in
                        Label {
                            HStack {
                                Text(t.title)
                                Spacer()
                                badge(for: t)
                            }
                        } icon: {
                            Image(systemName: t.symbol)
                        }
                        .tag(t)
                    }
                }
                Section("分类") {
                    ForEach(MailCategory.allCases) { c in
                        Label {
                            HStack {
                                Text(c.title)
                                Spacer()
                                Text("\(categoryCounts[c] ?? 0)")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: c.symbol)
                                .foregroundStyle(Design.accent(for: c))
                        }
                        .tag(Tab.category(c))
                    }
                }
                Section {
                    Label(Tab.settings.title, systemImage: Tab.settings.symbol)
                        .tag(Tab.settings)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 214, max: 250)
            .safeAreaInset(edge: .bottom) {
                statusFooter
            }
        } detail: {
            Group {
                switch tab ?? .home {
                case .home: HomeView(tab: $tab)
                case .urgent: UrgentView()
                case .all: AllMailView()
                case .settings: SettingsView()
                case .category(let c): CategoryView(category: c)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .sheet(isPresented: $store.needsLogin) {
            WebLoginView(auth: store.auth) { store.auth.cancel() }
                .frame(width: 980, height: 720)
        }
        .sheet(item: $store.selected) { mail in
            MailDetailView(mail: mail,
                           analysis: store.analyses.first { $0.mail.id == mail.id })
        }
    }

    @ViewBuilder
    private func badge(for t: Tab) -> some View {
        switch t {
        case .urgent where !store.urgent.isEmpty:
            Text("\(store.urgent.count)")
                .font(.system(size: 10, weight: .bold))
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(Color.red.opacity(0.15))
                .foregroundStyle(.red)
                .clipShape(Capsule())
        case .urgent:
            EmptyView()
        default:
            EmptyView()
        }
    }

    private var statusFooter: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(store.phase == .ready ? Color.green : (store.phase.isLoading ? Color.orange : Color.gray))
                .frame(width: 7, height: 7)
            Text(statusText)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if store.aiState.isRunning {
                Image(systemName: "sparkles")
                    .font(.system(size: 9))
                    .foregroundStyle(.indigo)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var statusText: String {
        switch store.phase {
        case .idle: return "未连接"
        case .loading(let s): return s
        case .ready:
            if let t = store.lastUpdated { return "更新于 " + Formatters.shortDateTime(t) }
            return "就绪"
        case .failed(let m): return m
        }
    }
}
