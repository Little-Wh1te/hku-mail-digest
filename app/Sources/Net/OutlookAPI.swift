import Foundation

// MARK: - Outlook REST v2 客户端

struct OutlookAPI {
    static let base = URL(string: "https://outlook.office.com/api/v2.0")!
    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 45
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.waitsForConnectivity = true
        session = URLSession(configuration: cfg)
    }

    // MARK: 列表

    /// 拉取最近邮件（按收件时间倒序），最多 `maxCount` 封，遇到早于 `cutoff` 的停止
    func recentMessages(token: String, maxCount: Int = 400, cutoff: Date) async throws -> [MailItem] {
        var out: [MailItem] = []
        var url = composeURL(top: 100, select: Self.listSelect)
        var guardCount = 0
        while let u = url, out.count < maxCount, guardCount < 12 {
            guardCount += 1
            let data = try await get(u, token: token)
            let page = Self.parseList(data)
            out.append(contentsOf: page.items)
            if let last = page.items.last, last.received < cutoff { break }
            if page.items.isEmpty { break }
            url = page.next
        }
        return Array(out.prefix(maxCount))
    }

    private static let listSelect = [
        "Id", "Subject", "From", "ToRecipients", "ReceivedDateTime", "BodyPreview",
        "HasAttachments", "IsRead", "Importance", "ConversationId", "WebLink", "Categories"
    ].joined(separator: ",")

    private func composeURL(top: Int, select: String) -> URL? {
        var c = URLComponents(url: Self.base.appendingPathComponent("me/messages"), resolvingAgainstBaseURL: false)
        c?.queryItems = [
            URLQueryItem(name: "$top", value: "\(top)"),
            URLQueryItem(name: "$orderby", value: "ReceivedDateTime desc"),
            URLQueryItem(name: "$select", value: select)
        ]
        return c?.url
    }

    // MARK: 正文

    func messageBody(id: String, token: String) async throws -> String? {
        let enc = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id
        let url = Self.base.appendingPathComponent("me/messages/\(enc)")
        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "$select", value: "Body")]
        guard let u = c?.url else { return nil }
        let data = try await get(u, token: token)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = obj["Body"] as? [String: Any],
              let content = body["Content"] as? String else { return nil }
        return HTML.plainText(content)
    }

    // MARK: 请求

    private func get(_ url: URL, token: String, attempt: Int = 0) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("HKUMailDigest/1.0", forHTTPHeaderField: "User-Agent")
        req.setValue("IdType=\"ImmutableId\"", forHTTPHeaderField: "Prefer")
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { return data }
        switch http.statusCode {
        case 200...299:
            return data
        case 401:
            throw AuthError.http(401, "登录已过期")
        case 429, 503:
            if attempt < 3 {
                let delay = UInt64(1_500_000_000 * UInt64(attempt + 1))
                try? await Task.sleep(nanoseconds: delay)
                return try await get(url, token: token, attempt: attempt + 1)
            }
            throw AuthError.http(http.statusCode, "请求过于频繁，请稍后重试")
        default:
            let msg = String(data: data, encoding: .utf8)?.prefix(200) ?? ""
            throw AuthError.http(http.statusCode, String(msg))
        }
    }

    // MARK: 解析

    private struct Page {
        var items: [MailItem]
        var next: URL?
    }

    private static func parseList(_ data: Data) -> Page {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Page(items: [], next: nil)
        }
        let arr = obj["value"] as? [[String: Any]] ?? []
        let items = arr.compactMap(parseMail)
        var next: URL?
        if let s = obj["@odata.nextLink"] as? String { next = URL(string: s) }
        return Page(items: items, next: next)
    }

    private static let iso1: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let iso2: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func parseDate(_ s: String) -> Date? {
        iso1.date(from: s) ?? iso2.date(from: s)
    }

    static func parseMail(_ o: [String: Any]) -> MailItem? {
        guard let id = o["Id"] as? String,
              let subject = o["Subject"] as? String,
              let rec = o["ReceivedDateTime"] as? String,
              let date = parseDate(rec) else { return nil }
        let from = (o["From"] as? [String: Any])?["EmailAddress"] as? [String: Any]
        let tos = (o["ToRecipients"] as? [[String: Any]] ?? []).compactMap {
            ($0["EmailAddress"] as? [String: Any])?["Address"] as? String
        }
        return MailItem(id: id,
                        subject: subject,
                        senderName: from?["Name"] as? String ?? "",
                        senderAddress: from?["Address"] as? String ?? "",
                        received: date,
                        preview: o["BodyPreview"] as? String ?? "",
                        body: nil,
                        hasAttachments: o["HasAttachments"] as? Bool ?? false,
                        isRead: o["IsRead"] as? Bool ?? true,
                        importance: o["Importance"] as? String ?? "normal",
                        conversationId: o["ConversationId"] as? String,
                        webLink: o["WebLink"] as? String,
                        toAddresses: tos)
    }
}

// MARK: - HTML → 纯文本

enum HTML {
    static func plainText(_ html: String) -> String {
        var s = html
        // 去掉 script/style
        s = s.replacingOccurrences(of: "(?is)<(script|style)[^>]*>.*?</\\1>", with: " ", options: .regularExpression)
        // 块级标签转换行
        s = s.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</(p|div|tr|li|h[1-6])>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</td>", with: " ", options: .regularExpression)
        // 去标签
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        // 实体
        s = decodeEntities(s)
        // 空白归一
        s = s.replacingOccurrences(of: "[ \\t\\u{00a0}]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\n[ \\t]*", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ s: String) -> String {
        var out = s
        let map = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"",
                   "&#39;": "'", "&apos;": "'", "&mdash;": "—", "&ndash;": "–", "&hellip;": "…",
                   "&rsquo;": "’", "&lsquo;": "‘", "&ldquo;": "“", "&rdquo;": "”", "&middot;": "·"]
        for (k, v) in map { out = out.replacingOccurrences(of: k, with: v) }
        // 数字实体
        if let re = try? NSRegularExpression(pattern: "&#(\\d{1,5});") {
            let matches = re.matches(in: out, range: NSRange(out.startIndex..., in: out)).reversed()
            for m in matches {
                guard let r = Range(m.range, in: out),
                      let cr = Range(m.range(at: 1), in: out),
                      let code = UInt32(out[cr]), let scalar = Unicode.Scalar(code) else { continue }
                out.replaceSubrange(r, with: String(Character(scalar)))
            }
        }
        return out
    }
}
