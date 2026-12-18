import Foundation
import SwiftUI

@MainActor final class AppModel: ObservableObject {
    @Published var address: String
    @Published var verified = false
    @Published var connecting = false
    @Published var message: String?
    @Published var book = SourceBook() {
        didSet {
            save(book,key:"native.sourceBook.v1")
            if oldValue.sources != book.sources {
                detailCache.removeAll()
                if searched || searchBusy {
                    searchTask?.cancel()
                    results = []
                    searchBusy = false
                    searched = false
                    searchError = nil
                    failures = 0
                }
            }
        }
    }
    var sources: [VODSource] { book.sources }
    @Published var syncing = Set<UUID>()
    @Published var favorites: [Movie] = [] { didSet { save(favorites,key:"native.favorites") } }
    @Published var history: [WatchRecord] = [] { didSet { save(history,key:"native.history") } }
    @Published var recommendations: [Trending] = []
    @Published var category: HotCategory = .movie
    @Published var trendingBusy = false
    @Published var trendingError: String?
    @Published var keyword = ""
    @Published var recentSearches: [String] = [] { didSet { save(recentSearches,key:"native.recentSearches") } }
    private var recommendationCache: [HotCategory:(Date,[Trending])] = [:]
    private var detailCache: [String:(Date,FilmDetail)] = [:]
    @Published var results: [Movie] = []
    @Published var failures = 0
    @Published var searchBusy = false
    @Published var searched = false
    @Published var searchError: String?
    private var searchTask: Task<Void,Never>?
    private var trendTask: Task<Void,Never>?
    private var legacy: LegacyImporter?
    private let defaults = UserDefaults.standard
    private let persistence = MediaPersistence()
    var server: URL? { ServerAddress.parse(address) }
    var client: APIClient? { server.map { APIClient(server:$0) } }
    var activeSources: [VODSource] { sources.filter { $0.active } }
    init() {
        address = UserDefaults.standard.string(forKey:"LibreTVServerAddress") ?? ""
        book = read(SourceBook.self,key:"native.sourceBook.v1") ??
            SourceBook(oldSources:read([VODSource].self,key:"native.vodSources") ?? [],
                       oldURLs:read([String].self,key:"native.subscriptions") ?? [])
        save(book,key:"native.sourceBook.v1")
        favorites = read([Movie].self,key:"native.favorites") ?? []
        history = read([WatchRecord].self,key:"native.history") ?? []
        recentSearches = read([String].self,key:"native.recentSearches") ?? []
    }
    private func save<T:Encodable>(_ value:T,key:String) { persistence.save(value,key:key) }
    private func read<T:Decodable>(_ type:T.Type,key:String)->T? { persistence.read(type,key:key) }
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
            searchTask?.cancel(); trendTask?.cancel()
            searchBusy=false; trendingBusy=false
            recommendationCache.removeAll(); detailCache.removeAll()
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
                book.merge(state.defaultSources ?? [],origin:.server)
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
            book.merge(status.defaultSources ?? [],origin:.server)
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
    func addSource(name: String,url: String,detail: String) {
        guard let u = URL(string:url.trimmingCharacters(in:.whitespacesAndNewlines)), let scheme = u.scheme?.lowercased(),
              ["http","https"].contains(scheme), u.host != nil else { message = "点播 API 地址无效"; return }
        book.merge([VODSource(name:name.isEmpty ? u.host ?? "自定义源" : name,url:u.absoluteString,detail:detail.isEmpty ? nil : detail,isAdult:false,enabled:true)],origin:.manual)
    }
    func importSubscription(_ raw:String) async {
        guard let id = book.add(raw) else { message = "请输入有效的 HTTP 或 HTTPS 订阅网址"; return }
        await refreshFeeds([id])
    }

    func refreshFeeds(_ ids:Set<UUID>) async {
        guard let api = client, syncing.isEmpty else { return }
        let jobs = book.feeds.filter { ids.contains($0.id) }
        syncing = Set(jobs.map(\.id))
        defer { syncing.removeAll() }
        await withTaskGroup(of:(UUID,SubscriptionReply?,String?).self) { group in
            var queue = jobs.makeIterator()
            var running = 0
            while !Task.isCancelled && verified && server == api.server {
                while running < 3, let feed = queue.next() {
                    running += 1
                    group.addTask {
                        do {
                            guard !SourceBook.canonical(feed.url).isEmpty else { return (feed.id,nil,"订阅地址无效") }
                            let data = try await api.request(SubscriptionReply.self,"source-list",query:[.init(name:"url",value:feed.url)])
                            return (feed.id,data,nil)
                        } catch ClientError.unauthorized { return (feed.id,nil,"请重新登录后再同步") }
                        catch is URLError { return (feed.id,nil,"网络连接失败，请重试") }
                        catch { return (feed.id,nil,"同步失败，请检查地址和订阅格式") }
                    }
                }
                guard let (id,data,error) = await group.next(), verified, server == api.server, !Task.isCancelled else { break }
                running -= 1
                syncing.remove(id)
                guard let i = book.feeds.firstIndex(where:{ $0.id == id }) else { continue }
                if let data { book.sync(id,data) }
                else { book.feeds[i].error = error }
            }
            group.cancelAll()
        }
    }

    func loadTrending(_ selection: HotCategory,force:Bool = false) {
        category = selection
        trendTask?.cancel()
        guard let api = client else { return }
        trendingError=nil
        if !force, let cached=recommendationCache[selection],Date().timeIntervalSince(cached.0)<300 {
            recommendations=cached.1;trendingBusy=false;return
        }
        recommendations=recommendationCache[selection]?.1 ?? (force ? recommendations:[])
        trendingBusy = true
        trendTask = Task {
            do {
                let value = try await api.request(TrendingReply.self,"hot-list",query:[.init(name:"id",value:selection.rawValue)])
                guard !Task.isCancelled, category == selection else { return }
                recommendationCache[selection]=(Date(),value.items)
                recommendations = value.items
            } catch {
                guard !Task.isCancelled else { return }
                trendingError = error.localizedDescription
                if let e = error as? ClientError, case .unauthorized = e { verified = false }
            }
            if !Task.isCancelled { trendingBusy = false }
        }
    }
    func search(_ value: String) {
        let query = value.trimmingCharacters(in:.whitespacesAndNewlines)
        keyword = query
        if query.isEmpty {
            searchTask?.cancel();results=[];searchBusy=false;searched=false;searchError=nil;failures=0
            return
        }
        guard let api = client else { return }
        recentSearches.removeAll{$0.caseInsensitiveCompare(query) == .orderedSame}
        recentSearches.insert(query,at:0)
        recentSearches=Array(recentSearches.prefix(12))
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
        let cacheKey=api.server.absoluteString+"|"+movie.id
        if let value=detailCache[cacheKey], Date().timeIntervalSince(value.0)<120 { return value.1 }
        let source = sources.first{$0.url == movie.sourceUrl} ?? sources.first{$0.key == movie.sourceKey}
        guard let resolved = source ?? movie.sourceUrl.map({ VODSource(key:movie.sourceKey,name:movie.sourceName,url:$0) }),
              let raw = String(data:try JSONEncoder().encode(resolved),encoding:.utf8) else { throw ClientError.message("该影片的数据源已移除") }
        let detail=try await api.request(FilmDetail.self,"detail",query:[.init(name:"id",value:movie.vodId),.init(name:"source",value:raw)])
        if server==api.server {
            if detailCache.count>=40 { detailCache.removeAll() }
            detailCache[cacheKey]=(Date(),detail)
        }
        return detail
    }
    func favorite(_ movie: Movie) {
        if favorites.contains(where:{$0.id == movie.id}) { favorites.removeAll{$0.id == movie.id} }
        else { favorites.insert(movie,at:0) }
    }
    func record(_ movie: Movie,episode: Int,position: Double? = nil,duration: Double? = nil) {
        let prior=history.first{$0.id==movie.id && $0.episode==episode}
        let value=WatchRecord(movie:movie,episode:episode,position:position ?? prior?.position,duration:duration ?? prior?.duration)
        history.removeAll{$0.id==movie.id};history.insert(value,at:0)
        if history.count>80 { history.removeLast(history.count-80) }
    }
    func resumeTime(_ movie:Movie,episode:Int)->Double {
        history.first{$0.id==movie.id && $0.episode==episode}?.resumeTime ?? 0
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
            book.merge(copied,origin:.legacy)
            if !automatic { message = "已读取旧版 \(copied.count) 个点播源" }
        } else if !automatic { message = "未找到可迁移的旧版数据，请重新导入订阅" }
        legacy = nil
    }
}
