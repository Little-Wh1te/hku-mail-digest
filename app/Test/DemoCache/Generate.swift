import Foundation

/// 开发期工具：用真实 HKU GenAI 接口跑一遍全部演示邮件，产出离线演示用 LLM 缓存。
/// 运行：./Test/run-demo-cache.sh [inbox.json] [bodiesDir] [输出路径]
@main
struct DemoCacheGenerator {
    static func parseISO(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    static func main() async {
        let root = FileManager.default.currentDirectoryPath
        let parent = (root as NSString).deletingLastPathComponent
        let args = CommandLine.arguments
        let inboxPath = args.count > 1 ? args[1] : parent + "/.data/inbox.json"
        let bodiesDir = args.count > 2 ? args[2] : parent + "/.data/bodies"
        let outPath = args.count > 3 ? args[3] : parent + "/.data/llm-demo-cache.json"

        guard let raw = try? Data(contentsOf: URL(fileURLWithPath: inboxPath)),
              let arr = try? JSONSerialization.jsonObject(with: raw) as? [[String: Any]] else {
            print("无法读取 inbox.json:", inboxPath); exit(1)
        }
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
                  let date = parseISO(rec) else { return nil }
            let from = (o["From"] as? [String: Any])?["EmailAddress"] as? [String: Any]
            let tos = ((o["ToRecipients"] as? [[String: Any]] ?? []) + (o["CcRecipients"] as? [[String: Any]] ?? [])).compactMap {
                ($0["EmailAddress"] as? [String: Any])?["Address"] as? String
            }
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
                            toAddresses: tos)
        }
        let mails = items.sorted { $0.received > $1.received }
        print("载入邮件 \(mails.count) 封，有正文 \(mails.filter { $0.body != nil }.count) 封")

        let keyPath = ProcessInfo.processInfo.environment["HKU_KEY_FILE"] ?? "/tmp/.hku_key"
        let key = ((try? String(contentsOfFile: keyPath, encoding: .utf8)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, let preset = LLMPreset.find("hku") else {
            print("缺少 API Key（\(keyPath)）或预设"); exit(1)
        }
        let cfg = LLMConfig(enabled: true, preset: "hku",
                            baseURL: preset.baseURL, model: preset.model, apiKey: key)
        let service = LLMService(config: cfg)
        // 演示快照固定在一个有代表性的时间点（数据抓取当天 2026-12-11 18:30 HKT），
        // 这样 24h 窗口、截止日相对时间等与邮件实际内容一致。
        var now = Date()
        if let s = ProcessInfo.processInfo.environment["HKU_NOW"] {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime]
            if let d = f.date(from: s) { now = d }
        }
        print("参考时间 now =", now)
        let me = LLMService.guessMe(from: mails)
        print("我:", me ?? "(未知)", "· endpoint:", cfg.endpointString, "· model:", cfg.model)

        var cache = LLMCacheFile()
        cache.version = 2
        cache.promptVersion = LLMPrompt.version
        cache.model = cfg.model
        cache.endpoint = cfg.endpointString

        // 断点续跑：载入已有缓存中签名匹配的条目
        if let old = try? Data(contentsOf: URL(fileURLWithPath: outPath)),
           let prev = try? JSONDecoder().decode(LLMCacheFile.self, from: old),
           prev.promptVersion == LLMPrompt.version, prev.model == cfg.model, prev.endpoint == cfg.endpointString {
            for m in mails {
                if let e = prev.entries[m.id], e.signature == LLMService.signature(for: m) {
                    cache.entries[m.id] = e
                }
            }
            cache.overviews = prev.overviews
            print("续跑：已有 \(cache.entries.count) 封可用缓存")
        }
        let pending = mails.filter { cache.entries[$0.id]?.signature != LLMService.signature(for: $0) }
        print("待分析 \(pending.count) 封")

        let chunkSize = Int(ProcessInfo.processInfo.environment["HKU_CHUNK"] ?? "12") ?? 12
        let concurrency = Int(ProcessInfo.processInfo.environment["HKU_CONCURRENCY"] ?? "4") ?? 4
        let chunks = stride(from: 0, to: pending.count, by: chunkSize).map {
            Array(pending[$0..<min($0 + chunkSize, pending.count)])
        }
        let started = Date()
        var failedTotal = 0
        var fatalHit = false
        print("分 \(chunks.count) 批，每批 \(chunkSize) 封，并发 \(concurrency)")

        await withTaskGroup(of: (Int, LLMChunkOutcome).self) { group in
            var next = 0
            for _ in 0..<min(concurrency, chunks.count) {
                let i = next
                next += 1
                let chunk = chunks[i]
                group.addTask { (i, await service.analyzeRobust(chunk, me: me, today: now)) }
            }
            var completedChunks = 0
            while let (i, outcome) = await group.next() {
                completedChunks += 1
                for (id, res) in outcome.results {
                    if let mail = pending.first(where: { $0.id == id }) {
                        cache.entries[id] = LLMCacheEntry(signature: LLMService.signature(for: mail), result: res)
                    }
                }
                if !outcome.failedIDs.isEmpty {
                    failedTotal += outcome.failedIDs.count
                    print("  批 \(i + 1) 失败 \(outcome.failedIDs.count): \(outcome.errorMessage ?? "")")
                }
                if outcome.fatal {
                    fatalHit = true
                    print("致命错误：", outcome.errorMessage ?? "")
                }
                print("  完成 \(completedChunks)/\(chunks.count) 批，累计 \(cache.entries.count)/\(mails.count) 封，用时 \(Int(Date().timeIntervalSince(started)))s")
                let partial = URL(fileURLWithPath: outPath)
                if let d = try? JSONEncoder().encode(cache) { try? d.write(to: partial, options: .atomic) }
                if !fatalHit && next < chunks.count {
                    let j = next
                    next += 1
                    let chunk = chunks[j]
                    group.addTask { (j, await service.analyzeRobust(chunk, me: me, today: now)) }
                }
            }
        }
        print("逐封分析完成：成功 \(cache.entries.count) / \(mails.count)，失败 \(failedTotal)，用时 \(Int(Date().timeIntervalSince(started)))s")

        // 用 AI 结果构建分析（与 App 相同的组合逻辑）
        let analyses: [MailAnalysis] = mails.compactMap { m in
            guard let e = cache.entries[m.id] else { return nil }
            return Classifier.analysis(from: m, result: e.result, now: now)
        }

        // 概览（日报 + 周报）
        for kind in [DigestKind.daily, DigestKind.weekly] {
            let sig = LLMService.overviewSignature(kind: kind, analyses: analyses, now: now)
            do {
                let out = try await service.overview(kind: kind, analyses: analyses, now: now)
                cache.overviews[kind.rawValue] = LLMOverview(signature: sig, headline: out.headline,
                                                             overview: out.overview, generatedAt: now)
                print("概览 \(kind.rawValue): [\(out.headline)] \(out.overview.prefix(80))…")
            } catch {
                print("概览 \(kind.rawValue) 失败：", (error as? LLMError)?.message ?? error.localizedDescription)
            }
        }

        do {
            let data = try JSONEncoder().encode(cache)
            try data.write(to: URL(fileURLWithPath: outPath), options: .atomic)
            print("已写入", outPath, "大小", data.count / 1024, "KB")
        } catch {
            print("写入失败:", error)
        }

        // 汇总统计
        var catCount: [MailCategory: Int] = [:]
        var impCount: [Int: Int] = [:]
        for a in analyses {
            catCount[a.category, default: 0] += 1
            impCount[a.importance, default: 0] += 1
        }
        print("类别分布:", MailCategory.allCases.map { "\($0.title)=\(catCount[$0] ?? 0)" }.joined(separator: " "))
        print("重要度分布:", (1...5).map { "\($0)=\(impCount[$0] ?? 0)" }.joined(separator: " "))
        exit(0)
    }
}
