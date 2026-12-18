import SwiftUI
import AVKit
import AVFoundation

@main
@MainActor
struct LibreTVApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            RootScreen()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(.cyan)
        }
    }
}
enum AppTab: Hashable { case home, search, library, settings }

struct RootScreen: View {
    @EnvironmentObject var model: AppModel
    @State private var tab: AppTab = .home
    var body: some View {
        Group {
            if model.verified {
                TabView(selection:$tab) {
                    NavigationStack { HomeScreen(onSearch:{ title in tab = .search; model.search(title) }) }
                        .tabItem { Label("首页",systemImage:"house.fill") }.tag(AppTab.home)
                    NavigationStack { SearchScreen() }
                        .tabItem { Label("搜索",systemImage:"magnifyingglass") }.tag(AppTab.search)
                    NavigationStack { LibraryScreen() }
                        .tabItem { Label("我的",systemImage:"heart") }.tag(AppTab.library)
                    NavigationStack { SettingsScreen() }
                        .tabItem { Label("设置",systemImage:"gearshape.fill") }.tag(AppTab.settings)
                }
            } else {
                ConnectionScreen()
            }
        }
        .task { await model.startup() }
        .alert("LibreTV",isPresented:Binding(get:{model.message != nil},set:{if !$0 {model.message=nil}})) {
            Button("好",role:.cancel) { model.message = nil }
        } message: { Text(model.message ?? "") }
    }
}

struct ConnectionScreen: View {
    @EnvironmentObject var model: AppModel
    @State private var address = ""
    @State private var password = ""
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:22) {
                Spacer(minLength:48)
                Image(systemName:"play.rectangle.fill").font(.system(size:70,weight:.semibold)).foregroundStyle(.cyan)
                Text("LibreTV").font(.system(size:44,weight:.bold,design:.rounded))
                Text("你的专属影视库").font(.title3).foregroundStyle(.secondary)
                VStack(alignment:.leading,spacing:12) {
                    Label("服务器",systemImage:"server.rack").font(.headline)
                    TextField("https://…",text:$address)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(14).background(.thinMaterial,in:RoundedRectangle(cornerRadius:13))
                    Label("访问密码",systemImage:"lock").font(.headline)
                    SecureField("请输入服务器访问密码",text:$password)
                        .textContentType(.password).padding(14).background(.thinMaterial,in:RoundedRectangle(cornerRadius:13))
                    Button {
                        model.setServer(address)
                        guard model.server != nil else { return }
                        let secret=password
                        Task { await model.login(password:secret); if model.verified { password="" } }
                    } label: {
                        HStack { Spacer(); if model.connecting { ProgressView().tint(.black) } else { Text("连接并登录").fontWeight(.semibold) }; Spacer() }
                        .padding(14)
                    }.buttonStyle(.borderedProminent).tint(.cyan).foregroundStyle(.black)
                        .disabled(model.connecting || password.isEmpty || ServerAddress.parse(address)==nil)
                    Button("检查已有登录") { model.setServer(address); Task { await model.connect() } }
                        .disabled(model.connecting || ServerAddress.parse(address)==nil)
                }
                Text("使用 HTTPS 连接已有 LibreTV 服务。密码只用于登录，不存入代码或仓库。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(25)
        }.scrollDismissesKeyboard(.interactively)
            .onAppear { address=model.address }
    }
}

struct Poster: View {
    let url: URL?
    let title: String
    var rating: String? = nil
    var body: some View {
        ZStack(alignment:.bottomLeading) {
            RoundedRectangle(cornerRadius:15).fill(Color(white:0.14))
            AsyncImage(url:url) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill().frame(maxWidth:.infinity,maxHeight:.infinity).clipped()
                case .empty: ProgressView().tint(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
                default: VStack(spacing:10) { Image(systemName:"film").font(.largeTitle); Text(title).font(.caption).lineLimit(3) }.foregroundStyle(.secondary).padding(12).frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            }
            LinearGradient(colors:[.clear,.black.opacity(0.85)],startPoint:.center,endPoint:.bottom)
            VStack(alignment:.leading,spacing:3) {
                if let rating = rating, !rating.isEmpty { Label(rating,systemImage:"star.fill").font(.caption.bold()).foregroundStyle(.yellow) }
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
            }.padding(9)
        }
        .aspectRatio(2/3,contentMode:.fit)
        .clipShape(RoundedRectangle(cornerRadius:15))
        .overlay { RoundedRectangle(cornerRadius:15).strokeBorder(.white.opacity(0.09)) }
        .accessibilityLabel(title)
    }
}
struct HomeScreen: View {
    @EnvironmentObject var model: AppModel
    let onSearch: (String)->Void
    private let cols=[GridItem(.adaptive(minimum:110,maximum:180),spacing:12)]
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                HStack(alignment:.center) {
                    VStack(alignment:.leading,spacing:4) {
                        Text("为你推荐").font(.largeTitle.bold())
                        Label("LibreTV 在线",systemImage:"checkmark.circle.fill").font(.subheadline).foregroundStyle(.mint)
                    }
                    Spacer()
                    Image(systemName:"play.square.stack.fill").font(.largeTitle).foregroundStyle(.cyan)
                }
                if let hero = model.recommendations.first {
                    Button { onSearch(hero.title) } label: {
                        ZStack(alignment:.bottomLeading) {
                            AsyncImage(url:model.client?.imageURL(hero.cover)) { image in
                                image.resizable().scaledToFill()
                            } placeholder: { Color(white:0.18) }
                            .frame(height:240).clipped()
                            LinearGradient(colors:[.clear,.black.opacity(0.9)],startPoint:.top,endPoint:.bottom)
                            VStack(alignment:.leading,spacing:7) {
                                Text("本周推荐").font(.caption.bold()).foregroundStyle(.cyan)
                                Text(hero.title).font(.title.bold()).lineLimit(2)
                                Label("查找片源",systemImage:"play.fill").font(.subheadline.bold()).padding(.horizontal,12).padding(.vertical,8).background(.cyan,in:Capsule()).foregroundStyle(.black)
                            }.foregroundStyle(.white).padding(16)
                        }.frame(height:240).clipShape(RoundedRectangle(cornerRadius:20))
                    }.buttonStyle(.plain)
                }
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:8) {
                        ForEach(HotCategory.allCases) { category in
                            Button { model.loadTrending(category) } label: {
                                Text(category.title).font(.subheadline.weight(.medium)).padding(.horizontal,16).padding(.vertical,10)
                                    .background(model.category == category ? Color.cyan : Color(white:0.14),in:Capsule())
                                    .foregroundStyle(model.category == category ? Color.black : Color.white)
                            }.buttonStyle(.plain)
                        }
                    }
                }
                HStack { Text(model.category.title+"热榜").font(.title2.bold()); Spacer(); if model.trendingBusy { ProgressView() } }
                if let error=model.trendingError {
                    Text(error).foregroundStyle(.secondary).font(.footnote)
                    Button("重新加载") { model.loadTrending(model.category) }
                }
                LazyVGrid(columns:cols,spacing:14) {
                    ForEach(model.recommendations) { item in
                        Button { onSearch(item.title) } label: {
                            Poster(url:model.client?.imageURL(item.cover),title:item.title,rating:item.rating)
                        }.buttonStyle(.plain)
                    }
                }
                if model.recommendations.isEmpty && !model.trendingBusy && model.trendingError == nil {
                    Text("暂无榜单，仍可在搜索中查找影片").foregroundStyle(.secondary)
                }
            }.padding(18)
        }.refreshable { model.loadTrending(model.category) }
            .navigationTitle("LibreTV").navigationBarTitleDisplayMode(.inline)
            .background(Color(white:0.045))
            .onAppear { if model.recommendations.isEmpty && !model.trendingBusy { model.loadTrending(model.category) } }
    }
}
struct SearchScreen: View {
    @EnvironmentObject var model: AppModel
    @FocusState private var focused: Bool
    private let cols=[GridItem(.adaptive(minimum:125,maximum:210),spacing:12)]
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack {
                    Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索电影、剧集",text:$model.keyword).focused($focused).submitLabel(.search).onSubmit { execute() }
                    if !model.keyword.isEmpty { Button { model.keyword="" } label:{ Image(systemName:"xmark.circle.fill") }.foregroundStyle(.secondary) }
                    Button("搜索") { execute() }.buttonStyle(.borderedProminent).foregroundStyle(.black)
                }.padding(12).background(.thinMaterial,in:RoundedRectangle(cornerRadius:14))
                Text("已启用 \(model.activeSources.count) 个点播源").font(.caption).foregroundStyle(.secondary)
                if model.searchBusy { HStack { ProgressView(); Text("正在搜索已启用的片源…").foregroundStyle(.secondary) }.padding(.vertical,12) }
                if let error=model.searchError { Text(error).foregroundStyle(.orange).padding(.vertical,10) }
                if model.searched && !model.searchBusy {
                    Text("找到 \(model.results.count) 个结果"+(model.failures>0 ? " · \(model.failures) 个源失败":"")).font(.subheadline).foregroundStyle(.secondary)
                    if model.results.isEmpty && model.searchError == nil { Text("没有匹配结果。请检查片名或点播源。").foregroundStyle(.secondary).padding(.vertical,30) }
                }
                LazyVGrid(columns:cols,spacing:14) {
                    ForEach(model.results) { movie in
                        NavigationLink { DetailScreen(movie:movie) } label: {
                            VStack(alignment:.leading,spacing:6) {
                                Poster(url:model.client?.imageURL(movie.pic),title:movie.name)
                                Text(movie.sourceName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                if let r=movie.remarks,!r.isEmpty { Text(r).font(.caption2).foregroundStyle(.cyan).lineLimit(1) }
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(18)
        }.scrollDismissesKeyboard(.interactively).navigationTitle("搜索").background(Color(white:0.045))
    }
    func execute() { focused=false; model.search(model.keyword) }
}
struct LibraryScreen: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        List {
            Section("收藏") {
                if model.favorites.isEmpty { Text("还没有收藏").foregroundStyle(.secondary) }
                ForEach(model.favorites) { movie in
                    NavigationLink { DetailScreen(movie:movie) } label: { MovieRow(movie:movie) }
                }.onDelete { model.favorites.remove(atOffsets:$0) }
            }
            Section("最近观看") {
                if model.history.isEmpty { Text("暂无观看记录").foregroundStyle(.secondary) }
                ForEach(model.history) { record in
                    NavigationLink { DetailScreen(movie:record.movie,initialEpisode:record.episode) } label:{
                        HStack { MovieRow(movie:record.movie); Spacer(); Text("第\(record.episode+1)集").font(.caption).foregroundStyle(.secondary) }
                    }
                }.onDelete { model.history.remove(atOffsets:$0) }
            }
        }.navigationTitle("我的")
    }
}
struct MovieRow: View {
    @EnvironmentObject var model: AppModel
    let movie: Movie
    var body: some View {
        HStack(spacing:12) {
            Poster(url:model.client?.imageURL(movie.pic),title:movie.name).frame(width:60,height:90)
            VStack(alignment:.leading,spacing:4) {
                Text(movie.name).font(.headline).lineLimit(2)
                Text(movie.sourceName).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
struct Playback: Identifiable {
    let id=UUID()
    let url: URL
    let alternate: URL?
    let title: String
    let cookies:[HTTPCookie]
}
struct DetailScreen: View {
    @EnvironmentObject var model: AppModel
    let movie: Movie
    var initialEpisode: Int? = nil
    @State private var detail: FilmDetail?
    @State private var error: String?
    @State private var loading=true
    @State private var playback:Playback?
    private var selectedEpisode:Int { min(max(initialEpisode ?? 0,0),max((detail?.episodes.count ?? 1)-1,0)) }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                HStack(alignment:.top,spacing:16) {
                    Poster(url:model.client?.imageURL(detail?.videoInfo.cover ?? movie.pic),title:movie.name).frame(width:125,height:188)
                    VStack(alignment:.leading,spacing:9) {
                        Text(detail?.videoInfo.title ?? movie.name).font(.title2.bold())
                        Text([detail?.videoInfo.year ?? movie.year,detail?.videoInfo.area ?? movie.area,detail?.videoInfo.typeName ?? movie.typeName].compactMap{$0}.filter{ !$0.isEmpty }.joined(separator:" · ")).foregroundStyle(.secondary).font(.subheadline)
                        Text(movie.sourceName).font(.caption).foregroundStyle(.cyan)
                        Button { model.favorite(movie) } label:{
                            Label(model.favorites.contains(where:{$0.id==movie.id}) ? "已收藏":"收藏",systemImage:model.favorites.contains(where:{$0.id==movie.id}) ? "heart.fill":"heart")
                        }.buttonStyle(.bordered)
                    }
                    Spacer(minLength:0)
                }
                if loading { ProgressView("正在加载详情…") }
                else if let error=error { Text(error).foregroundStyle(.orange); Button("重试") { Task { await load() } } }
                if let info=detail {
                    if !info.episodes.isEmpty {
                        Button { play(selectedEpisode) } label:{
                            Label(initialEpisode == nil ? "立即播放":"继续观看",systemImage:"play.fill").font(.headline).frame(maxWidth:.infinity).padding(12)
                        }.buttonStyle(.borderedProminent).foregroundStyle(.black)
                    }
                    Text("选集 · \(info.episodes.count)").font(.title3.bold())
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:80),spacing:10)],spacing:10) {
                        ForEach(info.episodes.indices,id:\.self) { index in
                            Button(info.episodes.count==1 ? "播放":"第\(index+1)集") { play(index) }.buttonStyle(.bordered).frame(maxWidth:.infinity)
                        }
                    }
                    if let desc=info.videoInfo.desc,!desc.isEmpty {
                        Text("剧情简介").font(.title3.bold())
                        Text(desc.replacingOccurrences(of:"<[^>]+>",with:"",options:.regularExpression)).foregroundStyle(.secondary).font(.body)
                    }
                    if let actor=info.videoInfo.actor,!actor.isEmpty { Text("主演：\(actor)").font(.footnote).foregroundStyle(.secondary) }
                }
            }.padding(18)
        }.navigationTitle("影片详情").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .fullScreenCover(item:$playback) { item in PlayerScreen(playback:item) }
    }
    func load() async {
        loading=true; error=nil
        defer { loading=false }
        do { detail=try await model.detail(movie) } catch { self.error=error.localizedDescription }
    }
    func play(_ index:Int) {
        guard let detail=detail, detail.episodes.indices.contains(index), let api=model.client,
              let direct=api.playURL(detail.episodes[index],proxy:false) else { model.message="播放地址无效"; return }
        let proxy=api.playURL(detail.episodes[index],proxy:true)
        let cookies=HTTPCookieStorage.shared.cookies(for:api.server) ?? []
        model.record(movie,episode:index)
        playback=Playback(url:direct,alternate:proxy == direct ? nil:proxy,title:movie.name,cookies:cookies)
    }
}
struct PlayerContainer: UIViewControllerRepresentable {
    let player:AVPlayer
    func makeUIViewController(context:Context)->AVPlayerViewController {
        let vc=AVPlayerViewController(); vc.player=player
        vc.allowsPictureInPicturePlayback=true; vc.showsPlaybackControls=true
        return vc
    }
    func updateUIViewController(_ vc:AVPlayerViewController,context:Context) { vc.player=player }
}
struct PlayerScreen: View {
    @Environment(\.dismiss) private var dismiss
    let playback:Playback
    @State private var player=AVPlayer()
    @State private var usingProxy=false
    @State private var errorText:String?
    @State private var observer:NSKeyValueObservation?
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Button { dismiss() } label:{ Image(systemName:"xmark").padding(10) }
                Text(playback.title).font(.headline).lineLimit(1)
                Spacer()
                if playback.alternate != nil { Button(usingProxy ? "直连":"备用线路") { usingProxy.toggle(); start() }.font(.subheadline) }
            }.padding(.horizontal,12)
            PlayerContainer(player:player)
            if let errorText=errorText {
                VStack(spacing:10) {
                    Text(errorText).foregroundStyle(.orange).font(.footnote)
                    Button("重新播放") { start() }
                }.padding()
            }
        }.background(Color.black).onAppear { start() }.onDisappear { player.pause(); observer=nil; player.replaceCurrentItem(with:nil) }
    }
    func start() {
        errorText=nil
        let url=(usingProxy ? playback.alternate : nil) ?? playback.url
        let validCookies=playback.cookies.filter{ $0.domain.trimmingCharacters(in:CharacterSet(charactersIn:".")).lowercased()==url.host?.lowercased() }
        let asset=AVURLAsset(url:url,options:[AVURLAssetHTTPCookiesKey:validCookies])
        let item=AVPlayerItem(asset:asset)
        observer=item.observe(\.status,options:[.new,.initial]) { observed,_ in
            if observed.status == .failed {
                let message=observed.error?.localizedDescription ?? "播放失败，可尝试备用线路"
                DispatchQueue.main.async { errorText=message }
            }
        }
        player.replaceCurrentItem(with:item); player.play()
    }
}
struct SettingsScreen: View {
    @EnvironmentObject var model: AppModel
    @State private var showSource=false
    @State private var subscription=""
    @State private var showServer=false
    @State private var inputServer=""
    var body: some View {
        Form {
            Section("服务器") {
                LabeledContent("状态",value:"已连接")
                Text(model.address).font(.footnote).foregroundStyle(.secondary)
                Button("更换服务器") { inputServer=model.address; showServer=true }
                Button("退出登录",role:.destructive) { Task { await model.logout() } }
            }
            Section("点播源") {
                Text("已启用 \(model.activeSources.count) / \(model.sources.count) · 成人分类过滤已开启").font(.footnote).foregroundStyle(.secondary)
                Button("手动添加 API") { showSource=true }
                ForEach(model.sources) { source in
                    HStack {
                        VStack(alignment:.leading,spacing:3) { Text(source.name).lineLimit(1); Text(source.url).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                        Spacer()
                        Toggle("",isOn:Binding(get:{ source.active },set:{_ in model.toggle(source)})).labelsHidden().disabled(source.isAdult == true)
                    }.swipeActions { Button("删除",role:.destructive){model.remove(source)} }
                }
            }
            Section("数据源订阅") {
                TextField("输入 JSON 订阅网址",text:$subscription).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button { let value=subscription; Task { await model.importSubscription(value) } } label: { if model.connecting { ProgressView() } else { Text("导入订阅") } }
                    .disabled(subscription.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || model.connecting)
                ForEach(model.subscriptions,id:\.self) { url in
                    VStack(alignment:.leading,spacing:4) {
                        Text(url).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        Button("重新同步") { Task { await model.importSubscription(url) } }.disabled(model.connecting)
                    }
                }
                Button("导入公开授权测试片源") { Task { await model.importSubscription("https://raw.githubusercontent.com/qjw951215-collab/LibreTV-iOS/main/sources/open-sources.json") } }
                Button("迁移旧版点播源") { if let server=model.server { Task { await model.migrate(server:server) } } }
            }
            Section("关于") { LabeledContent("版本",value:"2.0 原生版"); Text("SwiftUI + AVKit 原生客户端 · LibreTV 独立非官方客户端").foregroundStyle(.secondary).font(.footnote) }
        }.navigationTitle("设置")
            .sheet(isPresented:$showSource) { AddSourceScreen() }
            .alert("更换服务器",isPresented:$showServer) {
                TextField("HTTPS 地址",text:$inputServer).textInputAutocapitalization(.never)
                Button("取消",role:.cancel){}
                Button("连接") { model.setServer(inputServer); Task { await model.connect() } }
            }
    }
}
struct AddSourceScreen: View {
    @EnvironmentObject var model:AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name=""
    @State private var url=""
    @State private var detail=""
    var body: some View {
        NavigationStack {
            Form {
                TextField("来源名称",text:$name)
                TextField("API 地址",text:$url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("详情页地址（可选）",text:$detail).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            }.navigationTitle("添加点播源")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消"){dismiss()} }
                ToolbarItem(placement:.confirmationAction) { Button("保存"){model.addSource(name:name,url:url,detail:detail);dismiss()}.disabled(url.isEmpty) }
            }
        }
    }
}
