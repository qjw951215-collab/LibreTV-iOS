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
    @State private var noticeTask: Task<Void,Never>?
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

        .overlay(alignment:.top) {
            if let message = model.message {
                HStack(alignment:.center,spacing:12) {
                    Image(systemName:"info.circle.fill").foregroundStyle(.cyan)
                    Text(message).font(.subheadline).foregroundStyle(.primary).lineLimit(3)
                    Spacer(minLength:0)
                    Button { model.message=nil } label: { Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary) }
                        .accessibilityLabel("关闭通知")
                }
                .padding(13).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16))
                .overlay { RoundedRectangle(cornerRadius:16).strokeBorder(.white.opacity(0.10)) }
                .shadow(color:.black.opacity(0.45),radius:12,y:6)
                .padding(.horizontal,16).padding(.top,8)
                .transition(.move(edge:.top).combined(with:.opacity))
            }
        }
        .animation(.easeInOut(duration:0.2),value:model.message)
        .onChange(of:model.message) { value in
            noticeTask?.cancel()
            guard let value=value else { return }
            noticeTask=Task {
                try? await Task.sleep(nanoseconds:6_000_000_000)
                guard !Task.isCancelled,model.message==value else { return }
                model.message=nil
            }
        }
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

private let screenBackground = Color(red:0.035,green:0.049,blue:0.078)
private let cardBackground = Color(red:0.082,green:0.109,blue:0.156)

struct Poster: View {
    let url: URL?
    let title: String
    var rating: String? = nil
    var showsTitle = true
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            GeometryReader { geo in
                ZStack(alignment:.topTrailing) {
                    RoundedRectangle(cornerRadius:12).fill(cardBackground)
                    AsyncImage(url:url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).clipped()
                        case .empty:
                            ZStack { cardBackground; ProgressView().tint(.cyan) }
                        default:
                            ZStack {
                                LinearGradient(colors:[cardBackground,Color(red:0.05,green:0.20,blue:0.24)],startPoint:.topLeading,endPoint:.bottomTrailing)
                                Image(systemName:"film").font(.system(size:29,weight:.light)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if let rating=rating,!rating.isEmpty {
                        Label(rating,systemImage:"star.fill").font(.caption2.bold()).padding(.horizontal,7).padding(.vertical,5)
                            .foregroundStyle(.yellow).background(.black.opacity(0.76),in:Capsule()).padding(7)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius:12))
                .overlay { RoundedRectangle(cornerRadius:12).strokeBorder(.white.opacity(0.08)) }
            }
            .aspectRatio(2.0/3.0,contentMode:.fit)
            if showsTitle {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    .lineLimit(2,reservesSpace:true).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.accessibilityLabel(title)
    }
}

struct HomeScreen: View {
    @EnvironmentObject var model: AppModel
    let onSearch: (String)->Void
    @State private var heroIndex = 0
    private let cols=[GridItem(.adaptive(minimum:104,maximum:180),spacing:12)]
    var body: some View {
        ScrollView(showsIndicators:false) {
            VStack(alignment:.leading,spacing:22) {
                HStack(alignment:.center) {
                    HStack(spacing:9) {
                        Image(systemName:"play.rectangle.fill").font(.title2).foregroundStyle(.cyan)
                        Text("LibreTV").font(.system(size:26,weight:.heavy,design:.rounded))
                    }
                    Spacer()
                    HStack(spacing:5) {
                        Circle().fill(Color.mint).frame(width:7,height:7)
                        Text("在线").font(.caption.weight(.medium))
                    }.foregroundStyle(.mint).padding(.horizontal,9).padding(.vertical,6).background(Color.mint.opacity(0.10),in:Capsule())
                    Text("V5").font(.caption.bold()).foregroundStyle(.secondary).padding(.horizontal,8).padding(.vertical,6).background(cardBackground,in:Capsule())
                }
                Button { onSearch("") } label: {
                    HStack(spacing:10) {
                        Image(systemName:"magnifyingglass").foregroundStyle(.cyan)
                        Text("搜索电影、剧集…").foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName:"arrow.right").foregroundStyle(.secondary)
                    }.padding(13).background(cardBackground,in:RoundedRectangle(cornerRadius:14))
                }.buttonStyle(.plain).accessibilityLabel("打开搜索")
                if !model.recommendations.isEmpty {
                    TabView(selection:$heroIndex) {
                        ForEach(Array(model.recommendations.prefix(5).enumerated()),id:\.offset) { index, hero in
                            Button { onSearch(hero.title) } label: { HeroCard(item:hero,url:model.client?.imageURL(hero.cover)) }
                                .buttonStyle(.plain).tag(index)
                        }
                    }.tabViewStyle(.page(indexDisplayMode:.always)).frame(height:310)
                    .clipShape(RoundedRectangle(cornerRadius:20))
                }
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:8) {
                        ForEach(HotCategory.allCases) { category in
                            Button { heroIndex=0;model.loadTrending(category) } label: {
                                Text(category.title).font(.subheadline.weight(.semibold)).padding(.horizontal,15).padding(.vertical,9)
                                    .background(model.category == category ? Color.cyan : cardBackground,in:Capsule())
                                    .foregroundStyle(model.category == category ? Color.black : Color.white.opacity(0.85))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                if !model.history.isEmpty {
                    HStack {
                        Text("继续观看").font(.title3.bold()); Spacer()
                        Text("最近播放").font(.caption).foregroundStyle(.secondary)
                    }
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack(spacing:10) {
                            ForEach(Array(model.history.prefix(5))) { entry in
                                NavigationLink { DetailScreen(movie:entry.movie,initialEpisode:entry.episode) } label: {
                                    HStack(spacing:9) {
                                        Poster(url:model.client?.imageURL(entry.movie.pic),title:entry.movie.name,showsTitle:false).frame(width:55,height:82)
                                        VStack(alignment:.leading,spacing:6) {
                                            Text(entry.movie.name).font(.subheadline.bold()).lineLimit(2)
                                            Label("第\(entry.episode+1)集",systemImage:"play.circle.fill").font(.caption).foregroundStyle(.cyan)
                                        }
                                        Spacer(minLength:3)
                                    }.padding(9).frame(width:210).background(cardBackground,in:RoundedRectangle(cornerRadius:14))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                HStack {
                    Text(model.category.title+"热榜").font(.title2.bold()); Spacer()
                    if model.trendingBusy { ProgressView() } else { Text("热门推荐").font(.caption).foregroundStyle(.secondary) }
                }
                if let _=model.trendingError {
                    VStack(alignment:.leading,spacing:8) {
                        Text("推荐暂时不可用").font(.subheadline.weight(.medium))
                        Text("不影响点播搜索。").font(.footnote).foregroundStyle(.secondary)
                        Button("刷新推荐") { model.loadTrending(model.category) }.font(.subheadline)
                    }.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(cardBackground,in:RoundedRectangle(cornerRadius:12))
                }
                LazyVGrid(columns:cols,spacing:16) {
                    ForEach(model.recommendations) { item in
                        Button { onSearch(item.title) } label: { Poster(url:model.client?.imageURL(item.cover),title:item.title,rating:item.rating) }.buttonStyle(.plain)
                    }
                }
                if model.recommendations.isEmpty && !model.trendingBusy && model.trendingError == nil {
                    Text("暂无榜单，仍可搜索影片").foregroundStyle(.secondary)
                }
            }.padding(17)
        }.refreshable { model.loadTrending(model.category) }
            .toolbar(.hidden,for:.navigationBar)
            .background(screenBackground)
            .onAppear { if model.recommendations.isEmpty && !model.trendingBusy { model.loadTrending(model.category) } }
    }
}
private struct HeroCard: View {
    let item: Trending
    let url: URL?
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment:.bottomLeading) {
                cardBackground
                AsyncImage(url:url) { phase in
                    if let image=phase.image {
                        image.resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).clipped()
                    } else {
                        LinearGradient(colors:[cardBackground,.black],startPoint:.topLeading,endPoint:.bottomTrailing)
                    }
                }
                LinearGradient(stops:[.init(color:.black.opacity(0.02),location:0.08),.init(color:.black.opacity(0.20),location:0.36),.init(color:.black.opacity(0.96),location:1)],startPoint:.top,endPoint:.bottom)
                VStack(alignment:.leading,spacing:8) {
                    HStack(spacing:7) {
                        Text("精选推荐").font(.caption.bold()).tracking(1).foregroundStyle(.cyan)
                        if let rating=item.rating { Label(rating,systemImage:"star.fill").font(.caption.bold()).foregroundStyle(.yellow) }
                    }
                    Text(item.title).font(.system(size:26,weight:.heavy,design:.rounded)).foregroundStyle(.white).lineLimit(2)
                    HStack(spacing:7) {
                        Image(systemName:"play.fill")
                        Text("查找片源").fontWeight(.semibold)
                    }.font(.subheadline).foregroundStyle(.black).padding(.horizontal,15).padding(.vertical,10).background(.cyan,in:Capsule())
                }.padding(18).padding(.bottom,18)
            }.clipShape(RoundedRectangle(cornerRadius:20))
        }.accessibilityLabel(item.title+"，查找片源")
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
                    HStack { Text("共 \(model.results.count) 个匹配").font(.headline); Spacer(); if model.failures>0 { Text("部分来源暂不可用").font(.caption).foregroundStyle(.secondary) } }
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
        }.scrollDismissesKeyboard(.interactively).navigationTitle("搜索").background(screenBackground)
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
        }.scrollContentBackground(.hidden).background(screenBackground).navigationTitle("我的")
    }
}
struct MovieRow: View {
    @EnvironmentObject var model: AppModel
    let movie: Movie
    var body: some View {
        HStack(spacing:12) {
            Poster(url:model.client?.imageURL(movie.pic),title:movie.name,showsTitle:false).frame(width:60,height:90)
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
                    Poster(url:model.client?.imageURL(detail?.videoInfo.cover ?? movie.pic),title:movie.name,showsTitle:false).frame(width:125,height:188)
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
    @State private var sourcesExpanded=false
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
                DisclosureGroup("管理全部点播源（\(model.sources.count)）",isExpanded:$sourcesExpanded) {
                ForEach(model.sources) { source in
                    HStack {
                        VStack(alignment:.leading,spacing:3) { Text(source.name).lineLimit(1); Text(source.url).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                        Spacer()
                        Toggle("",isOn:Binding(get:{ source.active },set:{_ in model.toggle(source)})).labelsHidden().disabled(source.isAdult == true)
                    }.swipeActions { Button("删除",role:.destructive){model.remove(source)} }
                }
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
            Section("关于") { LabeledContent("版本",value:"5.0 原生版"); Text("SwiftUI + AVKit 原生客户端 · LibreTV 独立非官方客户端").foregroundStyle(.secondary).font(.footnote) }
        }.scrollContentBackground(.hidden).background(screenBackground).navigationTitle("设置")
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
