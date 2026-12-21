import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: MailStore
    @State private var confirmingSignOut = false
    @State private var showKey = false

    private var isDemo: Bool { store.llmPreset == "demo" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "设置", subtitle: "大模型、账户、刷新与通知", symbol: "gearshape.fill")

            PageScroll {
                VStack(alignment: .leading, spacing: 16) {
                    aiSection
                    accountCard
                    refreshCard
                    notifyCard
                    aboutCard
                }
                .padding(20)
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .alert("退出登录？", isPresented: $confirmingSignOut) {
            Button("取消", role: .cancel) {}
            Button("退出并清除", role: .destructive) { store.signOut() }
        } message: {
            Text("将清除本机的登录 Cookie、邮件缓存与 AI 分析结果，下次需要重新登录。")
        }
    }

    // MARK: - 大模型

    private var aiSection: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    SectionHeader(title: "大模型分析", symbol: "sparkles", accent: .indigo,
                                  trailing: "让 AI 阅读邮件、分类、概括并给出行动建议")
                }

                HStack(alignment: .top, spacing: 12) {
                    Toggle("", isOn: Binding(
                        get: { store.llmEnabled },
                        set: { store.llmEnabled = $0; store.applyLLMConfig() }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("启用大模型分析")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("开启并配置密钥后，每封邮件（最多 1400 字符的正文节选）会发送给你选择的模型服务。没有密钥时自动使用本地规则。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    AIStateChip(state: store.aiState, analyzed: store.aiAnalyzedCount)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("模型服务")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        ForEach(LLMPreset.all) { p in
                            Button {
                                store.selectPreset(p.id)
                                store.applyLLMConfig()
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.title).font(.system(size: 11.5, weight: .semibold))
                                    Text(p.detail).font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(2)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(store.llmPreset == p.id ? Color.indigo.opacity(0.14) : Color.secondary.opacity(0.06))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(store.llmPreset == p.id ? Color.indigo.opacity(0.55) : Color.clear, lineWidth: 1.2)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    fieldRow(label: "API Key") {
                        HStack(spacing: 6) {
                            if showKey {
                                TextField("粘贴你的 API Key", text: binding(\.llmAPIKey))
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                            } else {
                                SecureField("粘贴你的 API Key", text: binding(\.llmAPIKey))
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5))
                            }
                            Button {
                                showKey.toggle()
                            } label: {
                                Image(systemName: showKey ? "eye.slash" : "eye")
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.borderless)
                            .help(showKey ? "隐藏密钥" : "显示密钥")
                        }
                    }
                    fieldRow(label: "模型") {
                        TextField("模型名称", text: binding(\.llmModel))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                    }
                    fieldRow(label: "Base URL") {
                        TextField("https://…", text: binding(\.llmBaseURL))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                    }
                    if isDemo {
                        Label("当前为快照演示数据，使用的是打包时的 AI 分析结果缓存。", systemImage: "camera.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.purple)
                    }
                    Text("密钥只保存在本机（~/Library/Application Support/HKUMailDigest/llm-config.json）。更换模型或提示词后，旧的分析缓存会自动失效并重新分析。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let t = store.aiLastRun {
                            Text("上次分析：\(Formatters.fullDateTime(t)) · 共 \(store.aiAnalyzedCount) 封由 AI 分析")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        } else {
                            Text("还没有运行过大模型分析")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        if let err = store.aiError, !err.isEmpty {
                            Text(err)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.orange)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer()
                    Button {
                        store.rerunAIAnalysis()
                    } label: {
                        Label("重新分析全部邮件", systemImage: "sparkles")
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.llmPreset == "demo" || !store.llmEnabled || store.aiState.isRunning)
                }
            }
        }
    }

    private func binding(_ keyPath: ReferenceWritableKeyPath<MailStore, String>) -> Binding<String> {
        Binding(
            get: { store[keyPath: keyPath] },
            set: { store[keyPath: keyPath] = $0; store.applyLLMConfig() }
        )
    }

    private func fieldRow<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 70, alignment: .leading)
            content()
        }
    }

    // MARK: - 账户

    private var accountCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "账户", symbol: "person.crop.circle")
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.accountEmail ?? "已登录")
                            .font(.system(size: 12.5, weight: .medium))
                        Text("通过内置浏览器登录 HKU Connect，本机不保存密码")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("重新登录") {
                        Task {
                            store.auth.invalidate()
                            await store.refresh(userInitiated: true)
                        }
                    }
                    Button("退出并清除数据") { confirmingSignOut = true }
                        .foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: - 刷新

    private var refreshCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "刷新", symbol: "arrow.clockwise")
                HStack {
                    Text("自动刷新间隔").font(.system(size: 12))
                    Spacer()
                    Picker("", selection: $store.refreshMinutes) {
                        Text("15 分钟").tag(15)
                        Text("30 分钟").tag(30)
                        Text("1 小时").tag(60)
                        Text("3 小时").tag(180)
                    }
                    .labelsHidden()
                    .frame(width: 130)
                }
                HStack {
                    Text("读取邮件的时间范围").font(.system(size: 12))
                    Spacer()
                    Picker("", selection: $store.lookbackDays) {
                        Text("近 30 天").tag(30)
                        Text("近 60 天").tag(60)
                        Text("近 120 天").tag(120)
                        Text("近 1 年").tag(365)
                    }
                    .labelsHidden()
                    .frame(width: 130)
                }
                Text("修改范围后需手动刷新一次。")
                    .font(.system(size: 10.5)).foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: - 通知

    private var notifyCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "通知", symbol: "bell.badge")
                Toggle("出现新的紧急事务时发送系统通知", isOn: $store.notifyOnUrgent)
                    .font(.system(size: 12))
                Text("只对 48 小时内截止或即将截止、且需要你本人行动的事项提醒；群发列表与已过期的旧事项不会触发通知。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 关于

    private var aboutCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "关于", symbol: "info.circle")
                Text("HKU 邮件摘要 2.0 · 为 HKU Business School 硕士课程定制")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
                Text("新分类法（7 类）：课程学习 · 求职实习 · 行政事务 · 活动讲座 · 个人通信 · 通知推广 · 其他。大模型逐封判断类别、重要度（1–5）、具体类型、一句话概括、建议行动与截止时间；本地规则作为回退，保证没有密钥也能使用。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("隐私：邮件缓存只保存在本机；只有在你启用大模型分析后，邮件节选才会发送给你配置的模型服务。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    Label("已加载 \(store.mails.count) 封", systemImage: "tray.full")
                    Label("\(store.urgent.count) 项紧急", systemImage: "flame")
                    Label("AI 已分析 \(store.aiAnalyzedCount) 封", systemImage: "sparkles")
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
            }
        }
    }
}
