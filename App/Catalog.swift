import SwiftUI

private struct Batch: Equatable {
    let api: URL?
    let sources: [VODSource]
    let selected: String
    let category: String?
    let round: Int
    let retry: Bool
    let refresh: Int
    var genre: String? = nil
    var typeIDs: [String:String] = [:]
    var targets: [VODSource] { sources.filter { selected.isEmpty || selected == $0.id } }

    func fetch(_ source:VODSource, page:Int, action:String) async -> Response {
        guard let api else { return .failure("未连接服务器") }
        for mode in action == "detail" ? ["detail","videolist"] : ["videolist"] {
            do {
                try Task.checkCancellation()
                let target = try CatalogPage.endpoint(source,action:mode,page:page,category:typeIDs[source.id] ?? category)
                let result = try await APIClient(server:api).request(CatalogPage.self,"proxy",query:[.init(name:"url",value:target)])
                return .success(result,mode)
            } catch ClientError.unauthorized { return .failure("请重新登录") }
            catch is URLError { return .failure("网络请求失败") }
            catch { continue }
        }
        return .failure("接口不可用或不支持片库")
    }
}

private enum Response {
    case success(CatalogPage,String)
    case failure(String)
}

@MainActor private final class Shelf: ObservableObject {
    @Published var movies = [Movie]()
    @Published var errors = [String:String]()
    @Published var busy = false
    @Published var completed = 0
    @Published var more = false
    @Published var types = [String:String]()
    @Published var genres = [String:[String:String]]()
    @Published var cachedSources = Set<String>()
    private var cursors = [String:CatalogCursor]()
    private var current: Batch?
    private var pending = Set<String>()
    private var replaceInitial = Set<String>()
    private var token = UUID()

    func load(_ batch:Batch) async {
        guard !Task.isCancelled else { return }
        let run = UUID()
        token = run
        if current != batch {
            let reset = batch.round == 0 || current?.sources != batch.sources || current?.api != batch.api ||
                current?.genre != batch.genre || current?.typeIDs != batch.typeIDs || current?.category != batch.category || current?.selected != batch.selected
            if reset {
                let keepTypes = current?.selected == batch.selected && current?.sources == batch.sources && current?.api == batch.api
                current = nil
                pending = []
                if !keepTypes { types = [:] }
                genres = [:]
                more = false
                movies = []
                cursors = [:]
                errors = [:]
                cachedSources = []
                replaceInitial = Set(batch.targets.map(\.id))
                completed = 0
                busy = !batch.targets.isEmpty
                if let api = batch.api {
                    for source in batch.targets {
                        let key = cacheKey(api, source, batch)
                        guard let snapshot = await CatalogDiskCache.shared.read(key) else { continue }
                        guard !Task.isCancelled, token == run else { return }
                        let id = source.id
                        cachedSources.insert(id)
                        install(snapshot.movies, cursor: snapshot.cursor, source: source, batch: batch)
                        if batch.refresh == 0 && snapshot.fresh {
                            cursors[id] = snapshot.cursor
                            replaceInitial.remove(id)
                        }
                    }
                }
                guard !Task.isCancelled, token == run else { return }
            }
            current = batch
            pending = Set(batch.targets.filter {
                if batch.retry { return errors[$0.id] != nil }
                if reset { return replaceInitial.contains($0.id) }
                return errors[$0.id] == nil && cursors[$0.id]?.finished != true
            }.map(\.id))
            completed = reset ? batch.targets.count - pending.count : 0
        }
        let jobs = batch.targets.filter { pending.contains($0.id) }
        guard !jobs.isEmpty else {
            more = cursors.contains { !$0.value.finished && errors[$0.key] == nil }
            busy = false; return
        }
        busy = true
        defer { if token == run { busy = false } }
        await withTaskGroup(of:(VODSource,Response).self) { group in
            var queue = jobs.makeIterator()
            var running = 0
            while !Task.isCancelled && token == run {
                while running < 4, let source = queue.next() {
                    let cursor = cursors[source.id] ?? CatalogCursor()
                    let page = cursor.next, mode = cursor.action
                    group.addTask { (source, await batch.fetch(source,page:page,action:mode)) }
                    running += 1
                }
                guard let (source,result) = await group.next(), !Task.isCancelled, token == run else {
                    group.cancelAll()
                    break
                }
                running -= 1
                let id = source.id
                pending.remove(id)
                completed += 1
                switch result {
                case .failure(let reason): errors[id] = reason
                case .success(let data,let mode):
                    do {
                        var cursor = cursors.removeValue(forKey:id) ?? CatalogCursor()
                        defer { cursors[id] = cursor }
                        let items = try cursor.consume(data,source:source,category:batch.typeIDs[id] ?? batch.category)
                        cursor.action = mode
                        errors[id] = nil
                        if replaceInitial.remove(id) != nil {
                            movies.removeAll { $0.sourceUrl == source.url }
                            cachedSources.remove(id)
                            // Remove this source from obsolete category mappings.
                            for name in Array(genres.keys) {
                                genres[name]?[id] = nil
                                if genres[name]?.isEmpty == true { genres[name] = nil }
                            }
                        }
                        install(items, cursor: cursor, source: source, batch: batch)
                        if data.page == 1 || (data.page == nil && cursor.next == 2), let api = batch.api {
                            let key = cacheKey(api, source, batch)
                            let snapshot = CatalogSnapshot(saved: Date(), movies: items, cursor: cursor)
                            Task { await CatalogDiskCache.shared.write(snapshot, key: key) }
                        }
                    } catch { errors[id] = "返回页码异常" }
                }
            }
        }
        if token == run {
            more = cursors.contains { !$0.value.finished && errors[$0.key] == nil }
        }
    }

    private func cacheKey(_ api: URL, _ source: VODSource, _ batch: Batch) -> String {
        CatalogDiskCache.key(server: api, source: source, category: batch.typeIDs[source.id] ?? batch.category, genre: batch.genre)
    }

    private func install(_ items: [Movie], cursor: CatalogCursor, source: VODSource, batch: Batch) {
        if !batch.selected.isEmpty {
            types.merge(cursor.categories.filter { CatalogPage.allowed($0.value) }) { _, new in new }
        }
        if batch.genre == nil && batch.selected.isEmpty {
            var updated = genres
            for (key, name) in cursor.categories where CatalogPage.allowed(name) {
                updated[name, default: [:]][source.id] = key
            }
            genres = updated
        }
        if let genre = batch.genre, batch.typeIDs[source.id] == nil {
            movies.append(contentsOf: items.filter { $0.typeName == genre })
        } else {
            movies.append(contentsOf: items)
        }
    }
}

struct CatalogScreen: View {
    var genre: String? = nil
    var typeIDs: [String:String] = [:]
    @EnvironmentObject var model: AppModel
    @StateObject private var shelf = Shelf()
    @State private var selected = ""
    @State private var category: String?
    @State private var round = 0
    @State private var refresh = 0
    @State private var retry = false

    private func reset() { round = 0; retry = false }
    var body: some View {
        let sources = model.activeSources
        let batch = Batch(api:model.server,sources:sources,selected:selected,category:category,round:round,retry:retry,refresh:refresh,genre:genre,typeIDs:typeIDs)
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack {
                    Menu {
                        Button("全部片源") { selected = ""; category = nil; reset() }
                        ForEach(sources) { source in
                            Button(source.name) { selected = source.id; category = nil; reset() }
                        }
                    } label: {
                        Label(sources.first { $0.id == selected }?.name ?? "全部片源 · \(sources.count)",systemImage:"slider.horizontal.3")
                            .lineLimit(1)
                    }
                    Spacer()
                    if !selected.isEmpty && genre == nil {
                        Menu {
                            Button("全部分类") { category = nil; reset() }
                            ForEach(shelf.types.keys.sorted(),id:\.self) { key in
                                Button(shelf.types[key] ?? key) { category = key; reset() }
                            }
                        } label: {
                            Label(shelf.types[category ?? ""] ?? "全部分类",systemImage:"chevron.down")
                        }.disabled(shelf.types.isEmpty)
                    }
                }.buttonStyle(.bordered).font(.subheadline.bold())
                if sources.isEmpty {
                    Label("请在设置中启用点播源",systemImage:"antenna.radiowaves.left.and.right")
                } else {
                    HStack {
                        if shelf.busy { ProgressView().controlSize(.small) }
                        Text("已加载 \(shelf.movies.count) 部 · 本轮已就绪 \(shelf.completed) 个源")
                        if !shelf.cachedSources.isEmpty {
                            Text("缓存 \(shelf.cachedSources.count) 源")
                        }
                        Spacer()
                        Button("刷新") { reset(); refresh += 1 }
                    }.font(.caption).foregroundStyle(.secondary)
                    if !shelf.errors.isEmpty {
                        DisclosureGroup("未加载 \(shelf.errors.count) 个源") {
                            ForEach(batch.targets.filter { shelf.errors[$0.id] != nil }) { source in
                                Text(source.name + " · " + (shelf.errors[source.id] ?? "")).font(.caption)
                            }
                            Button("重试失败源") { retry = true; round += 1 }.disabled(shelf.busy)
                        }.font(.subheadline)
                    }
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:102,maximum:175),spacing:12)],spacing:18) {
                        ForEach(shelf.movies) { movie in
                            NavigationLink { DetailScreen(movie:movie) } label: {
                                VStack(alignment:.leading,spacing:4) {
                                    Poster(url:model.client?.imageURL(movie.pic),title:movie.name,rating:movie.score)
                                    Text([movie.year,movie.sourceName].compactMap { $0 }.joined(separator:" · ")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                    if !shelf.busy {
                        if shelf.more {
                            Button { retry = false; round += 1 } label: {
                                Text("加载下一页").frame(maxWidth:.infinity)
                            }.buttonStyle(.bordered)
                        } else {
                            Text(shelf.movies.isEmpty ? "暂无可浏览的影片" : "已显示可用片源的全部结果")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }.padding()
        }
        .navigationTitle(genre ?? "片库")
        .task(id:batch) { await shelf.load(batch) }
        .onChange(of:sources) { _ in selected = ""; category = nil; reset() }
    }
}

struct MediaHome: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var shelf = Shelf()
    let refresh: Int
    let openCatalog: () -> Void

    private func art(_ movie:Movie?,width:CGFloat,height:CGFloat) -> some View {
        CachedRemoteImage(url:model.client?.imageURL(movie?.pic)) { phase in
            if let image = phase.image { image.resizable().scaledToFill() }
            else {
                LinearGradient(colors:[Color.indigo.opacity(0.65),Color.teal.opacity(0.6)],startPoint:.topLeading,endPoint:.bottomTrailing)
                    .overlay { Image(systemName:"film").font(.title2) }
            }
        }.frame(width:width,height:height).clipped()
    }

    private func clock(_ value:Double) -> String {
        let seconds = Int(max(0,min(999999,value)))
        return String(format:"%d:%02d",seconds/60,seconds%60)
    }

    private func resume(_ record:WatchRecord) -> some View {
        NavigationLink { DetailScreen(movie:record.movie,initialEpisode:record.episode) } label: {
            VStack(alignment:.leading,spacing:7) {
                art(record.movie,width:222,height:126)
                    .overlay(LinearGradient(colors:[.black.opacity(0.45),.clear,.black.opacity(0.9)],startPoint:.top,endPoint:.bottom))
                    .overlay(alignment:.topLeading) {
                        Label(record.movie.sourceName,systemImage:"play.circle.fill")
                            .font(.caption2.bold()).lineLimit(1).padding(9)
                    }
                    .overlay(alignment:.bottom) {
                        VStack(spacing:6) {
                            HStack {
                                Text("第\(record.episode+1)集")
                                Spacer()
                                Text(clock(record.resumeTime) + (record.duration.map { " / " + clock($0) } ?? ""))
                            }.font(.caption.monospacedDigit()).padding(.horizontal,10)
                            ProgressView(value:record.progress).tint(.cyan)
                        }
                    }.clipShape(RoundedRectangle(cornerRadius:15))
                Text(record.movie.name).font(.subheadline.bold()).lineLimit(1)
            }.frame(width:222)
        }.buttonStyle(.plain)
    }

    private func tile(_ name:String,_ films:[Movie]) -> some View {
        HStack(spacing:0) {
            Text(name).font(.headline).lineLimit(2).minimumScaleFactor(0.75)
            Spacer(minLength:4)
            ZStack {
                ForEach(Array(films.prefix(3).enumerated()),id:\.offset) { index,movie in
                    art(movie,width:48,height:72).clipShape(RoundedRectangle(cornerRadius:6))
                        .shadow(radius:5).rotationEffect(.degrees(Double(index)*9-8))
                        .offset(x:CGFloat(index)*13-13,y:CGFloat(index)*3)
                }
                if films.isEmpty { Image(systemName:"film.stack.fill").font(.title) }
            }.frame(width:70)
        }.padding(.horizontal,13).frame(width:175,height:99)
        .background(LinearGradient(colors:[.indigo.opacity(0.5),.teal.opacity(0.25)],startPoint:.topLeading,endPoint:.bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius:16))
        .overlay { RoundedRectangle(cornerRadius:16).stroke(.white.opacity(0.12)) }
    }

    private func rail(_ name:String,_ films:[Movie]) -> some View {
        VStack(alignment:.leading,spacing:12) {
            NavigationLink { CatalogScreen(genre:name,typeIDs:shelf.genres[name] ?? [:]) } label: {
                HStack {
                    Text(name).font(.title3.bold())
                    Spacer()
                    Text("已加载 \(films.count)").font(.caption).foregroundStyle(.secondary)
                    Image(systemName:"chevron.right").font(.caption.bold())
                }
            }.buttonStyle(.plain)
            ScrollView(.horizontal,showsIndicators:false) {
                LazyHStack(alignment:.top,spacing:12) {
                    ForEach(Array(films.prefix(16))) { movie in
                        NavigationLink { DetailScreen(movie:movie) } label: {
                            VStack(alignment:.leading,spacing:5) {
                                Poster(url:model.client?.imageURL(movie.pic),title:movie.name,rating:movie.score)
                                if let year = movie.year { Text(year).font(.caption).foregroundStyle(.secondary) }
                            }.frame(width:116)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    var body: some View {
        let batch = Batch(api:model.server,sources:model.activeSources,selected:"",category:nil,round:0,retry:false,refresh:refresh)
        let groups = Dictionary(grouping:shelf.movies.filter { !($0.typeName ?? "").isEmpty },by:{ $0.typeName ?? "" })
        let names = Set(groups.keys).union(shelf.genres.keys).sorted()
        LazyVStack(alignment:.leading,spacing:18) {
            if !model.history.isEmpty {
                NavigationLink { LibraryScreen() } label: {
                    Label("继续观看",systemImage:"play.fill").font(.title3.bold())
                }.buttonStyle(.plain)
                ScrollView(.horizontal,showsIndicators:false) {
                    LazyHStack(spacing:12) { ForEach(model.history) { record in resume(record) } }
                }
            }
            HStack {
                Text("我的媒体").font(.title3.bold())
                if shelf.busy { ProgressView().controlSize(.small) }
                if !shelf.cachedSources.isEmpty {
                    Text("已缓存").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Button("全部片源",action:openCatalog).font(.subheadline)
            }
            ScrollView(.horizontal,showsIndicators:false) {
                LazyHStack(spacing:12) {
                    Button { openCatalog() } label: { tile("全部影片",shelf.movies) }.buttonStyle(.plain)
                    ForEach(names,id:\.self) { name in
                        NavigationLink { CatalogScreen(genre:name,typeIDs:shelf.genres[name] ?? [:]) } label: {
                            tile(name,groups[name] ?? [])
                        }.buttonStyle(.plain)
                    }
                }
            }
            if model.activeSources.isEmpty {
                NavigationLink("添加或管理订阅") { SubscriptionHub() }
            } else if !shelf.errors.isEmpty {
                Button("\(shelf.errors.count) 个片源未载入 · 前往片库重试",action:openCatalog).font(.caption)
            }
            ForEach(groups.keys.sorted(),id:\.self) { name in rail(name,groups[name] ?? []) }
        }
        .task(id:batch) { await shelf.load(batch) }

    }
}

