import SwiftUI
import WebKit

/// 内嵌登录页：完成 ADFS 登录后自动抓取令牌并关闭
struct WebLoginView: NSViewRepresentable {
    let auth: WebAuth
    var onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(auth: auth, onClose: onClose) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let ucc = WKUserContentController()
        ucc.add(context.coordinator, name: "hkToken")
        ucc.addUserScript(WKUserScript(source: WebAuth.injectScript,
                                       injectionTime: .atDocumentStart,
                                       forMainFrameOnly: false))
        config.userContentController = ucc
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = context.coordinator
        context.coordinator.webView = wv
        wv.load(URLRequest(url: URL(string: "https://outlook.office.com/mail/")!))
        return wv
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let auth: WebAuth
        let onClose: () -> Void
        weak var webView: WKWebView?

        init(auth: WebAuth, onClose: @escaping () -> Void) {
            self.auth = auth
            self.onClose = onClose
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "hkToken", let token = message.body as? String else { return }
            auth.provide(token: token)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // 促发一次列表加载，让 OWA 发起带令牌的请求
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self else { return }
                webView.evaluateJavaScript("""
                (function(){
                  try {
                    var items = document.querySelectorAll('[role="treeitem"]');
                    for (var i = 0; i < items.length; i++) {
                      var t = items[i].getAttribute('aria-label') || '';
                      if (t.indexOf('收件箱') >= 0 || /inbox/i.test(t)) { items[i].click(); return; }
                    }
                  } catch(e) {}
                })();
                """, completionHandler: nil)
                _ = self
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 7.0) { [weak self] in
                guard self != nil else { return }
                webView.evaluateJavaScript("""
                (function(){
                  try {
                    var r = document.querySelector('div[role="option"][data-convid]');
                    if (r) { r.click(); }
                  } catch(e) {}
                })();
                """, completionHandler: nil)
            }
        }
    }
}
