import SwiftUI

private struct Batch: Equatable {
    let api: URL?
    let sources: [VODSource]
    let selected: String
    let category: String?
    let round: Int
    let retry: Bool
    let refresh: Int
    var targets: [VODSource] { sources.filter { selected.isEmpty || selected == $0.id } }

    func fetch(_ source:VODSource, page:Int, action:String) async -> Response {
        guard let api else { return .failure("未连接服务器") }
        for mode in action == "detail" ? ["detail","videolist"] : ["videolist"] {
            do {
                try Task.checkCancellation()
                let target = try CatalogPage.endpoint(source,action:mode,page:page,category:category)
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
    private var cursors = [String:CatalogCursor]()
    private var current: Batch?
    private var pending = Set<String>()
    private var token = UUID()

    func load(_ batch:Batch) async {
        guard !Task.isCancelled else { return }
        let run = UUID()
        token = run
        if current != batch {
            if batch.round == 0 || current?.sources != batch.sources || current?.api != batch.api ||
                current?.category != batch.category || current?.selected != batch.selected {
                if current?.selected != batch.selected || current?.sources != batch.sources || current?.api != batch.api {
                    types = [:]
                }
                movies = []
                cursors = [:]
                errors = [:]
            }
            current = batch
            pending = Set(batch.targets.filter {
                batch.retry ? errors[$0.id] != nil : errors[$0.id] == nil && cursors[$0.id]?.finished != true
            }.map(\.id))
            completed = 0
        }
        let jobs = batch.targets.filter { pending.contains($0.id) }
        guard !jobs.isEmpty else { busy = false; return }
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
                        let items = try cursor.consume(data,source:source,category:batch.category)
                        cursor.action = mode
                        if !batch.selected.isEmpty {
                            types.merge(cursor.categories.filter { CatalogPage.allowed($0.value) }) { _, new in new }
                        }
                        errors[id] = nil
                        movies.append(contentsOf:items)
                    } catch { errors[id] = "返回页码异常" }
                }
            }
        }
        if token == run {
            more = cursors.contains { !$0.value.finished && errors[$0.key] == nil }
        }
    }
}

struct CatalogScreen: View {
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
        let batch = Batch(api:model.server,sources:sources,selected:selected,category:category,round:round,retry:retry,refresh:refresh)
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
                    if !selected.isEmpty {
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
                        Text("已加载 \(shelf.movies.count) 部 · 本轮已响应 \(shelf.completed) 个源")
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
                                    Poster(url:model.client?.imageURL(movie.pic),title:movie.name,rating:movie.year)
                                    Text(movie.sourceName).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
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
        .navigationTitle("片库")
        .task(id:batch) { await shelf.load(batch) }
        .onChange(of:sources) { _ in selected = ""; category = nil; reset() }
    }
}
