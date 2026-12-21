import Foundation
import CryptoKit
import Security

// MARK: - 应用数据路径

enum AppPaths {
    static var supportDir: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("HKUMailDigest", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    static var cacheURL: URL { supportDir.appendingPathComponent("cache.json") }
    static var llmConfigURL: URL { supportDir.appendingPathComponent("llm-config.json") }
    static var llmCacheURL: URL { supportDir.appendingPathComponent("llm-cache.json") }
}

// MARK: - 大模型配置

struct LLMPreset: Identifiable {
    let id: String
    let title: String
    let detail: String
    let baseURL: String
    let model: String

    static let all: [LLMPreset] = [
        LLMPreset(id: "hku", title: "HKU GenAI（校内）",
                  detail: "用 HKU 学生账号额度，无需另买 Key，需校内网络或 VPN",
                  baseURL: "https://api.hku.hk/foundry/student/models",
                  model: "DeepSeek-V4.1-Flash-1017"),
        LLMPreset(id: "deepseek", title: "DeepSeek 官方",
                  detail: "api.deepseek.com · 按量付费",
                  baseURL: "https://api.deepseek.com", model: "deepseek-chat"),
        LLMPreset(id: "openai", title: "OpenAI",
                  detail: "api.openai.com · 按量付费",
                  baseURL: "https://api.openai.com/v1", model: "gpt-4o-mini"),
        LLMPreset(id: "custom", title: "自定义（OpenAI 兼容）",
                  detail: "任何兼容 /chat/completions 的服务",
                  baseURL: "", model: "")
    ]

    static func find(_ id: String) -> LLMPreset? { all.first { $0.id == id } }
}

struct LLMConfig: Codable, Equatable {
    var enabled: Bool = true
    var preset: String = "hku"
    var baseURL: String = "https://api.hku.hk/foundry/student/models"
    var model: String = "DeepSeek-V4.1-Flash-1017"
    var apiKey: String = ""

    var isConfigured: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var active: Bool { enabled && isConfigured }

    var endpointString: String {
        var s = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if !s.hasSuffix("/chat/completions") { s += "/chat/completions" }
        return s
    }

    /// "HKU GenAI" 预设走 `api-key` 头，其余走 `Authorization: Bearer`
    var usesApiKeyHeader: Bool { preset == "hku" }

    var modelLabel: String {
        if let p = LLMPreset.find(preset), p.id != "custom" { return p.title }
        return "自定义服务"
    }

    static func load() -> LLMConfig {
        guard let data = try? Data(contentsOf: AppPaths.llmConfigURL),
              let cfg = try? JSONDecoder().decode(LLMConfig.self, from: data) else {
            return LLMConfig()
        }
        return cfg
    }

    func save() {
        do {
            let data = try JSONEncoder().encode(self)
            try data.write(to: AppPaths.llmConfigURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600],
                                                   ofItemAtPath: AppPaths.llmConfigURL.path)
        } catch {
            // 忽略配置写入失败
        }
    }
}

// MARK: - 缓存结构

struct LLMCacheEntry: Codable, Hashable {
    var signature: String
    var result: LLMResult
}

struct LLMCacheFile: Codable {
    var version: Int = 2
    var promptVersion: String = LLMPrompt.version
    var model: String = ""
    var endpoint: String = ""
    var entries: [String: LLMCacheEntry] = [:]
    var overviews: [String: LLMOverview] = [:]

    static func load() -> LLMCacheFile {
        guard let data = try? Data(contentsOf: AppPaths.llmCacheURL),
              let f = try? JSONDecoder().decode(LLMCacheFile.self, from: data) else {
            return LLMCacheFile()
        }
        return f
    }

    func save() {
        do {
            let data = try JSONEncoder().encode(self)
            try data.write(to: AppPaths.llmCacheURL, options: .atomic)
        } catch {
            // 忽略缓存写入失败
        }
    }
}

// MARK: - 错误

struct LLMError: LocalizedError {
    var message: String
    var status: Int? = nil
    var fatal: Bool = false
    var errorDescription: String? { message }
}

struct LLMChunkOutcome {
    var results: [String: LLMResult] = [:]
    var failedIDs: [String] = []
    var errorMessage: String? = nil
    var fatal: Bool = false
}

// MARK: - 提示词（v2）

enum LLMPrompt {
    static let version = "taxonomy-2026-12-v2"

    static let system = """
你是一位细心、务实的港大商学院硕士生邮件助理。学生本人邮箱：{me}（发件人是这个地址的邮件是"我"发出的）。今天是 {today}（香港时间，UTC+8）。

请逐封阅读下面的邮件，判断每封的类别、具体类型、重要度、是否需要我本人行动、截止时间，并写一句话概括和建议行动。只输出一个 JSON 对象，不要任何解释或 Markdown。

## 一、category（七选一，按"这封邮件要我做什么"划分）
- course：课程学习 —— 课程通知、调课/取消、作业与提交、考试、选课注册、成绩、考勤、与某门课直接相关的教务通知。
- career：求职实习 —— 具体岗位/实习/校招、宣讲会、企业参访、招聘会、职业咨询/简历/面试活动、校友导师项目。
- admin：行政事务 —— 学费奖助、注册费、签证、住宿、保险、学生证、选课系统之外的事务办理、校方选举/问卷、防诈、图书馆/IT 等服务通知。
- event：活动讲座 —— 讲座、研讨会、社团、文体社交（bowling、coffee rave、圣诞聚会等）、不属于求职/学分的交流活动。
- personal：个人通信 —— 老师、同学、行政人员写给我本人的邮件、回复、小组讨论、我自己发出的邮件。
- noise：通知推广 —— 每日/每周汇编（HKU Daily Notices、Daily Jobs & Career Events、Latest Internships and Job Opportunities、Upcoming Company Events & Workshops、SOConnect Weekly Events Digest、Weekly Events Digest 等）、电子报、自动回执、验证码、订阅推送、促销广告、招聘平台群发。只讲一件具体事项的邮件不要归这里。
- other：确实无法归入以上六类。

要点：类别看"邮件的核心目的"，不是看发件人；群发汇编一律 noise（importance 最高 2），其内部就算提到岗位或讲座；一封邮件只选一个主要类别，其他内容写进 summary/action。

## 二、字段
- kind：2–6 个汉字的精准类型标签，如 "作业截止"、"课程取消"、"调课改期"、"考试安排"、"选课注册"、"缴费截止"、"讲座报名"、"岗位内推"、"宣讲会"、"招聘会"、"企业参访"、"活动邀请"、"个人往来"、"每日简报"、"回执/验证"、"推广"、"其他"。
- summary：一句话（≤45 字）概括这封邮件对我最重要的信息：谁、什么事、最关键的时间/数字。不要空话。
- action：我该做什么（≤30 字、祈使句、具体到动作与时间/对象，如 "12月18日 12:00 前在 Zoom 报名"、"登录 Moodle 提交期中报告"、"回复 Carol 确认参与分"）。没有明确行动就写 ""。
- action_required：我本人是否需要回应/提交/报名/缴费/决定/赴约等，true/false。
- importance：1–5 的整数（跨类别统一标准）：
  5 = 必须马上处理：会扣分/影响成绩或学籍、逾期罚款、错过关键截止、直接关系我的明确点名任务；
  4 = 重要：需要我处理，或有明确截止/机会值得安排时间（如具体岗位投递、考试/作业提醒、重要个人事务）；
  3 = 值得知道：与我相关但不紧急，或可选参加的活动/讲座、信息型个人往来；
  2 = 低：群发汇编/简报/一般通知/社交宣传/自动回执；
  1 = 可忽略：验证码、电子回执、广告、与我无关的群发。
  重要度要敢于区分：不要都给 3–4 分。汇编类最高 2。
- deadlines：邮件里明确的截止/开放/举行时间，最多 3 个。每个 {"date":"YYYY-MM-DD" 或 "YYYY-MM-DD HH:mm","raw":"原文片段（≤60字）"}。只列邮件明确给出或可直接推断的日期；没有就 []。日期按香港时间；年份用今天的年份，若日期早于今天 60 天以上按明年算。截止类优先于活动举行时间；两者都有时也列举行时间。不要编日期。
- course_code：若属于某门课，写代码如 "MSMK7031"，否则 ""。
- org：涉及的公司/机构/院系（≤20 字），否则 ""。
- role：若为岗位，写职位名（≤20 字），否则 ""。
- channel：投递/报名渠道（如 "CDT Portal"、"HKU Portal"、"邮件回复"、"Zoom 报名"），无法判断写 ""。
- link：邮件正文里与我下一步动作最相关的原始链接（完整 URL，不改写）；没有就 ""。

## 三、硬性要求
1. 只输出合法 JSON：{"results":[{"id":"...","category":"...","kind":"...","summary":"...","action":"...","action_required":true,"importance":4,"deadlines":[{"date":"...","raw":"..."}],"course_code":"","org":"","role":"","channel":"","link":""}]}。
2. 每封邮件恰好一条结果，id 用我给的 "邮件 N" 里的 N（字符串）。不要遗漏、不要合并。
3. summary/action 用简体中文，保留课程代码、公司名、专有名词原文；金额、日期、时间、地点等数字必须与原文一致，不要编造。
4. 我本人发出的邮件（发件人 = {me}）是我写给别人的：归 personal（或按内容），summary 写"我…"，不要把我当成别人，action 仅在确实需要我继续跟进时才填。
5. 拿不准时选 other 或取较保守的类别，importance 按"错过会怎样"判断；宁可少打扰，也不要漏掉真正要紧的事。
"""

    static let overviewSystem = """
你是一位务实的港大商学院硕士生邮件助理。今天是 {today}（香港时间）。下面是我最近 {window} 的邮件分析结果（已按重要度排序，已排除汇编推广）。
请写一份"给忙人的概览"：只讲真正需要我知道/处理的事，按时间或重要性排序；把同一件事合并说；不要复述所有邮件，不要列清单。
输出 JSON：{"headline":"不超过 24 字的标题，点出最要紧的 1–2 件事","overview":"2–4 句、总长不超过 120 字：先说我马上要做什么（带时间），再说其他值得知道的事"}。
不要编造日期或事实；如果确实没有要紧事，就直说"这段时间没有需要我处理的事"。
"""
}

// MARK: - TLS：信任 HKU 使用的 DigiCert 根证书

final class PinnedTrustDelegate: NSObject, URLSessionDelegate {
    static let shared = PinnedTrustDelegate()

    private let anchors: [SecCertificate]

    override init() {
        var list: [SecCertificate] = []
        var candidates: [URL] = []
        if let u = Bundle.main.url(forResource: "DigiCertTLSRSASHA4096RootG5", withExtension: "cer") { candidates.append(u) }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        candidates.append(cwd.appendingPathComponent("Resources/DigiCertTLSRSASHA4096RootG5.cer"))
        candidates.append(cwd.appendingPathComponent("../Resources/DigiCertTLSRSASHA4096RootG5.cer"))
        candidates.append(cwd.deletingLastPathComponent().appendingPathComponent("Resources/DigiCertTLSRSASHA4096RootG5.cer"))
        if let env = ProcessInfo.processInfo.environment["HKU_EXTRA_CA"] {
            candidates.append(URL(fileURLWithPath: env))
        }
        for url in candidates {
            if let data = try? Data(contentsOf: url),
               let cert = SecCertificateCreateWithData(nil, data as CFData) {
                list.append(cert)
                break
            }
        }
        anchors = list
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        // 1) 先用系统信任评估：DeepSeek / OpenAI 等公共 CA 签发的端点走这里
        if SecTrustEvaluateWithError(trust, nil) {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        // 2) 系统不信任时（部分机器的证书链里没有 HKU 用的 DigiCert G5 根），
        //    再用 App 内置的根证书评估一次
        if !anchors.isEmpty {
            SecTrustSetAnchorCertificates(trust, anchors as CFArray)
            SecTrustSetAnchorCertificatesOnly(trust, true)
            if SecTrustEvaluateWithError(trust, nil) {
                completionHandler(.useCredential, URLCredential(trust: trust))
                return
            }
        }
        completionHandler(.cancelAuthenticationChallenge, nil)
    }
}

// MARK: - 大模型客户端

final class LLMService: @unchecked Sendable {
    let config: LLMConfig
    private let session: URLSession

    init(config: LLMConfig) {
        self.config = config
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 90
        cfg.timeoutIntervalForResource = 300
        cfg.httpMaximumConnectionsPerHost = 4
        cfg.waitsForConnectivity = false
        session = URLSession(configuration: cfg, delegate: PinnedTrustDelegate.shared, delegateQueue: nil)
    }

    // MARK: 工具 / 指纹

    /// 邮件内容指纹：主题 + 正文（无正文时用预览）。正文补全后指纹变化，会重新分析。
    static func signature(for mail: MailItem) -> String {
        let body = mail.body ?? mail.preview
        let raw = mail.cleanSubject + "\n" + String(body.prefix(5000))
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// 从收件人里推断"我"的邮箱地址（出现次数最多的地址）
    static func guessMe(from mails: [MailItem]) -> String? {
        var counts: [String: Int] = [:]
        for m in mails {
            for a in m.toAddresses {
                let s = a.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                if s.contains("@") { counts[s, default: 0] += 1 }
            }
        }
        return counts.max { $0.value < $1.value }?.key
    }

    static func sha(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func hkDateFormatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Hong_Kong") ?? .current
        f.dateFormat = format
        return f
    }

    static func todayString(_ now: Date) -> String {
        let f = hkDateFormatter("yyyy-MM-dd EEEE")
        let zh = Locale(identifier: "zh_Hans_HK")
        f.locale = zh
        return f.string(from: now)
    }

    // MARK: 请求

    private func errorSnippet(_ data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = obj["error"] as? [String: Any], let m = err["message"] as? String { return m }
            if let err = obj["error"] as? String { return err }
            if let m = obj["message"] as? String { return m }
            if let d = obj["detail"] as? String { return d }
        }
        return String(data: data.prefix(200), encoding: .utf8)?.replacingOccurrences(of: "\n", with: " ") ?? ""
    }

    private func rawChat(messages: [[String: String]], maxTokens: Int, temperature: Double,
                         jsonMode: Bool, allowRetry: Bool = true) async throws -> String {
        guard let url = URL(string: config.endpointString) else {
            throw LLMError(message: "接口地址格式不正确：\(config.baseURL)", fatal: true)
        }
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw LLMError(message: "尚未填写 API Key", fatal: true) }

        var payload: [String: Any] = [
            "model": config.model,
            "messages": messages,
            "temperature": temperature,
            "max_tokens": maxTokens,
            "stream": false
        ]
        if jsonMode { payload["response_format"] = ["type": "json_object"] }
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            throw LLMError(message: "无法构造请求体", fatal: true)
        }

        var lastError: LLMError?
        let attempts = allowRetry ? 3 : 1
        for attempt in 0..<attempts {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 90
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("HKUMailDigest/2.0", forHTTPHeaderField: "User-Agent")
            if config.usesApiKeyHeader {
                req.setValue(key, forHTTPHeaderField: "api-key")
            } else {
                req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            req.httpBody = body

            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse else {
                    throw LLMError(message: "模型服务返回了无法识别的响应")
                }
                if (200...299).contains(http.statusCode) {
                    return try Self.extractContent(data)
                }
                let snippet = errorSnippet(data)
                let tail = snippet.isEmpty ? "" : "：\(snippet.prefix(140))"
                switch http.statusCode {
                case 400:
                    if jsonMode {
                        // 有些兼容服务不支持 response_format，去掉后重试一次
                        return try await rawChat(messages: messages, maxTokens: maxTokens,
                                                 temperature: temperature, jsonMode: false, allowRetry: allowRetry)
                    }
                    throw LLMError(message: "模型拒绝了请求（HTTP 400）\(tail)", status: 400, fatal: true)
                case 401:
                    throw LLMError(message: "API Key 无效或已过期（HTTP 401）\(tail)", status: 401, fatal: true)
                case 403:
                    throw LLMError(message: "没有权限访问该模型（HTTP 403）\(tail)", status: 403, fatal: true)
                case 404:
                    throw LLMError(message: "接口地址或模型名不正确（HTTP 404）\(tail)", status: 404, fatal: true)
                case 429:
                    lastError = LLMError(message: "请求过于频繁或额度不足（HTTP 429）\(tail)", status: 429)
                case 500...599:
                    lastError = LLMError(message: "模型服务暂时不可用（HTTP \(http.statusCode)）\(tail)", status: http.statusCode)
                default:
                    lastError = LLMError(message: "模型服务返回错误（HTTP \(http.statusCode)）\(tail)", status: http.statusCode)
                }
            } catch let e as LLMError {
                if e.fatal || e.status == 400 { throw e }
                lastError = e
            } catch let e as URLError {
                switch e.code {
                case .timedOut:
                    lastError = LLMError(message: "请求超时（90 秒），模型可能繁忙，请稍后重试")
                case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .dnsLookupFailed:
                    lastError = LLMError(message: "无法连接模型服务：请检查网络、VPN 或接口地址")
                case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
                    lastError = LLMError(message: "HTTPS 证书校验失败：请确认接口地址正确且网络环境可信", fatal: true)
                default:
                    lastError = LLMError(message: "网络错误：\(e.localizedDescription)")
                }
            } catch {
                lastError = LLMError(message: "请求失败：\(error.localizedDescription)")
            }
            if attempt < attempts - 1 {
                let wait = attempt == 0 ? 1.2 : 2.8
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
        throw lastError ?? LLMError(message: "请求失败")
    }

    private static func extractContent(_ data: Data) throws -> String {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw LLMError(message: "模型返回格式无法解析（缺少 choices）")
        }
        var content = message["content"] as? String ?? ""
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let parts = message["content"] as? [[String: Any]] {
            content = parts.compactMap { $0["text"] as? String }.joined()
        }
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let reasoning = message["reasoning_content"] as? String {
            content = reasoning
        }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LLMError(message: "模型返回了空内容")
        }
        return content
    }

    /// 从模型文本里提取第一个完整 JSON 对象（容忍 ```json 围栏与前后说明）
    static func extractJSONObject(from text: String) -> [String: Any]? {
        var s = text
        if let fence = s.range(of: "```") {
            // 去掉第一段围栏
            let after = s[fence.upperBound...]
            if let nl = after.firstIndex(of: "\n") {
                s = String(after[after.index(after: nl)...])
            }
            if let end = s.range(of: "```") { s = String(s[..<end.lowerBound]) }
        }
        guard let start = s.firstIndex(of: "{"), let end = s.lastIndex(of: "}"), start < end else { return nil }
        let sub = String(s[start...end])
        guard let data = sub.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj
    }

    // MARK: 单批分析

    private static func cleanBody(_ text: String) -> String {
        var lines: [String] = []
        let cutPatterns = [
            #"(?i)^\s*(on .+ wrote:|from: .+|-----original message-----|________________________________)"#,
            #"^\s*(发件人|寄件者)[:：]"#
        ]
        for ln in text.components(separatedBy: .newlines) {
            if cutPatterns.contains(where: { ln.range(of: $0, options: .regularExpression) != nil }) { break }
            lines.append(ln)
        }
        var out = lines.joined(separator: "\n")
        out = out.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func buildAnalysisMessages(_ mails: [MailItem], me: String?, today: Date) -> [[String: String]] {
        let meAddr = (me ?? "").lowercased()
        var parts: [String] = []
        for (i, m) in mails.enumerated() {
            let body = cleanBody(m.body ?? m.preview)
            var head = "### 邮件 \(i)\n发件人: \(m.displaySender) <\(m.senderAddress)>"
            if meAddr == m.senderEmail { head += "（这是我自己发出的邮件）" }
            var lines = [head]
            if !m.toAddresses.isEmpty { lines.append("收件人: " + m.toAddresses.joined(separator: ", ")) }
            let dateStr = hkDateFormatter("yyyy-MM-dd HH:mm").string(from: m.received)
            lines.append("时间: \(dateStr) (HKT)")
            lines.append("主题: \(m.cleanSubject)")
            lines.append("正文节选:")
            lines.append(String(body.prefix(1400)))
            parts.append(lines.joined(separator: "\n"))
        }
        let sys = LLMPrompt.system
            .replacingOccurrences(of: "{today}", with: todayString(today))
            .replacingOccurrences(of: "{me}", with: meAddr.isEmpty ? "（未知，可忽略此条）" : meAddr)
        return [["role": "system", "content": sys], ["role": "user", "content": parts.joined(separator: "\n\n")]]
    }

    private func analyzeBatch(_ chunk: [MailItem], me: String?, today: Date) async throws -> [String: LLMResult] {
        let messages = Self.buildAnalysisMessages(chunk, me: me, today: today)
        let content = try await rawChat(messages: messages, maxTokens: 3000, temperature: 0.2, jsonMode: true)
        guard let obj = Self.extractJSONObject(from: content),
              let raw = obj["results"] as? [[String: Any]] else {
            throw LLMError(message: "模型输出不是预期的 JSON 结构")
        }
        let data = try JSONSerialization.data(withJSONObject: raw)
        var decoded: [LLMResult]
        do {
            decoded = try JSONDecoder().decode([LLMResult].self, from: data)
        } catch {
            throw LLMError(message: "模型 JSON 字段不完整：\(error.localizedDescription)")
        }
        let idSet = Set(chunk.map { $0.id })
        var out: [String: LLMResult] = [:]
        for (i, r) in decoded.enumerated() {
            var res = r
            let rid: String
            if let x = res.id, idSet.contains(x) {
                rid = x
            } else {
                rid = chunk[i].id
            }
            res.id = rid
            out[rid] = res
        }
        return out
    }

    /// 带容错的单批分析：解析失败自动拆半重试，单封失败则只标记该封。
    func analyzeRobust(_ chunk: [MailItem], me: String?, today: Date, depth: Int = 0) async -> LLMChunkOutcome {
        do {
            let r = try await analyzeBatch(chunk, me: me, today: today)
            var out = LLMChunkOutcome()
            var missing: [MailItem] = []
            for m in chunk {
                if let x = r[m.id] { out.results[m.id] = x } else { missing.append(m) }
            }
            if !missing.isEmpty && chunk.count > 1 && depth < 4 {
                // 模型漏了某几封：对漏掉的再单独请求一次
                let again = await analyzeRobust(missing, me: me, today: today, depth: depth + 1)
                out.results.merge(again.results) { a, _ in a }
                out.failedIDs = again.failedIDs
                out.errorMessage = again.errorMessage
                out.fatal = again.fatal
            } else {
                out.failedIDs = missing.map { $0.id }
            }
            return out
        } catch let e as LLMError where e.fatal {
            return LLMChunkOutcome(failedIDs: chunk.map { $0.id }, errorMessage: e.errorDescription, fatal: true)
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if chunk.count > 1 && depth < 4 {
                let mid = chunk.count / 2
                let a = await analyzeRobust(Array(chunk[..<mid]), me: me, today: today, depth: depth + 1)
                if a.fatal { return a }
                let b = await analyzeRobust(Array(chunk[mid...]), me: me, today: today, depth: depth + 1)
                var out = LLMChunkOutcome()
                out.results = a.results.merging(b.results) { x, _ in x }
                out.failedIDs = a.failedIDs + b.failedIDs
                out.errorMessage = a.errorMessage ?? b.errorMessage
                out.fatal = a.fatal || b.fatal
                return out
            }
            return LLMChunkOutcome(failedIDs: chunk.map { $0.id }, errorMessage: msg)
        }
    }

    // MARK: 概览

    static func overviewSelection(_ analyses: [MailAnalysis], limit: Int = 18) -> [MailAnalysis] {
        let pool = analyses.filter { !$0.category.isLowPriority && $0.importance >= 3 }
        let sorted = pool.sorted { a, b in
            if a.importance != b.importance { return a.importance > b.importance }
            let ad = a.primaryDeadline?.date ?? .distantFuture
            let bd = b.primaryDeadline?.date ?? .distantFuture
            if ad != bd { return ad < bd }
            return a.mail.received > b.mail.received
        }
        return Array(sorted.prefix(limit))
    }

    static func overviewSignature(kind: DigestKind, analyses: [MailAnalysis], now: Date) -> String {
        let day = hkDateFormatter("yyyy-MM-dd").string(from: now)
        let sel = overviewSelection(analyses)
        let body = sel.map { "\($0.id)|\($0.importance)|\($0.category.rawValue)|\($0.trimmedSummary)" }.joined(separator: "\n")
        return sha(kind.rawValue + "|" + day + "|" + body)
    }

    static func buildOverviewMessages(kind: DigestKind, analyses: [MailAnalysis], now: Date) -> [[String: String]] {
        let window = kind == .daily ? "24 小时" : "7 天"
        var counts: [MailCategory: Int] = [:]
        for a in analyses { counts[a.category, default: 0] += 1 }
        var statLine = "统计：近 \(window) 共收到 \(analyses.count) 封邮件"
        let parts = MailCategory.allCases.compactMap { c -> String? in
            guard let n = counts[c], n > 0 else { return nil }
            return "\(c.title) \(n)"
        }
        if !parts.isEmpty { statLine += "（" + parts.joined(separator: "，") + "）" }
        let sel = overviewSelection(analyses)
        var lines: [String] = [statLine, "", "重点邮件（按重要度排序）："]
        for (i, a) in sel.enumerated() {
            var line = "\(i + 1). [重要度\(a.importance)｜\(a.category.title)·\(a.kind)] \(a.trimmedSummary)"
            if let d = a.primaryDeadline {
                let ds = hkDateFormatter(d.hasTime ? "M月d日 HH:mm" : "M月d日").string(from: d.date)
                line += "｜时间：\(ds)"
            }
            if !a.trimmedAction.isEmpty { line += "｜建议：\(a.trimmedAction)" }
            lines.append(line)
        }
        let sys = LLMPrompt.overviewSystem
            .replacingOccurrences(of: "{today}", with: todayString(now))
            .replacingOccurrences(of: "{window}", with: window)
        return [["role": "system", "content": sys], ["role": "user", "content": lines.joined(separator: "\n")]]
    }

    func overview(kind: DigestKind, analyses: [MailAnalysis], now: Date) async throws -> (headline: String, overview: String) {
        let messages = Self.buildOverviewMessages(kind: kind, analyses: analyses, now: now)
        let content = try await rawChat(messages: messages, maxTokens: 600, temperature: 0.3, jsonMode: true)
        guard let obj = Self.extractJSONObject(from: content) else {
            throw LLMError(message: "概览输出不是 JSON")
        }
        let h = (obj["headline"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let o = (obj["overview"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !h.isEmpty || !o.isEmpty else { throw LLMError(message: "概览内容为空") }
        return (h.isEmpty ? "本期邮件概览" : h, o)
    }

    // MARK: 连接测试

    func testConnection() async throws -> String {
        let messages = [
            ["role": "system", "content": "你是连通性测试助手。只输出 JSON。"],
            ["role": "user", "content": "只输出 {\"ok\":true}"]
        ]
        let started = Date()
        let content = try await rawChat(messages: messages, maxTokens: 40, temperature: 0,
                                        jsonMode: true, allowRetry: false)
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        let snippet = content.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30)
        return "连接成功 · \(config.model) · \(ms)ms · 返回 \(snippet)"
    }
}
