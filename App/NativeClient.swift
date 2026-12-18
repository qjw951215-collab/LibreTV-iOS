import Foundation
import SwiftUI

enum ClientError: LocalizedError {
    case message(String)
    case unauthorized
    var errorDescription: String? {
        switch self { case .message(let text): return text; case .unauthorized: return "请先登录服务器" }
    }
}
struct APIClient {
    let server: URL
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 60
        config.httpCookieStorage = .shared
        config.httpShouldSetCookies = true
        return URLSession(configuration: config)
    }()
    func url(_ path: String, query: [URLQueryItem] = []) -> URL? {
        let endpoint = server.appendingPathComponent("api").appendingPathComponent(path)
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        if !query.isEmpty { components?.queryItems = query }
        return components?.url
    }
    func request<T: Decodable>(_ type: T.Type, _ path: String, method: String = "GET",
                               query: [URLQueryItem] = [], body: Data? = nil) async throws -> T {
        guard let url = url(path, query: query) else { throw ClientError.message("服务器地址无效") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await Self.session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw ClientError.message("无效的服务器响应") }
        if !(200..<300).contains(http.statusCode) {
            let message = (try? JSONDecoder().decode(ErrorReply.self, from: data))?.error
            if http.statusCode == 401 && path != "auth" { throw ClientError.unauthorized }
            throw ClientError.message(message ?? "服务器返回 HTTP \(http.statusCode)")
        }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw ClientError.message("服务器响应格式异常，请稍后重试") }
    }
    @MainActor
    func streamSearch(_ body:Data,onEvent:@MainActor (SearchStreamReply)->Void) async throws {
        guard let url=url("search",query:[.init(name:"stream",value:"1")]) else { throw ClientError.message("服务器地址无效") }
        var req=URLRequest(url:url)
        req.httpMethod="POST"
        req.httpBody=body
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        req.setValue("application/x-ndjson, application/json",forHTTPHeaderField:"Accept")
        let (bytes,response)=try await Self.session.bytes(for:req)
        guard let http=response as? HTTPURLResponse else { throw ClientError.message("服务器响应无效") }
        if http.statusCode==401 { throw ClientError.unauthorized }
        guard (200..<300).contains(http.statusCode) else { throw ClientError.message("搜索服务暂不可用") }
        var gotFinal=false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard !line.isEmpty,let data=line.data(using:.utf8) else { continue }
            if let value=try? JSONDecoder().decode(SearchStreamReply.self,from:data) {
                onEvent(value); if value.type=="done" { gotFinal=true;break }
            } else if let value=try? JSONDecoder().decode(SearchReply.self,from:data) {
                onEvent(SearchStreamReply(type:"done",list:value.list,failures:value.failures,ok:nil));gotFinal=true;break
            }
        }
        if !gotFinal { throw ClientError.message("搜索连接中断，请稍后重试") }
    }
    func imageURL(_ text: String?) -> URL? {
        guard let text = text, !text.isEmpty, let link = URL(string:text),
              let scheme = link.scheme?.lowercased(), ["http","https"].contains(scheme) else { return nil }
        return url("proxy", query: [.init(name:"url", value:text)])
    }
    func playURL(_ text: String, proxy: Bool) -> URL? {
        guard let link = URL(string:text), let scheme = link.scheme?.lowercased(), ["http","https"].contains(scheme) else { return nil }
        return proxy || scheme == "http" ? url("proxy", query:[.init(name:"url",value:text)]) : link
    }
}
@MainActor final class AppModel: ObservableObject {
    @Published var address: String
    @Published var verified = false
    @Published var connecting = false
    @Published var message: String?
    @Published var sources: [VODSource] = [] { didSet { save(sources, key:"native.vodSources") } }
    @Published var subscriptions: [String] = [] { didSet { save(subscriptions, key:"native.subscriptions") } }
    @Published var favorites: [Movie] = [] { didSet { save(favorites,key:"native.favorites") } }
    @Published var history: [WatchRecord] = [] { didSet { save(history,key:"native.history") } }
    @Published var recommendations: [Trending] = []
    @Published var category: HotCategory = .movie
    @Published var trendingBusy = false
    @Published var trendingError: String?
    @Published var keyword = ""
    @Published var results: [Movie] = []
    @Published var failures = 0
    @Published var searchBusy = false
    @Published var searched = false
    @Published var searchError: String?
    private var searchTask: Task<Void,Never>?
    private var trendTask: Task<Void,Never>?
    private var legacy: LegacyImporter?
    private let defaults = UserDefaults.standard
    var server: URL? { ServerAddress.parse(address) }
    var client: APIClient? { server.map { APIClient(server:$0) } }
    var activeSources: [VODSource] { sources.filter { $0.active } }
    init() {
        address = UserDefaults.standard.string(forKey:"LibreTVServerAddress") ?? ""
        sources = read([VODSource].self,key:"native.vodSources") ?? []
        subscriptions = read([String].self,key:"native.subscriptions") ?? []
        favorites = read([Movie].self,key:"native.favorites") ?? []
        history = read([WatchRecord].self,key:"native.history") ?? []
    }
    private func save<T: Encodable>(_ value: T,key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data,forKey:key) }
    }
    private func read<T: Decodable>(_ type: T.Type,key: String) -> T? {
        guard let data = defaults.data(forKey:key) else { return nil }
        return try? JSONDecoder().decode(type,from:data)
    }
    func startup() async {
        guard let server = server else { return }
        if !defaults.bool(forKey:"native.didTryLegacy") {
            defaults.set(true, forKey:"native.didTryLegacy")
            await migrate(server:server,automatic:true)
        }
        await connect()
    }
    func setServer(_ value: String) {
        guard let url = ServerAddress.parse(value) else { message = "请输入有效 HTTPS 地址"; return }
        if server != url {
            verified = false
            recommendations = []
            results = []
            searched = false
        }
        address = url.absoluteString
        defaults.set(address,forKey:"LibreTVServerAddress")
    }
    func connect() async {
        guard let api = client else { return }
        connecting = true; message = nil
        defer { connecting = false }
        do {
            let state = try await api.request(StatusReply.self,"status")
            verified = state.verified
            if !state.passwordRequired { message = "服务器未设置访问密码" }
            if verified {
                merge(state.defaultSources ?? [])
                loadTrending(category)
            }
        } catch { report(error) }
    }
    func login(password: String) async {
        guard let api = client else { return }
        connecting = true; message = nil
        defer { connecting = false }
        do {
            _ = try await api.request(AuthReply.self,"auth",method:"POST",body:JSONEncoder().encode(PasswordBody(password:password)))
            let status = try await api.request(StatusReply.self,"status")
            verified = status.verified
            guard verified else { message = "登录没有完成，请重试"; return }
            merge(status.defaultSources ?? [])
            loadTrending(category)
        } catch { report(error) }
    }
    func logout() async {
        if let api = client { _ = try? await api.request(AuthReply.self,"auth",method:"DELETE") }
        verified = false
    }
    private func report(_ error: Error) {
        if let e = error as? ClientError, case .unauthorized = e { verified = false }
        if !(error is CancellationError) { message = error.localizedDescription }
    }
    func merge(_ incoming: [VODSource]) {
        var seen = Set(sources.map { $0.url })
        let new = incoming.map { $0.normalized() }.filter { !$0.url.isEmpty && seen.insert($0.url).inserted }
        sources += new
    }
    func addSource(name: String,url: String,detail: String) {
        guard let u = URL(string:url.trimmingCharacters(in:.whitespacesAndNewlines)), let scheme = u.scheme?.lowercased(),
              ["http","https"].contains(scheme), u.host != nil else { message = "点播 API 地址无效"; return }
        merge([VODSource(name:name.isEmpty ? u.host ?? "自定义源" : name,url:u.absoluteString,detail:detail.isEmpty ? nil : detail,isAdult:false,enabled:true)])
    }
    func toggle(_ item: VODSource) {
        if let i = sources.firstIndex(where:{$0.id == item.id}) { sources[i].enabled = !item.active }
    }
    func remove(_ item: VODSource) { sources.removeAll{$0.id == item.id} }
    func importSubscription(_ raw: String) async {
        guard let api = client, let value = URL(string:raw.trimmingCharacters(in:.whitespacesAndNewlines)),
              ["http","https"].contains(value.scheme?.lowercased() ?? ""), value.host != nil else { message = "订阅地址无效"; return }
        connecting = true; message = nil
        defer { connecting = false }
        do {
            let list = try await api.request(SubscriptionReply.self,"source-list",query:[.init(name:"url",value:value.absoluteString)])
            let before = sources.count
            merge(list.sources)
            if !subscriptions.contains(value.absoluteString) { subscriptions.append(value.absoluteString) }
            message = "已导入 \(sources.count-before) 个新点播源（已有源自动去重）"
        } catch { report(error) }
    }
    func loadTrending(_ selection: HotCategory) {
        category = selection
        trendTask?.cancel()
        guard let api = client else { return }
        trendingBusy = true; trendingError = nil
        trendTask = Task {
            do {
                let value = try await api.request(TrendingReply.self,"hot-list",query:[.init(name:"id",value:selection.rawValue)])
                guard !Task.isCancelled, category == selection else { return }
                recommendations = value.items
            } catch {
                guard !Task.isCancelled else { return }
                recommendations = []; trendingError = error.localizedDescription
                if let e = error as? ClientError, case .unauthorized = e { verified = false }
            }
            if !Task.isCancelled { trendingBusy = false }
        }
    }
    func search(_ value: String) {
        let query = value.trimmingCharacters(in:.whitespacesAndNewlines)
        keyword = query
        guard !query.isEmpty, let api = client else { return }
        searchTask?.cancel()
        results=[];searchError=nil;failures=0;searched=true
        let active=Array(activeSources.prefix(50))
        guard !active.isEmpty else { searchBusy=false;searchError="请先在设置中添加点播源";return }
        searchBusy=true
        searchTask=Task {
            var seen=Set<String>()
            do {
                let data=try JSONEncoder().encode(SearchBody(wd:query,sources:active))
                try await api.streamSearch(data) { event in
                    guard !Task.isCancelled else { return }
                    if event.type=="done" {
                        results=(event.list ?? []).filter{$0.isAdult != true}
                        failures=event.failures?.count ?? 0
                    } else if event.type=="source" {
                        let new=(event.list ?? []).filter{$0.isAdult != true && seen.insert($0.id).inserted}
                        results.append(contentsOf:new)
                        if event.ok == false { failures += 1 }
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                if let e=error as? ClientError,case .unauthorized=e { verified=false }
                else if results.isEmpty {
                    // Older servers or gateways may buffer/interrupt NDJSON.
                    // Fall back once, only if no useful result was received.
                    do {
                        let data=try JSONEncoder().encode(SearchBody(wd:query,sources:active))
                        let reply=try await api.request(SearchReply.self,"search",method:"POST",body:data)
                        guard !Task.isCancelled else { return }
                        results=reply.list.filter{$0.isAdult != true}; failures=reply.failures.count
                    } catch {
                        guard !Task.isCancelled else { return }
                        if let e=error as? ClientError,case .unauthorized=e { verified=false }
                        else { searchError="搜索暂时不可用，请稍后重试" }
                    }
                } else { failures=max(failures,1) }
            }
            if !Task.isCancelled { searchBusy=false }
        }
    }
    func detail(_ movie: Movie) async throws -> FilmDetail {
        guard let api = client else { throw ClientError.message("未设置服务器") }
        let source = sources.first{$0.key == movie.sourceKey || $0.url == movie.sourceUrl}
        guard let resolved = source ?? movie.sourceUrl.map({ VODSource(key:movie.sourceKey,name:movie.sourceName,url:$0) }),
              let raw = String(data:try JSONEncoder().encode(resolved),encoding:.utf8) else { throw ClientError.message("该影片的数据源已移除") }
        return try await api.request(FilmDetail.self,"detail",query:[.init(name:"id",value:movie.vodId),.init(name:"source",value:raw)])
    }
    func favorite(_ movie: Movie) {
        if favorites.contains(where:{$0.id == movie.id}) { favorites.removeAll{$0.id == movie.id} }
        else { favorites.insert(movie,at:0) }
    }
    func record(_ movie: Movie,episode: Int) {
        history.removeAll{$0.id == movie.id}; history.insert(WatchRecord(movie:movie,episode:episode),at:0)
        if history.count > 80 { history.removeLast(history.count-80) }
    }
    func migrate(server: URL,automatic: Bool = false) async {
        let importer = LegacyImporter()
        legacy = importer
        if let old = await importer.read(server:server) {
            let selected = Set(old.selectedKeys ?? [])
            let copied = (old.customAPIs ?? []).map { original -> VODSource in
                var item = original
                if old.selectedKeys != nil { item.enabled = selected.contains(item.key ?? "") }
                return item
            }
            merge(copied)
            if !automatic { message = "已读取旧版 \(copied.count) 个点播源" }
        } else if !automatic { message = "未找到可迁移的旧版数据，请重新导入订阅" }
        legacy = nil
    }
}
