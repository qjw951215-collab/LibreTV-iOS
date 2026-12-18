import Foundation
import WebKit

// Read-only one-time migration. WebKit is never used to present the native UI.
@MainActor final class LegacyImporter: NSObject, WKNavigationDelegate {
    private var browser: WKWebView?
    private var continuation: CheckedContinuation<ImportedSources?, Never>?
    private var originalHost: String?
    private var timer: Task<Void,Never>?
    func read(server: URL) async -> ImportedSources? {
        originalHost = server.host?.lowercased()
        let jar = WKWebsiteDataStore.default().httpCookieStore
        let cookies = await withCheckedContinuation { (c: CheckedContinuation<[HTTPCookie],Never>) in
            jar.getAllCookies { c.resume(returning:$0) }
        }
        for cookie in cookies where cookie.name == "ltv_session" && cookie.domain.trimmingCharacters(in:CharacterSet(charactersIn:".")).lowercased() == originalHost {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame:.zero,configuration:config)
        browser = view; view.navigationDelegate = self
        return await withCheckedContinuation { c in
            continuation = c
            view.load(URLRequest(url:server))
            timer = Task { [weak self] in
                try? await Task.sleep(nanoseconds:8_000_000_000)
                guard !Task.isCancelled else { return }
                self?.finish(nil)
            }
        }
    }
    private func finish(_ value: ImportedSources?) {
        timer?.cancel(); timer = nil
        let c = continuation; continuation = nil
        browser?.stopLoading(); browser?.navigationDelegate = nil; browser = nil
        c?.resume(returning:value)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy)->Void) {
        let url = navigationAction.request.url
        if navigationAction.targetFrame?.isMainFrame == true && url?.host?.lowercased() != originalHost { decisionHandler(.cancel); finish(nil) }
        else { decisionHandler(.allow) }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView.url?.host?.lowercased() == originalHost else { finish(nil); return }
        let script = "(function(){try{let x=JSON.parse(localStorage.getItem('libretv-settings')||'null');return x && x.state ? JSON.stringify({customAPIs:x.state.customAPIs,selectedKeys:x.state.selectedKeys}) : null;}catch(e){return null;}})()"
        webView.evaluateJavaScript(script) { [weak self] result,_ in
            guard let text = result as? String, let data = text.data(using:.utf8) else { self?.finish(nil); return }
            self?.finish(try? JSONDecoder().decode(ImportedSources.self,from:data))
        }
    }
    func webView(_ webView: WKWebView,didFail navigation: WKNavigation!, withError error: Error) { finish(nil) }
    func webView(_ webView: WKWebView,didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(nil) }
}
