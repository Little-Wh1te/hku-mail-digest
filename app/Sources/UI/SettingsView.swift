import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: MailStore
    @State private var confirmingSignOut = false
    @State private var showKey = false

    // 输入框先用本地草稿，停手 0.7 秒后才真正应用配置（避免每敲一个字就全量重算/重新分析）
    @State private var draftAPIKey = ""
    @State private var draftModel = ""
    @State private var draftBaseURL = ""
    @State private var draftsLoaded = false
    @State private var applyTask: Task<Void, Never>?

    // 连接测试
    @State private var testing = false
    @State private var testResult: String?
    @State private var testOK = false

    private var isDemo: Bool { store.llmPreset == "demo" }
    private var preset: LLMPreset? { LLMPreset.find(store.llmPreset) }
    private var presetModels: [String] { preset?.models ?? [] }
    private var isHKUPreset: Bool { store.llmPreset == "hku" || store.llmPreset == "hku-azure" }

    /// 下拉选项：预设模型 + 当前填的（可能是手动输入的）模型
    private var modelOptions: [String] {
        var list = presetModels
        let cur = draftModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cur.isEmpty && !list.contains(cur) { list.insert(cur, at: 0) }
        return list
    }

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
        .onAppear { loadDrafts() }
        .onDisappear { flushDrafts() }
        .alert("退出登录？", isPresented: $confirmingSignOut) {
            Button("取消", role: .cancel) {}
            Button("退出并清除", role: .destructive) { store.signOut() }
        } message: {
            Text("将清除本机的登录 Cookie、邮件缓存与 AI 分析结果，下次需要重新登录。")
        }
    }

    // MARK: - 草稿与防抖

    private func loadDrafts() {
        guard !draftsLoaded else { return }
        draftAPIKey = store.llmAPIKey
        draftModel = store.llmModel
        draftBaseURL = store.llmBaseURL
        draftsLoaded = true
    }

    /// 输入停下 0.7 秒后再应用，避免每个按键都触发一次全量分类（以前这一步要 4 秒）
    private func scheduleApply() {
        applyTask?.cancel()
        applyTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            applyDrafts()
        }
    }

    private func applyDrafts() {
        applyTask?.cancel()
        applyTask = nil
        let key = draftAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = draftModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if key == store.llmAPIKey && model == store.llmModel && base == store.llmBaseURL { return }
        store.llmAPIKey = key
        store.llmModel = model
        store.llmBaseURL = base
        store.applyLLMConfig()
        draftAPIKey = store.llmAPIKey
        draftModel = store.llmModel
        draftBaseURL = store.llmBaseURL
    }

    private func flushDrafts() {
        applyTask?.cancel()
        applyDrafts()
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
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8, alignment: .top)],
                              alignment: .leading, spacing: 8) {
                        ForEach(LLMPreset.all) { p in
                            Button {
                                selectPreset(p)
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
                    if isHKUPreset {
                        Text("HKU 学生 API：在 developer.hku.hk（ITS developer portal）申请 Key；教学邮箱的推送里也附有入口。接口与模型名以 portal 上「Request」一节为准，限速 60 次/分钟。")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    fieldRow(label: "API Key") {
                        HStack(spacing: 6) {
                            if showKey {
                                TextField("粘贴你的 API Key", text: $draftAPIKey)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .onChange(of: draftAPIKey) { _ in scheduleApply() }
                            } else {
                                SecureField("粘贴你的 API Key", text: $draftAPIKey)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5))
                                    .onChange(of: draftAPIKey) { _ in scheduleApply() }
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
                        if presetModels.isEmpty {
                            TextField("模型名称", text: $draftModel)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                                .onChange(of: draftModel) { _ in scheduleApply() }
                        } else {
                            Picker("", selection: $draftModel) {
                                ForEach(modelOptions, id: \.self) { m in
                                    Text(m).tag(m)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(width: 260, alignment: .leading)
                            .onChange(of: draftModel) { _ in scheduleApply() }
                            Text("来自 portal 的模型列表；选中后自动重新分析")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    fieldRow(label: "Base URL") {
                        TextField("https://…", text: $draftBaseURL)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                            .onChange(of: draftBaseURL) { _ in scheduleApply() }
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
                        if let tr = testResult {
                            Text(tr)
                                .font(.system(size: 10.5))
                                .foregroundStyle(testOK ? .green : .orange)
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer()
                    Button {
                        Task { await runConnectionTest() }
                    } label: {
                        Label(testing ? "测试中…" : "测试连接", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .buttonStyle(.bordered)
                    .disabled(testing || isDemo || !store.llmEnabled)
                    .help("用当前设置发一条很小的请求，验证 Key / 地址 / 模型是否可用")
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

    private func selectPreset(_ p: LLMPreset) {
        applyTask?.cancel()
        applyTask = nil
        // 顺带把还没落盘的 API Key 草稿也带上，避免切换服务时白填
        store.llmAPIKey = draftAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        store.selectPreset(p.id)
        draftModel = store.llmModel
        draftBaseURL = store.llmBaseURL
        draftAPIKey = store.llmAPIKey
        testResult = nil
        store.applyLLMConfig()
    }

    private func runConnectionTest() async {
        applyDrafts()
        let cfg = LLMConfig(enabled: true, preset: store.llmPreset,
                            baseURL: store.llmBaseURL, model: store.llmModel, apiKey: store.llmAPIKey)
        guard cfg.isConfigured else {
            testResult = "请先填好 API Key，并选择/填写模型"
            testOK = false
            return
        }
        testing = true
        testResult = nil
        do {
            let r = try await LLMService(config: cfg).testConnection()
            testResult = r
            testOK = true
        } catch {
            testResult = (error as? LLMError)?.message ?? error.localizedDescription
            testOK = false
        }
        testing = false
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
                Text("HKU 邮件摘要 2.1 · 为 HKU Business School 硕士课程定制")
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
