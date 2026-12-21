import Foundation
import WebKit

// MARK: - 令牌来源

protocol TokenProvider: AnyObject {
    func freshToken() async throws -> String
}

enum AuthError: LocalizedError {
    case cancelled
    case timedOut
    case notLoggedIn
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .cancelled: return "登录已取消"
        case .timedOut: return "登录超时，请重试"
        case .notLoggedIn: return "尚未登录"
        case .http(let code, let msg): return "服务器返回 \(code)：\(msg)"
        }
    }
}

/// 用 WKWebView 走学校 ADFS 登录；注入脚本拦截 OWA 自身的 Authorization 头，
/// 抓到 outlook.office.com 的 Bearer 令牌后交给原生代码调用 REST 接口。
final class WebAuth: NSObject, ObservableObject {
    /// 需要展示登录界面（由 MailStore 监听，驱动 SwiftUI sheet）
    var onLoginStateChange: ((Bool) -> Void)?

    private var waiter: ((Result<String, Error>) -> Void)?
    private var cachedToken: (value: String, expiry: Date)?
    /// 当前登录账号（从令牌里读，不写死）
    private(set) var accountEmail: String?
    private var timeoutWork: DispatchWorkItem?

    /// 已有可用令牌则直接返回；否则请求界面展示登录页并等待
    func freshToken() async throws -> String {
        if let c = cachedToken, c.expiry > Date().addingTimeInterval(60) {
            return c.value
        }
        if waiter != nil {
            // 已有等待中的登录流程，稍等重试
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if let c = cachedToken, c.expiry > Date().addingTimeInterval(60) { return c.value }
            throw AuthError.timedOut
        }
        return try await withCheckedThrowingContinuation { cont in
            DispatchQueue.main.async {
                self.waiter = { result in
                    switch result {
                    case .success(let t): cont.resume(returning: t)
                    case .failure(let e): cont.resume(throwing: e)
                    }
                }
                self.onLoginStateChange?(true)
                let work = DispatchWorkItem { [weak self] in
                    self?.finish(.failure(AuthError.timedOut))
                }
                self.timeoutWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 300, execute: work)
            }
        }
    }

    func invalidate() {
        cachedToken = nil
    }

    /// 登录页抓到令牌后回调
    func provide(token: String) {
        accept(raw: token)
    }

    func cancel() {
        finish(.failure(AuthError.cancelled))
    }

    private func finish(_ result: Result<String, Error>) {
        guard let w = waiter else { return }
        waiter = nil
        timeoutWork?.cancel()
        timeoutWork = nil
        onLoginStateChange?(false)
        w(result)
    }

    // MARK: 令牌校验

    private func accept(raw: String) {
        guard waiter != nil else { return }
        guard let exp = Self.jwtExpiry(raw) else { return }
        let aud = Self.jwtAudience(raw) ?? ""
        guard aud.contains("outlook.office.com") || aud.contains("outlook.office365.com") else { return }
        guard exp > Date() else { return }
        cachedToken = (raw, exp)
        accountEmail = Self.jwtString(raw, "upn") ?? Self.jwtString(raw, "preferred_username")
            ?? Self.jwtString(raw, "unique_name")
        finish(.success(raw))
    }

    private static func jwtPayload(_ token: String) -> [String: Any]? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj
    }

    private static func jwtExpiry(_ token: String) -> Date? {
        guard let p = jwtPayload(token), let exp = p["exp"] as? Double else { return nil }
        return Date(timeIntervalSince1970: exp)
    }

    private static func jwtString(_ token: String, _ key: String) -> String? {
        jwtPayload(token)?[key] as? String
    }

    private static func jwtAudience(_ token: String) -> String? {
        guard let p = jwtPayload(token) else { return nil }
        if let a = p["aud"] as? String { return a }
        if let arr = p["aud"] as? [String] { return arr.joined(separator: " ") }
        return nil
    }

    // MARK: 注入脚本

    static let injectScript = """
(function(){
  if (window.__hkTokenHook) { return; }
  window.__hkTokenHook = true;
  function report(v){
    try {
      if (!v || typeof v !== 'string') { return; }
      var m = v.match(/Bearer\\s+([A-Za-z0-9\\-\\._]+)/);
      if (m && m[1].length > 200) { window.webkit.messageHandlers.hkToken.postMessage(m[1]); }
    } catch(e) {}
  }
  function grab(h){
    try {
      if (!h) { return; }
      if (typeof h.get === 'function') { report(h.get('authorization') || h.get('Authorization')); return; }
      if (Array.isArray(h)) { h.forEach(function(p){ if (p && String(p[0]).toLowerCase() === 'authorization') { report(p[1]); } }); return; }
      for (var k in h) { if (String(k).toLowerCase() === 'authorization') { report(h[k]); } }
    } catch(e) {}
  }
  var of = window.fetch;
  window.fetch = function(input, init){
    try {
      if (init && init.headers) { grab(init.headers); }
      else if (input && input.headers) { grab(input.headers); }
    } catch(e) {}
    return of.apply(this, arguments);
  };
  var ox = XMLHttpRequest.prototype.setRequestHeader;
  XMLHttpRequest.prototype.setRequestHeader = function(k, v){
    try { if (String(k).toLowerCase() === 'authorization') { report(v); } } catch(e) {}
    return ox.apply(this, arguments);
  };
})();
"""
}
