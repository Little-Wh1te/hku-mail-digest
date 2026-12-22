import Foundation
import AppKit
import UserNotifications
import WebKit

@MainActor
final class MailStore: ObservableObject {

    enum Phase: Equatable {
        case idle
        case loading(String)
        case ready
        case failed(String)

        var isLoading: Bool { if case .loading = self { return true }; return false }
    }

    /// 大模型分析的状态
    enum AIState: Equatable {
        case off                // 未启用
        case needsKey           // 已启用但还没填密钥
        case idle               // 已启用，等待开始
        case running(done: Int, total: Int)
        case done
        case failed(String)

        var isRunning: Bool { if case .running = self { return true }; return false }
    }

    // MARK: 状态

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var mails: [MailItem] = []
    @Published private(set) var analyses: [MailAnalysis] = []
    @Published private(set) var daily: Digest?
    @Published private(set) var weekly: Digest?
    @Published private(set) var urgent: [UrgentItem] = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var newMailCount: Int = 0
    @Published var selected: MailItem?
    @Published var needsLogin: Bool = false
    @Published var bodyProgress: String?
    @Published var accountEmail: String?
    @Published var banner: String?

    // 大模型相关
    @Published private(set) var aiState: AIState = .off
    @Published private(set) var aiLastRun: Date?
    @Published private(set) var aiAnalyzedCount: Int = 0
    @Published private(set) var aiError: String?
    @Published private(set) var overviews: [DigestKind: LLMOverview] = [:]

    // 大模型设置（界面直接绑定）
    @Published var llmEnabled: Bool
    @Published var llmPreset: String
    @Published var llmBaseURL: String
    @Published var llmModel: String
    @Published var llmAPIKey: String

    // 其他设置
    @Published var refreshMinutes: Int {
        didSet { UserDefaults.standard.set(refreshMinutes, forKey: "refreshMinutes"); restartTimer() }
    }
    @Published var notifyOnUrgent: Bool {
        didSet { UserDefaults.standard.set(notifyOnUrgent, forKey: "notifyOnUrgent") }
    }
    @Published var lookbackDays: Int {
        didSet { UserDefaults.standard.set(lookbackDays, forKey: "lookbackDays") }
    }

    let auth = WebAuth()
    let api = OutlookAPI()
    private var refreshLoop: Task<Void, Never>?
    private var bodyTask: Task<Void, Never>?
    private var llmTask: Task<Void, Never>?
    private var cachedIDs: Set<String> = []

    private var llmConfig: LLMConfig
    /// 离线演示用：冻结"现在"的时间，让历史快照中的相对时间与当时一致
    private(set) var demoNow: Date?
    var now: Date { demoNow ?? Date() }

    private var llmCache: LLMCacheFile
    private var demoMode = false

    /// 本地规则分析的结果缓存。规则分析一次全量约 4 秒，是设置页/分析进度卡顿的根源；
    /// 用 (邮件签名 + 当天日期) 做键，输入配置、AI 进度刷新时直接复用。
    private struct RuleCacheEntry {
        let signature: String
        let day: String
        let analysis: MailAnalysis
    }
    private var ruleAnalysisCache: [String: RuleCacheEntry] = [:]

    init() {
        let d = UserDefaults.standard
        refreshMinutes = d.object(forKey: "refreshMinutes") as? Int ?? 30
        notifyOnUrgent = d.object(forKey: "notifyOnUrgent") as? Bool ?? true
        lookbackDays = d.object(forKey: "lookbackDays") as? Int ?? 120
        let cfg = LLMConfig.load()
        llmConfig = cfg
        cfg.save()   // 归一化后的配置（如旧版 HKU URL）立即写回，避免下次启动重复迁移
        llmEnabled = cfg.enabled
        llmPreset = cfg.preset
        llmBaseURL = cfg.baseURL
        llmModel = cfg.model
        llmAPIKey = cfg.apiKey
        llmCache = LLMCacheFile.load()
        auth.onLoginStateChange = { [weak self] showing in
            DispatchQueue.main.async { self?.needsLogin = showing }
        }
        updateAIStateForConfig()
    }

    // MARK: 启动

    func bootstrap() {
        // 开发/截图用：HKU_DEMO_DATA 指向包含 inbox.json、bodies/、llm-demo-cache.json 的目录
        if let dir = ProcessInfo.processInfo.environment["HKU_DEMO_DATA"], !dir.isEmpty {
            var n = Date()
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime]
            if let s = ProcessInfo.processInfo.environment["HKU_DEMO_NOW"], let d = f.date(from: s) { n = d }
            importDemo(inboxPath: dir + "/inbox.json",
                       bodiesDir: dir + "/bodies",
                       llmCachePath: dir + "/llm-demo-cache.json",
                       now: n)
            lastUpdated = n
            return
        }
        loadCache()
        let now = Date()
        recomputeAnalyses(now: now)
        rebuild(now: now)
        if llmConfig.active, !mails.isEmpty {
            scheduleAIAnalysis()
        }
        Task { await refresh() }
        restartTimer()
    }

    func restartTimer() {
        refreshLoop?.cancel()
        let interval = TimeInterval(max(5, refreshMinutes) * 60)
        refreshLoop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Task.isCancelled { break }
                await self?.refresh()
            }
        }
    }

    // MARK: 刷新

    func refresh(userInitiated: Bool = false) async {
        if phase.isLoading { return }
        phase = .loading(mails.isEmpty ? "正在登录…" : "正在检查新邮件…")
        do {
            var token = try await auth.freshToken()
            if let acc = auth.accountEmail { accountEmail = acc }
            phase = .loading("正在获取邮件…")
            let cutoff = Calendar.current.date(byAdding: .day, value: -lookbackDays, to: Date()) ?? Date()
            var fetched: [MailItem]
            do {
                fetched = try await api.recentMessages(token: token, maxCount: 400, cutoff: cutoff)
            } catch let e as AuthError {
                if case .http(401, _) = e {
                    auth.invalidate()
                    token = try await auth.freshToken()
                    fetched = try await api.recentMessages(token: token, maxCount: 400, cutoff: cutoff)
                } else { throw e }
            }

            // 合并缓存里的正文，先让界面出结果
            let bodyCache = Dictionary(uniqueKeysWithValues: mails.compactMap { m in m.body.map { (m.id, $0) } })
            let merged = fetched.map { m -> MailItem in
                var c = m
                if c.body == nil { c.body = bodyCache[c.id] }
                return c
            }
            let now = Date()
            let newIDs = Set(merged.map { $0.id })
            newMailCount = newIDs.subtracting(cachedIDs).count

            mails = merged.sorted { $0.received > $1.received }
            recomputeAnalyses(now: now)
            rebuild(now: now)
            lastUpdated = now
            cachedIDs = newIDs
            phase = .ready
            saveCache()
            if userInitiated { flash("已更新 \(mails.count) 封邮件") }
            notifyNewUrgent()

            // 后台补正文，再刷新一次结果
            let bodyCutoff = Calendar.current.date(byAdding: .day, value: -21, to: now) ?? now
            let needBody = mails.filter { $0.body == nil && $0.received >= bodyCutoff }
            if !needBody.isEmpty {
                bodyTask?.cancel()
                let targets = Array(needBody.prefix(80))
                let tk = token
                bodyTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    await self.loadBodies(targets: targets, token: tk)
                    if !Task.isCancelled {
                        self.scheduleAIAnalysis()
                    }
                }
            } else {
                scheduleAIAnalysis()
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// 后台抓正文：每完成一批就重新分析，界面逐步变准
    private func loadBodies(targets: [MailItem], token: String) async {
        if targets.isEmpty { return }
        bodyProgress = "正在读取正文 0/\(targets.count)"
        var fetched: [String: String] = [:]
        var index = 0
        while index < targets.count {
            if Task.isCancelled { bodyProgress = nil; return }
            let chunk = Array(targets[index..<min(index + 6, targets.count)])
            await withTaskGroup(of: (String, String?).self) { group in
                for m in chunk {
                    group.addTask { [api] in
                        let t: String? = (try? await api.messageBody(id: m.id, token: token)) ?? nil
                        return (m.id, t)
                    }
                }
                for await r in group {
                    if let t = r.1 { fetched[r.0] = t }
                }
            }
            index += chunk.count
            bodyProgress = "正在读取正文 \(index)/\(targets.count)"
            mails = mails.map { m in
                var c = m
                if c.body == nil, let t = fetched[m.id] { c.body = t }
                return c
            }
            let now = Date()
            recomputeAnalyses(now: now)
            rebuild(now: now)
        }
        bodyProgress = nil
        saveCache()
    }

    // MARK: 分析 / 重建

    private var cacheMatchesConfig: Bool {
        llmCache.promptVersion == LLMPrompt.version
            && llmCache.model == llmConfig.model
            && llmCache.endpoint == llmConfig.endpointString
    }

    private func composeAnalysis(for mail: MailItem, now: Date) -> MailAnalysis {
        let sig = LLMService.signature(for: mail)
        if llmConfig.active, (demoMode || cacheMatchesConfig),
           let entry = llmCache.entries[mail.id],
           entry.signature == sig {
            return Classifier.analysis(from: mail, result: entry.result, now: now)
        }
        let day = DigestBuilder.dayKey(now)
        if let c = ruleAnalysisCache[mail.id], c.signature == sig, c.day == day {
            return c.analysis
        }
        let a = Classifier.analyze(mail, now: now)
        ruleAnalysisCache[mail.id] = RuleCacheEntry(signature: sig, day: day, analysis: a)
        return a
    }

    private func recomputeAnalyses(now: Date = Date()) {
        analyses = mails.map { composeAnalysis(for: $0, now: now) }
        aiAnalyzedCount = llmConfig.active ? analyses.filter { $0.source == .ai }.count : 0
    }

    private func rebuild(now: Date) {
        urgent = DigestBuilder.urgentItems(analyses, now: now, horizonDays: 21)

        // 把与当前内容匹配的 AI 概览挂到日报 / 周报上
        var newOverviews: [DigestKind: LLMOverview] = [:]
        if llmConfig.active {
            for kind in [DigestKind.daily, DigestKind.weekly] {
                guard let ov = llmCache.overviews[kind.rawValue] else { continue }
                if demoMode || ov.signature == LLMService.overviewSignature(kind: kind, analyses: analyses, now: now) {
                    newOverviews[kind] = ov
                }
            }
        }
        overviews = newOverviews

        var d = DigestBuilder.buildDigest(kind: .daily, analyses: analyses, urgent: urgent, now: now)
        if let ov = overviews[.daily] {
            d.aiHeadline = ov.headline
            d.aiOverview = ov.overview
            d.aiGeneratedAt = ov.generatedAt
        }
        daily = d

        var w = DigestBuilder.buildDigest(kind: .weekly, analyses: analyses, urgent: urgent, now: now)
        if let ov = overviews[.weekly] {
            w.aiHeadline = ov.headline
            w.aiOverview = ov.overview
            w.aiGeneratedAt = ov.generatedAt
        }
        weekly = w
    }

    // MARK: 大模型设置

    func applyLLMConfig() {
        let old = llmConfig
        let oldCacheMatches = cacheMatchesConfig
        let cfg = LLMConfig(enabled: llmEnabled, preset: llmPreset,
                            baseURL: llmBaseURL.trimmingCharacters(in: .whitespacesAndNewlines),
                            model: llmModel.trimmingCharacters(in: .whitespacesAndNewlines),
                            apiKey: llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines))
        llmConfig = cfg
        llmBaseURL = cfg.baseURL
        llmModel = cfg.model
        llmAPIKey = cfg.apiKey
        cfg.save()
        llmTask?.cancel()
        llmTask = nil
        aiError = nil
        updateAIStateForConfig()

        // 只有会影响「邮件分析结果」的配置变化才重算（启用状态、模型、端点、缓存匹配性）。
        // 只改 API Key 之类的操作不再触发 895 封全量重算，也不会重新发起分析。
        let analysisConfigChanged = old.active != cfg.active
            || old.model != cfg.model
            || old.endpointString != cfg.endpointString
            || oldCacheMatches != cacheMatchesConfig
        if analysisConfigChanged, phase == .ready {
            let t = Date()
            recomputeAnalyses(now: t)
            rebuild(now: t)
        }
        // 之前失败过 / 刚补上 Key / 换了模型 → 自动重新分析；已成功则仅改 Key 不打扰
        var needsRun = analysisConfigChanged
        if case .failed = aiState { needsRun = true }
        if aiState == .idle || aiState == .needsKey { needsRun = true }
        if cfg.active, phase == .ready, bodyProgress == nil, needsRun {
            scheduleAIAnalysis()
        }
    }

    func selectPreset(_ presetID: String) {
        llmPreset = presetID
        if let p = LLMPreset.find(presetID) {
            llmBaseURL = p.baseURL
            llmModel = p.model
        }
    }

    private func updateAIStateForConfig() {
        if !llmConfig.enabled {
            aiState = .off
        } else if !llmConfig.isConfigured {
            aiState = .needsKey
        } else if !aiState.isRunning {
            aiState = .idle
        }
    }

    // MARK: 大模型分析

    private func scheduleAIAnalysis(force: Bool = false) {
        guard llmConfig.active else {
            updateAIStateForConfig()
            return
        }
        guard phase == .ready else { return }
        llmTask?.cancel()
        llmTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self, !Task.isCancelled else { return }
            await self.performAIAnalysis(force: force)
        }
    }

    /// 重新跑一遍大模型分析；force = true 时忽略缓存重新分析全部
    func rerunAIAnalysis() {
        guard llmConfig.active else { return }
        scheduleAIAnalysis(force: true)
    }

    private func performAIAnalysis(force: Bool = false) async {
        guard llmConfig.active else { updateAIStateForConfig(); return }
        let cfg = llmConfig
        let service = LLMService(config: cfg)

        // 模型 / 提示词变化 → 旧缓存失效
        if !cacheMatchesConfig {
            llmCache.entries = [:]
            llmCache.overviews = [:]
            llmCache.promptVersion = LLMPrompt.version
            llmCache.model = cfg.model
            llmCache.endpoint = cfg.endpointString
        }
        llmCache.version = 2

        aiError = nil
        aiState = .running(done: 0, total: 0)

        var round = 0
        var lastFatal: String?

        outer: while round < 3 {
            round += 1
            if Task.isCancelled { return }
            let now = Date()
            let me = LLMService.guessMe(from: mails)
            let pending = mails.filter { m in
                if force && round == 1 { return true }
                guard let e = llmCache.entries[m.id] else { return true }
                return e.signature != LLMService.signature(for: m)
            }

            if pending.isEmpty { break outer }

            let total = pending.count
            aiState = .running(done: 0, total: total)
            var done = 0
            let chunks = stride(from: 0, to: pending.count, by: 8).map {
                Array(pending[$0..<min($0 + 8, pending.count)])
            }

            // 4 路并发（与开发时的全量验证一致；HKU 网关限速 60 次/分钟，这个节奏约 25–40 次/分钟）
            let maxConcurrent = 4
            await withTaskGroup(of: (Int, LLMChunkOutcome).self) { group in
                var next = 0
                while next < chunks.count && next < maxConcurrent {
                    let idx = next
                    let chunk = chunks[idx]
                    group.addTask { (idx, await service.analyzeRobust(chunk, me: me, today: now)) }
                    next += 1
                }
                while let (i, outcome) = await group.next() {
                    if Task.isCancelled {
                        group.cancelAll()
                        break
                    }
                    let chunk = chunks[i]
                    for (id, res) in outcome.results {
                        if let mail = mails.first(where: { $0.id == id }) {
                            llmCache.entries[id] = LLMCacheEntry(signature: LLMService.signature(for: mail), result: res)
                        }
                    }
                    done += chunk.count
                    if let msg = outcome.errorMessage, !msg.isEmpty {
                        aiError = msg
                    }
                    if outcome.fatal {
                        lastFatal = outcome.errorMessage ?? "大模型调用失败"
                        group.cancelAll()
                        break
                    }
                    aiState = .running(done: done, total: total)
                    let t = Date()
                    recomputeAnalyses(now: t)
                    rebuild(now: t)
                    if next < chunks.count {
                        let idx = next
                        let nextChunk = chunks[idx]
                        group.addTask { (idx, await service.analyzeRobust(nextChunk, me: me, today: now)) }
                        next += 1
                    }
                }
            }
            if Task.isCancelled { return }

            // 清理已不存在的邮件与失效签名的缓存
            pruneLLMCache()
            saveLLMCache()

            if let f = lastFatal {
                let t = Date()
                recomputeAnalyses(now: t)
                rebuild(now: t)
                aiState = .failed(f)
                return
            }

            // 若期间正文更新或来了新邮件，再跑一轮
            let remaining = mails.contains { llmCache.entries[$0.id]?.signature != LLMService.signature(for: $0) }
            if !remaining { break outer }
        }

        if Task.isCancelled { return }

        let now2 = Date()
        recomputeAnalyses(now: now2)
        rebuild(now: now2)

        // 概览（AI 摘要）
        await runOverviews(service: service, now: now2)
        if Task.isCancelled { return }

        let t = Date()
        recomputeAnalyses(now: t)
        rebuild(now: t)
        saveLLMCache()
        aiLastRun = t
        let missing = mails.contains { llmCache.entries[$0.id]?.signature != LLMService.signature(for: $0) }
        if let f = lastFatal {
            aiState = .failed(f)
        } else if missing {
            aiState = .done
            if aiError == nil { aiError = "部分邮件尚未完成 AI 分析，可稍后重试" }
        } else {
            aiState = .done
        }
    }

    private func runOverviews(service: LLMService, now: Date) async {
        guard llmConfig.active else { return }
        guard !analyses.isEmpty else { return }
        for kind in [DigestKind.daily, DigestKind.weekly] {
            if Task.isCancelled { return }
            let sig = LLMService.overviewSignature(kind: kind, analyses: analyses, now: now)
            if let cached = llmCache.overviews[kind.rawValue], cached.signature == sig, !cached.headline.isEmpty {
                continue
            }
            do {
                let out = try await service.overview(kind: kind, analyses: analyses, now: now)
                let ov = LLMOverview(signature: sig, headline: out.headline, overview: out.overview, generatedAt: Date())
                llmCache.overviews[kind.rawValue] = ov
            } catch {
                let msg = (error as? LLMError)?.message ?? error.localizedDescription
                if aiError == nil || aiError?.isEmpty == true { aiError = msg }
            }
        }
    }

    private func pruneLLMCache() {
        let byID = Dictionary(uniqueKeysWithValues: mails.map { ($0.id, $0) })
        llmCache.entries = llmCache.entries.filter { id, entry in
            guard let m = byID[id] else { return false }
            return entry.signature == LLMService.signature(for: m)
        }
    }

    private func saveLLMCache() {
        llmCache.version = 2
        llmCache.promptVersion = LLMPrompt.version
        llmCache.model = llmConfig.model
        llmCache.endpoint = llmConfig.endpointString
        llmCache.save()
    }

    // MARK: 通知

    private func notifyNewUrgent() {
        guard notifyOnUrgent else { return }
        let defaults = UserDefaults.standard
        var notified = Set(defaults.stringArray(forKey: "notifiedUrgentIDs") ?? [])
        let fresh = urgent.filter {
            !notified.contains($0.id) && ($0.level == .critical || $0.level == .soon)
        }
        guard !fresh.isEmpty else { return }
        for u in fresh { notified.insert(u.id) }
        defaults.set(Array(notified.suffix(300)), forKey: "notifiedUrgentIDs")

        let shown = Array(fresh.prefix(3))
        let count = fresh.count
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = count == 1 ? "有 1 项紧急事务" : "有 \(count) 项紧急事务"
            content.body = shown.map { item -> String in
                let dl = item.deadline.map { DigestBuilder.formatDeadline($0) } ?? ""
                return "\(item.category.title)：\(item.mail.cleanSubject)" + (dl.isEmpty ? "" : "（\(dl) 截止）")
            }.joined(separator: "\n")
            content.sound = .default
            let req = UNNotificationRequest(identifier: UUID().uuidString,
                                            content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
            center.add(req)
        }
    }

    private func flash(_ text: String) {
        banner = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.banner == text { self?.banner = nil }
        }
    }

    // MARK: 缓存

    private var cacheURL: URL { AppPaths.cacheURL }

    private func saveCache() {
        let trimmed = mails.map { m -> MailItem in
            var c = m
            if let b = c.body, b.count > 8000 { c.body = String(b.prefix(8000)) }
            return c
        }
        do {
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            let data = try enc.encode(trimmed)
            try data.write(to: cacheURL, options: .atomic)
        } catch {
            // 忽略缓存失败
        }
    }

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheURL) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let items = try? dec.decode([MailItem].self, from: data), !items.isEmpty else { return }
        mails = items.sorted { $0.received > $1.received }
        cachedIDs = Set(mails.map { $0.id })
        if let attrs = try? FileManager.default.attributesOfItem(atPath: cacheURL.path),
           let mod = attrs[.modificationDate] as? Date {
            lastUpdated = mod
        }
        phase = .ready
    }

    func signOut() {
        auth.invalidate()
        WebKitDataCleaner.wipe()
        llmTask?.cancel()
        bodyTask?.cancel()
        mails = []
        analyses = []
        daily = nil
        weekly = nil
        urgent = []
        overviews = [:]
        llmCache.entries = [:]
        llmCache.overviews = [:]
        saveLLMCache()
        aiAnalyzedCount = 0
        aiLastRun = nil
        aiError = nil
        cachedIDs = []
        newMailCount = 0
        lastUpdated = nil
        accountEmail = nil
        bodyProgress = nil
        phase = .idle
        updateAIStateForConfig()
        try? FileManager.default.removeItem(at: cacheURL)
    }
}

// MARK: - WebKit 数据清理

enum WebKitDataCleaner {
    static func wipe() {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {}
    }
}

// MARK: - 离线渲染（仅供开发期截图验证）

extension MailStore {
    func importDemo(inboxPath: String, bodiesDir: String, llmCachePath: String? = nil, now: Date = Date()) {
        guard let raw = try? Data(contentsOf: URL(fileURLWithPath: inboxPath)),
              let arr = try? JSONSerialization.jsonObject(with: raw) as? [[String: Any]] else { return }
        var bodies: [String: String] = [:]
        if let files = try? FileManager.default.contentsOfDirectory(atPath: bodiesDir) {
            for f in files where f.hasSuffix(".json") {
                let p = (bodiesDir as NSString).appendingPathComponent(f)
                if let d = try? Data(contentsOf: URL(fileURLWithPath: p)),
                   let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                   let id = o["id"] as? String, let t = o["text"] as? String {
                    bodies[id] = t
                }
            }
        }
        let items: [MailItem] = arr.compactMap { o in
            guard let id = o["Id"] as? String,
                  let subject = o["Subject"] as? String,
                  let rec = o["ReceivedDateTime"] as? String,
                  let date = OutlookAPI.parseDate(rec) else { return nil }
            let from = (o["From"] as? [String: Any])?["EmailAddress"] as? [String: Any]
            return MailItem(id: id, subject: subject,
                            senderName: from?["Name"] as? String ?? "",
                            senderAddress: from?["Address"] as? String ?? "",
                            received: date,
                            preview: o["BodyPreview"] as? String ?? "",
                            body: bodies[id],
                            hasAttachments: o["HasAttachments"] as? Bool ?? false,
                            isRead: o["IsRead"] as? Bool ?? true,
                            importance: o["Importance"] as? String ?? "normal",
                            conversationId: o["ConversationId"] as? String,
                            webLink: o["WebLink"] as? String,
                            toAddresses: ((o["ToRecipients"] as? [[String: Any]] ?? []) + (o["CcRecipients"] as? [[String: Any]] ?? [])).compactMap {
                                ($0["EmailAddress"] as? [String: Any])?["Address"] as? String
                            })
        }
        mails = items.sorted { $0.received > $1.received }

        // 离线快照：如果给了 llm 演示缓存，就按 AI 结果渲染
        if let p = llmCachePath,
           let data = try? Data(contentsOf: URL(fileURLWithPath: p)),
           let cache = try? JSONDecoder().decode(LLMCacheFile.self, from: data), !cache.entries.isEmpty {
            demoMode = true
            llmCache = cache
            llmConfig = LLMConfig(enabled: true, preset: "demo", baseURL: "https://demo.local",
                                  model: cache.model.isEmpty ? "demo-model" : cache.model, apiKey: "demo")
            llmEnabled = true
            llmPreset = "demo"
            llmBaseURL = "https://demo.local"
            llmModel = llmConfig.model
            llmAPIKey = "demo"
            aiState = .done
            aiLastRun = cache.overviews["daily"]?.generatedAt ?? Date()
        } else {
            demoMode = false
        }

        demoNow = now
        recomputeAnalyses(now: now)
        rebuild(now: now)
        phase = .ready
        lastUpdated = now
    }
}
