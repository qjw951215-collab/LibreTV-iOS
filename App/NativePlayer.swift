import SwiftUI
import AVFoundation
import UIKit

// One stable AVPlayerLayer, including during device rotation. No nested AVKit full-screen presentation.
final class PlayerSurfaceView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var videoLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    override init(frame: CGRect) {
        super.init(frame:frame)
        backgroundColor = .black
        videoLayer.videoGravity = .resizeAspect
    }
    required init?(coder: NSCoder) {
        super.init(coder:coder)
        backgroundColor = .black
        videoLayer.videoGravity = .resizeAspect
    }
}
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    var fill:Bool = false
    func makeUIView(context: Context) -> PlayerSurfaceView {
        let view = PlayerSurfaceView()
        view.videoLayer.player = player
        return view
    }
    func updateUIView(_ uiView: PlayerSurfaceView,context: Context) {
        if uiView.videoLayer.player !== player { uiView.videoLayer.player = player }
        uiView.videoLayer.videoGravity=fill ? .resizeAspectFill : .resizeAspect
    }
    static func dismantleUIView(_ uiView: PlayerSurfaceView,coordinator: ()) {
        uiView.videoLayer.player = nil
    }
}
@MainActor final class PlaybackSession: ObservableObject {
    let player = AVPlayer()
    let playback: Playback
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var playing = false
    @Published private(set) var buffering = true
    @Published private(set) var alternate = false
    @Published var lowBandwidth = false
    @Published private(set) var buffered:Double = 0
    @Published private(set) var speed:Float = 1
    @Published private(set) var slowNetwork = false
    private var bufferingSince:Date?
    private var readyForProgress=false
    @Published var errorText: String?
    private var statusObservation: NSKeyValueObservation?
    private var timeObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var failureObserver: NSObjectProtocol?
    private var periodic: Any?
    private var intendedPlay = true
    private var pendingSeek: Double?
    private var started = false
    private var clockTask:Task<Void,Never>?
    init(playback: Playback) {
        self.playback = playback
        player.automaticallyWaitsToMinimizeStalling = true
    }
    func start() {
        guard !started else { return }
        started=true
        try? AVAudioSession.sharedInstance().setCategory(.playback,mode:.moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        periodic = player.addPeriodicTimeObserver(forInterval:CMTime(seconds:0.4,preferredTimescale:600),queue:.main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timeObservation=player.observe(\.timeControlStatus,options:[.new,.initial]) { [weak self] _,_ in
            Task { @MainActor in self?.refresh() }
        }
        load(resume:playback.resume)
        clockTask=Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds:1_000_000_000)
                guard !Task.isCancelled else { break }
                self?.refresh()
            }
        }
    }
    func stop() {
        guard started else { return }
        started=false
        clockTask?.cancel();clockTask=nil
        player.pause()
        if let periodic=periodic { player.removeTimeObserver(periodic); self.periodic=nil }
        statusObservation=nil; timeObservation=nil
        clearNotifications()
        player.replaceCurrentItem(with:nil)
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
    }
    private func clearNotifications() {
        if let endObserver=endObserver { NotificationCenter.default.removeObserver(endObserver); self.endObserver=nil }
        if let failureObserver=failureObserver { NotificationCenter.default.removeObserver(failureObserver); self.failureObserver=nil }
    }
    private func refresh() {
        guard started else { return }
        let time=player.currentTime().seconds
        if readyForProgress,time.isFinite,time>=0 { position=time }
        let length=player.currentItem?.duration.seconds ?? 0
        duration = length.isFinite && length>0 ? length:0
        let ranges=player.currentItem?.loadedTimeRanges ?? []
        buffered=ranges.map { CMTimeRangeGetEnd($0.timeRangeValue).seconds }.filter{$0.isFinite}.max() ?? 0
        playing=player.timeControlStatus == .playing
        buffering=intendedPlay && errorText==nil &&
            (player.currentItem?.status == .unknown || player.timeControlStatus == .waitingToPlayAtSpecifiedRate || !readyForProgress)
        if buffering {
            if bufferingSince==nil { bufferingSince=Date() }
            slowNetwork=Date().timeIntervalSince(bufferingSince ?? Date())>15
        } else { bufferingSince=nil;slowNetwork=false }
    }
    private func load(resume:Double) {
        clearNotifications()
        statusObservation=nil
        errorText=nil; buffering=true;bufferingSince=Date();slowNetwork=false
        readyForProgress=false;position=resume;duration=0;buffered=0
        let url=(alternate ? playback.alternate : nil) ?? playback.url
        let cookies=playback.cookies.filter{
            $0.domain.trimmingCharacters(in:CharacterSet(charactersIn:".")).lowercased()==url.host?.lowercased()
        }
        let asset=AVURLAsset(url:url,options:[AVURLAssetHTTPCookiesKey:cookies])
        let item=AVPlayerItem(asset:asset)
        item.preferredForwardBufferDuration=12
        item.preferredPeakBitRate=lowBandwidth ? 2_500_000 : 0
        pendingSeek=resume>0 ? resume : nil
        player.replaceCurrentItem(with:item)
        statusObservation=item.observe(\.status,options:[.new,.initial]) { [weak self,weak item] _,_ in
            Task { @MainActor in
                guard let self=self, let item=item, self.player.currentItem === item else { return }
                if item.status == .readyToPlay {
                    if let seconds=self.pendingSeek {
                        self.pendingSeek=nil
                        self.player.pause()
                        self.player.seek(to:CMTime(seconds:seconds,preferredTimescale:600),toleranceBefore:CMTime(seconds:0.4,preferredTimescale:600),toleranceAfter:CMTime(seconds:0.4,preferredTimescale:600)) { [weak self,weak item] _ in
                            Task { @MainActor in
                                guard let self=self,let item=item,self.player.currentItem === item else { return }
                                self.readyForProgress=true
                                if self.intendedPlay { self.player.play() }
                                self.refresh()
                            }
                        }
                    } else {
                        self.readyForProgress=true
                        if self.intendedPlay { self.player.play() }
                    }
                    self.refresh()
                } else if item.status == .failed {
                    self.fail(item.error)
                }
            }
        }
        endObserver=NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:item,queue:.main) { [weak self] _ in
            Task { @MainActor in
                self?.intendedPlay=false; self?.player.pause(); self?.refresh()
            }
        }
        failureObserver=NotificationCenter.default.addObserver(forName:.AVPlayerItemFailedToPlayToEndTime,object:item,queue:.main) { [weak self] notification in
            let error=notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            Task { @MainActor in self?.fail(error) }
        }
        if intendedPlay && resume<=0 { player.play() }
    }
    private func fail(_ error:Error?) {
        guard started else { return }
        // Keep errors actionable, without repeated alerts or silent route changes.
        buffering=false
        playing=false
        intendedPlay=false
        player.pause()
        errorText=playback.alternate == nil ? "这条视频暂时无法播放，请稍后重试或选择其他片源。" : "当前线路无法播放，可以尝试备用线路。"
    }
    func togglePlay() {
        if intendedPlay { intendedPlay=false; player.pause() }
        else {
            if duration>0,position>=duration-0.5 { seek(0) }
            intendedPlay=true
            if errorText != nil { load(resume:position) } else { player.play() }
        }
        refresh()
    }
    func seek(_ seconds:Double) {
        guard duration>0 else { return }
        let target=min(max(0,seconds),duration)
        player.seek(to:CMTime(seconds:target,preferredTimescale:600),toleranceBefore:CMTime(seconds:0.25,preferredTimescale:600),toleranceAfter:CMTime(seconds:0.25,preferredTimescale:600))
        position=target
    }
    func retry() { intendedPlay=true;load(resume:position) }
    func swapRoute() {
        guard playback.alternate != nil else { return }
        alternate.toggle(); intendedPlay=true;load(resume:position)
    }
    var canSaveProgress:Bool { readyForProgress && duration>0 }
    func setSpeed(_ value:Float) {
        speed=value;player.defaultRate=value
        if playing { player.rate=value }
    }
    func setQuality(_ value:Bool) {
        lowBandwidth=value
        player.currentItem?.preferredPeakBitRate=value ? 2_500_000 : 0
    }
}
struct PlayerScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var session: PlaybackSession
    @State private var controls = true
    @State private var landscape = false
    @State private var scrubbing = false
    @State private var fill = false
    @State private var lastReported:Double = -1
    @State private var scrubTime = 0.0
    @State private var hideTask:Task<Void,Never>?
    let playback: Playback
    let onProgress:(Double,Double)->Void
    init(playback: Playback,onProgress:@escaping (Double,Double)->Void = {_,_ in}) {
        self.playback=playback
        self.onProgress=onProgress
        _session=StateObject(wrappedValue:PlaybackSession(playback:playback))
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { geo in
                PlayerSurface(player:session.player,fill:fill)
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture(count:2).exclusively(before:TapGesture()).onEnded { value in
                        switch value {
                        case .first(let tap):
                            session.seek(session.position+(tap.location.x<geo.size.width/2 ? -10:10))
                            controls=true;scheduleHide()
                        case .second:
                            controls.toggle();scheduleHide()
                        }
                    })
            }.ignoresSafeArea()
            if session.buffering {
                VStack(spacing:8) {
                    ProgressView().tint(.white)
                    Text(session.slowNetwork ? "网络较慢，可切换线路":"正在缓冲…").font(.caption).foregroundStyle(.white)
                }.padding(14).background(.black.opacity(0.64),in:RoundedRectangle(cornerRadius:10))
                .allowsHitTesting(false)
            }
            if controls || session.errorText != nil {
                VStack(spacing:0) {
                    topBar
                    Spacer()
                    if let error=session.errorText {
                        VStack(spacing:10) {
                            Text(error).font(.subheadline).multilineTextAlignment(.center)
                            HStack {
                                Button("重试") { session.retry(); scheduleHide() }
                                if playback.alternate != nil { Button("切换线路") { session.swapRoute(); scheduleHide() } }
                            }.buttonStyle(.borderedProminent)
                        }.padding(14).background(.black.opacity(0.72),in:RoundedRectangle(cornerRadius:13)).padding(.horizontal,25)
                    } else {
                        HStack(spacing:42) {
                            Button { session.seek(session.position-10); scheduleHide() } label: { Image(systemName:"gobackward.10").font(.system(size:29)) }.disabled(session.duration==0)
                            Button { session.togglePlay();scheduleHide() } label: { Image(systemName:session.playing || session.buffering ? "pause.circle.fill":"play.circle.fill").font(.system(size:61)) }
                            Button { session.seek(session.position+10);scheduleHide() } label: { Image(systemName:"goforward.10").font(.system(size:29)) }.disabled(session.duration==0)
                        }.foregroundStyle(.white)
                            .padding(16).background(.black.opacity(0.25),in:Capsule())
                    }
                    Spacer()
                    bottomBar
                }.foregroundStyle(.white).transition(.opacity)
            }
        }.statusBarHidden(landscape)
            .animation(.easeInOut(duration:0.16),value:controls)
            .onAppear { session.start(); scheduleHide() }
            .onChange(of:session.playing) { playing in if playing { scheduleHide() } }
            .onChange(of:session.position) { position in
                if session.canSaveProgress,position>0,abs(position-lastReported)>=15 {
                    lastReported=position;onProgress(position,session.duration)
                }
            }
            .onChange(of:scenePhase) { phase in
                if phase != .active && session.canSaveProgress { onProgress(session.position,session.duration) }
            }
            .onDisappear {
                hideTask?.cancel()
                if session.canSaveProgress { onProgress(session.position,session.duration) }
                session.stop();if landscape { rotate(false) }
            }
    }
    private var topBar: some View {
        HStack(spacing:13) {
            Button {
                if landscape { rotate(false) }
                dismiss()
            } label: { Image(systemName:"xmark").font(.title3).frame(width:44,height:44) }
                .accessibilityLabel("关闭播放器")
            Text(playback.title).font(.headline).lineLimit(1)
            Spacer(minLength:0)
            Button { session.setQuality(!session.lowBandwidth);scheduleHide() } label: {
                Text(session.lowBandwidth ? "流畅":"自动").font(.caption.bold()).padding(7).background(.white.opacity(0.15),in:Capsule())
            }.accessibilityLabel("切换自适应画质")
            Menu {
                ForEach([Float(0.5),0.75,1,1.25,1.5,2],id:\.self) { rate in
                    Button(String(format:"%gx",rate)) { session.setSpeed(rate);scheduleHide() }
                }
                Button(fill ? "适应画面":"填充画面") { fill.toggle();scheduleHide() }
            } label: { Image(systemName:"ellipsis.circle").font(.title2).frame(width:36,height:44) }.accessibilityLabel("倍速与画面")
            Button { rotate(!landscape); scheduleHide() } label:{
                Image(systemName:landscape ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right").font(.system(size:21,weight:.semibold)).frame(width:44,height:44)
            }.accessibilityLabel(landscape ? "退出横屏":"横屏全屏")
        }.padding(.horizontal,10).background(.black.opacity(0.58))
    }
    private var bottomBar: some View {
        VStack(spacing:6) {
            HStack(spacing:9) {
                Text(format(scrubbing ? scrubTime : session.position)).monospacedDigit().font(.caption)
                Slider(value:Binding(get:{scrubbing ? scrubTime:min(session.position,max(session.duration,1))},set:{scrubTime=$0}),in:0...max(session.duration,1),onEditingChanged:{ editing in
                    if editing { scrubTime=session.position; scrubbing=true; hideTask?.cancel() }
                    else { session.seek(scrubTime); scrubbing=false; scheduleHide() }
                }).disabled(session.duration<=0).tint(.cyan)
                Text(session.duration>0 ? format(session.duration):"--:--").monospacedDigit().font(.caption)
            }
            if session.duration>0 {
                ProgressView(value:min(1,max(0,session.buffered/session.duration))).tint(.white.opacity(0.5)).accessibilityLabel("已缓冲进度")
            }
            HStack {
                Text(session.alternate ? "服务器代理":"当前线路").font(.caption).foregroundStyle(.secondary)
                Text(String(format:"%gx",session.speed)).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if session.slowNetwork {
                    Button("重试") { session.retry();scheduleHide() }.font(.caption.bold()).foregroundStyle(.cyan)
                }
                if playback.alternate != nil {
                    Button(session.alternate ? "切回直连":"备用线路") { session.swapRoute(); scheduleHide() }.font(.caption.bold()).foregroundStyle(.cyan)
                }
            }
        }.padding(.horizontal,16).padding(.bottom,13).padding(.top,10).background(.black.opacity(0.65))
    }
    private func format(_ seconds:Double)->String {
        guard seconds.isFinite,seconds>=0,seconds<Double(Int.max/2) else { return "--:--" }
        let value=Int(seconds)
        return value>=3600 ? String(format:"%d:%02d:%02d",value/3600,(value/60)%60,value%60) : String(format:"%02d:%02d",value/60,value%60)
    }
    private func scheduleHide() {
        hideTask?.cancel()
        guard controls else { return }
        hideTask=Task {
            try? await Task.sleep(nanoseconds:5_000_000_000)
            guard !Task.isCancelled,!scrubbing,session.playing,session.errorText==nil else { return }
            controls=false
        }
    }
    private func rotate(_ makeLandscape: Bool) {
        landscape=makeLandscape
        guard let scene=UIApplication.shared.connectedScenes.first(where:{$0.activationState == .foregroundActive}) as? UIWindowScene else { return }
        let root=scene.windows.first(where:{$0.isKeyWindow})?.rootViewController
        root?.setNeedsUpdateOfSupportedInterfaceOrientations()
        root?.presentedViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations:makeLandscape ? .landscapeRight : .portrait)) { _ in
            // A locked orientation is not a playback failure; the same layer remains visible.
        }
    }
}
