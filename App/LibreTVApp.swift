import SwiftUI
import WebKit

@main
struct LibreTVApp: App {
    var body: some Scene {
        WindowGroup {
            MainView()
                .preferredColorScheme(.dark)
        }
    }
}

final class Browser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    @Published var loading = false
    @Published var canGoBack = false
    @Published var errorMessage: String?
    @Published var address: String
    @Published var entryURL: URL?
    private let storageKey = "LibreTVServerAddress"

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: config)
        let saved = UserDefaults.standard.string(forKey: "LibreTVServerAddress") ?? ""
        address = saved
        entryURL = ServerAddress.parse(saved)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = false
        if let url = entryURL { open(url) }
    }

    func save(_ url: URL) {
        address = url.absoluteString
        entryURL = url
        UserDefaults.standard.set(address, forKey: storageKey)
        open(url)
    }

    func open(_ url: URL) {
        errorMessage = nil
        webView.load(URLRequest(url: url))
    }

    func home() {
        if let url = entryURL { open(url) }
    }

    func reload() {
        errorMessage = nil
        if webView.url != nil { webView.reload() } else { home() }
    }

    private func syncNavigation() {
        canGoBack = webView.canGoBack
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true
        errorMessage = nil
        syncNavigation()
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        syncNavigation()
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        show(error)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        show(error)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loading = false
        errorMessage = "网页进程已结束，请重新加载。"
    }
    private func show(_ error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        loading = false
        errorMessage = error.localizedDescription
        syncNavigation()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let scheme = action.request.url?.scheme?.lowercased()
        if scheme == "https" || scheme == "about" || scheme == "blob" || scheme == "data" {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
            if action.targetFrame?.isMainFrame != false {
                loading = false
                errorMessage = "客户端只允许安全的 HTTPS 页面。"
            }
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, action.request.url?.scheme?.lowercased() == "https" {
            webView.load(action.request)
        }
        return nil
    }
}

struct WebContent: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct MainView: View {
    @StateObject private var browser = Browser()
    @State private var showSettings = false
    @State private var hideToolbar = false

    var body: some View {
        VStack(spacing: 0) {
            if browser.entryURL != nil {
                if !hideToolbar { toolbar }
                if browser.loading { ProgressView().progressViewStyle(.linear) }
                if let error = browser.errorMessage {
                    HStack(spacing: 12) {
                        Text(error).font(.footnote).foregroundStyle(.orange)
                        Spacer()
                        Button("重试") { browser.reload() }
                    }
                    .padding(12)
                }
                WebContent(webView: browser.webView)
                    .overlay(alignment: .topTrailing) {
                        if hideToolbar {
                            Button { hideToolbar = false } label: {
                                Image(systemName: "chevron.down.circle.fill")
                                    .font(.title2).padding(12)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                            .padding(8)
                            .accessibilityLabel("显示工具栏")
                        }
                    }
            } else {
                Spacer()
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 66)).foregroundStyle(.cyan)
                Text("LibreTV").font(.largeTitle.bold()).padding(.top, 8)
                Text("连接你自己的 LibreTV 服务").foregroundStyle(.secondary)
                    .padding(.bottom, 16)
                Button("配置服务器") { showSettings = true }
                    .buttonStyle(.borderedProminent)
                Spacer()
            }
        }
        .background(Color.black)
        .sheet(isPresented: $showSettings) {
            AddressSettings(initial: browser.address, onSave: { browser.save($0) })
        }
    }

    private var toolbar: some View {
        HStack(spacing: 20) {
            Button { browser.webView.goBack() } label: { Image(systemName: "chevron.left") }
                .disabled(!browser.canGoBack).accessibilityLabel("返回")
            Button { browser.home() } label: { Image(systemName: "house") }
                .accessibilityLabel("首页")
            Spacer(minLength: 4)
            Text("LibreTV").font(.headline)
            Spacer(minLength: 4)
            Button { browser.reload() } label: { Image(systemName: "arrow.clockwise") }
                .accessibilityLabel("刷新")
            Button { hideToolbar = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                .accessibilityLabel("隐藏工具栏")
            Button { showSettings = true } label: { Image(systemName: "gearshape") }
                .accessibilityLabel("设置")
        }
        .font(.system(size: 18, weight: .medium))
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(.bar)
    }
}

struct AddressSettings: View {
    @Environment(\.dismiss) private var dismiss
    @State private var input: String
    let onSave: (URL) -> Void

    init(initial: String, onSave: @escaping (URL) -> Void) {
        _input = State(initialValue: initial)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://libretv.example.com", text: $input)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("服务器网址")
                } footer: {
                    Text("请填写 HTTPS 实例地址，可包含路径。不要填写账号、密码或令牌。")
                }
                Section {
                    Button("保存并连接") {
                        if let url = ServerAddress.parse(input) {
                            onSave(url)
                            dismiss()
                        }
                    }
                    .disabled(ServerAddress.parse(input) == nil)
                }
            }
            .navigationTitle("设置")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
}
