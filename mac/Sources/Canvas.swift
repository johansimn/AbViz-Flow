#if os(macOS)
import SwiftUI
import AVFoundation
import QuartzCore

struct Monitor:NSViewRepresentable {
    @ObservedObject var deck:Player
    func makeNSView(context:Context)->FilmView{ FilmView(deck) }
    func updateNSView(_ view:FilmView,context:Context){ view.sync() }
    func sizeThatFits(_ size:ProposedViewSize,nsView:FilmView,context:Context)->CGSize?{
        guard let w=size.width,let h=size.height,w.isFinite,h.isFinite else{return nil}
        return CGSize(width:w,height:h)
    }
}
final class FilmView:NSView {
    let video=AVPlayerLayer()
    let drawing=Drawing()
    weak var player:Player?
    init(_ deck:Player) {
        super.init(frame:.zero)
        player=deck;wantsLayer=true;layer?.backgroundColor=rgb(0)
        video.videoGravity = .resizeAspect
        layer?.addSublayer(video)
        drawing.deck=deck;drawing.wantsLayer=true;addSubview(drawing)
        sync()
    }
    required init?(coder:NSCoder){fatalError()}
    override func layout(){
        super.layout()
        CATransaction.begin();CATransaction.setDisableActions(true)
        video.frame=bounds;drawing.frame=bounds;CATransaction.commit()
        drawing.resizeInk()
    }
    func sync(){
        guard let p=player else{return}
        if p.look.video{if video.player !== p.av{video.player=p.av}}
        else if video.player != nil {video.player=nil}
        drawing.refresh()
    }
}
final class Drawing:NSView {
    weak var deck:Player?
    private var link:CADisplayLink?
    private lazy var fast:FastInk? = {
        guard let engine=FastInk() else{return nil}
        engine.didPresent={ [weak self] t,a in self?.presented(t,a,metal:true) }
        return engine
    }()
    private var driver:InkDriver?
    private var usesMetal=false
    private var fpsStart=0.0,frames=0
    private var lastAttack=0.0
    private var latency=[(at:Double,ms:Double)]()
    private var requestedHz=0
    private var displayHz=0
    private func syncRate(){
        guard let deck,let window else{return}
        let hz=window.screen?.maximumFramesPerSecond ?? NSScreen.main?.maximumFramesPerSecond ?? 60
        let rate=deck.previewRate.target(on:hz)
        guard rate != requestedHz || hz != displayHz else{return}
        requestedHz=rate;displayHz=hz
        let fps=Float(rate)
        link?.preferredFrameRateRange=CAFrameRateRange(minimum:fps,maximum:fps,preferred:fps)
        driver?.setDisplayRate(rate)
        fpsStart=0;frames=0;latency.removeAll(keepingCapacity:true)
    }
    @objc private func screenChanged(_ note:Notification){
        syncRate()
        resizeInk()
    }
    private func presented(_ t:Double,_ attack:Double,metal:Bool){
        guard usesMetal==metal,let deck,deck.playing else{return}
        // Only the first presented drawable containing each new hit counts.
        // No PCM, metadata or timing history is written to disk.
        if attack>lastAttack,attack<=t {
            lastAttack=attack
            latency.append((t,(t-attack)*1000))
        }
        if fpsStart==0 || t-fpsStart>2 || t<fpsStart {fpsStart=t;frames=0;return}
        frames+=1
        if t-fpsStart>=1 {
            let fps=Int((Double(frames)/(t-fpsStart)).rounded())
            latency.removeAll{$0.at<t-8}
            let ms=latency.map{$0.ms}.sorted()
            let kind=metal ? "Metal presentations":"Canvas draws"
            var detail=kind+" · Target "+String(requestedHz)+" fps · Display up to "+String(displayHz)+" Hz"
            if !ms.isEmpty && deck.metering && deck.look.beatLock && deck.visualOffset==0 {
                let median=(ms[ms.count/2]+ms[(ms.count-1)/2])/2
                detail+=" · "+String(ms.count)+" hits over 8 s · "+String(Int(median.rounded()))+" ms median from audio callback to first displayed frame"
            }
            deck.displayDetail=detail
            if deck.previewFPS != fps {deck.previewFPS=fps}
            fpsStart=t;frames=0
        }
    }
    override func viewDidChangeBackingProperties(){
        super.viewDidChangeBackingProperties()
        resizeInk()
    }
    func resizeInk(){
        if usesMetal {
            fast?.resize(bounds,Double(window?.backingScaleFactor ?? 1))
            publish()
        }else{needsDisplay=true}
    }
    private var dragPage:Page?
    private var gripX:Double?
    private var pendingClick:DispatchWorkItem?
    private var isScrubbing=false
    override var isOpaque:Bool {false}
    override func viewDidMoveToWindow(){
        link?.invalidate();link=nil;requestedHz=0
        let notifications=NotificationCenter.default
        notifications.removeObserver(self,name:NSWindow.didChangeScreenNotification,object:nil)
        notifications.removeObserver(self,name:NSApplication.didChangeScreenParametersNotification,object:nil)
        if window == nil {driver?.submit(nil);driver=nil;usesMetal=false;fast?.surface.removeFromSuperlayer()}
        if let window {
            notifications.addObserver(self,selector:#selector(screenChanged(_:)),name:NSWindow.didChangeScreenNotification,object:window)
            notifications.addObserver(self,selector:#selector(screenChanged(_:)),name:NSApplication.didChangeScreenParametersNotification,object:nil)
            let display=displayLink(target:self,selector:#selector(frameUpdate))
            display.add(to:.main,forMode:.common)
            link=display;refresh()
        }
    }
    func refresh(){
        guard let deck,window != nil else{return}
        syncRate()
        let show=deck.ready && deck.look.clean && deck.look.pinned && !deck.look.video && fast?.failed==false
        let changed=usesMetal != show
        usesMetal=show
        if changed {
            if show,let fast {
                fast.resize(bounds,Double(window?.backingScaleFactor ?? 1))
                layer?.addSublayer(fast.surface)
                if driver==nil {driver=InkDriver(fast,rate:requestedHz)}
            }else{driver?.submit(nil);fast?.surface.removeFromSuperlayer()}
            needsDisplay=true
        }
        link?.isPaused = usesMetal || !deck.playing
        if !deck.playing || changed {
            fpsStart=0;latency.removeAll(keepingCapacity:true)
            if deck.previewFPS>0 {DispatchQueue.main.async{[weak deck] in deck?.previewFPS=0}}
        }
        if usesMetal {publish()}else if !deck.playing || changed {needsDisplay=true}
    }
    private var activeTrack=""
    private func publish(){
        guard let deck,let data=deck.data,let driver else{return}
        let active=deck.playing && (!deck.linked || deck.liveStatus=="Live")
        if activeTrack != deck.title || !deck.metering || !deck.look.beatLock || deck.visualOffset != 0 {
            activeTrack=deck.title;latency.removeAll(keepingCapacity:true)
        }
        let signal=deck.liveSignal()
        driver.submit(InkPlayback(look:deck.look,data:data,time:deck.pictureTime,playing:active,
            clock:deck.linked ? nil:deck.av.currentItem?.timebase,bank:deck.renderBank,signal:signal,
            delay:max(0,-deck.visualOffset/1000),sampledAt:CACurrentMediaTime()))
    }
    @objc func frameUpdate(){needsDisplay=true}
    override func draw(_ dirtyRect:NSRect){
        guard let deck=deck,let data=deck.data,let c=NSGraphicsContext.current?.cgContext else{return}
        c.clear(bounds)
        guard !usesMetal else{return}
        deck.look.draw(c,rect:bounds,time:deck.pictureTime,timeline:data,liveResponse:deck.liveSignal())
        if deck.playing {
            let time=CACurrentMediaTime()
            DispatchQueue.main.async{[weak self] in self?.presented(time,0,metal:false)}
        }
    }
    override func mouseDown(with e:NSEvent){
        guard let p=deck,p.ready else{return}
        pendingClick?.cancel();gripX=nil
        if e.clickCount==2{dragPage=nil;window?.toggleFullScreen(nil);return}
        let point=convert(e.locationInWindow,from:nil)
        let (u,_,lane,y,half)=p.look.geometry(bounds)
        let base=43*u
        if !p.look.openEnded && !p.look.video && !p.look.clean && p.look.progress && abs(point.y-base)<19*u {
            dragPage=Page(left:0,right:p.total)
        }else if abs(point.y-y)<=half+40*u {
            if p.look.scrollRate>0 {gripX=point.x}
            let whole=p.look.span == .glide && !p.look.pinned && !p.look.openEnded
            dragPage=whole ? Page(left:0,right:p.total):p.look.visible(p.now,p.total,lane/max(0.0001,u))
        }else {
            let task=DispatchWorkItem{ [weak p] in p?.toggle() }
            pendingClick=task
            DispatchQueue.main.asyncAfter(deadline:.now()+NSEvent.doubleClickInterval,execute:task)
            return
        }
        isScrubbing=false
    }
    private func seekTime(_ e:NSEvent)->Double?{
        guard let p=deck,let page=dragPage else{return nil}
        let (u,l,w,_,_)=p.look.geometry(bounds)
        guard u>0 else{return nil}
        let point=convert(e.locationInWindow,from:nil)
        if e.type == .leftMouseDragged,let gripX {
            return page.at(0.5+(gripX-point.x)/w)
        }
        return page.at(min(1,max(0,(point.x-l)/w)))
    }
    override func mouseDragged(with e:NSEvent){
        guard let p=deck,let time=seekTime(e) else{return}
        isScrubbing=true;p.scrub(time)
        needsDisplay=true
    }
    override func mouseUp(with e:NSEvent){
        defer {dragPage=nil;gripX=nil;isScrubbing=false}
        guard let player=deck,let time=seekTime(e) else{return}
        if isScrubbing {player.stopScrub();return}
        let source=player.data?.url, title=player.title
        let task=DispatchWorkItem{ [weak player] in
            guard let player,player.ready,player.data?.url==source,player.title==title else{return}
            player.seek(time)
        }
        pendingClick=task
        DispatchQueue.main.asyncAfter(deadline:.now()+NSEvent.doubleClickInterval,execute:task)
    }
}

struct Miniature:NSViewRepresentable{
    let pen:Pen,ink:CGColor,playing:Bool
    func makeNSView(context:Context)->Sample{Sample()}
    func updateNSView(_ view:Sample,context:Context){
        view.paused=playing
        if view.pen != pen || view.tint != ink {view.pen=pen;view.tint=ink;view.needsDisplay=true}
    }
}
final class Sample:NSView{
    private var display:CADisplayLink?
    var paused=false {didSet{display?.isPaused=paused}}
    private var phase=0.0
    override func viewDidMoveToWindow(){
        display?.invalidate();display=nil
        if window != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let timer=displayLink(target:self,selector:#selector(step))
            timer.preferredFrameRateRange=CAFrameRateRange(minimum:12,maximum:24,preferred:20)
            timer.add(to:.main,forMode:.common);display=timer;timer.isPaused=paused
        }
    }
    @objc private func step(){
        if !visibleRect.isEmpty && window?.occlusionState.contains(.visible)==true {
            phase=ProcessInfo.processInfo.systemUptime*1.3;needsDisplay=true
        }
    }
    var pen:Pen = .wash
    var tint=rgb(0x191918)
    override func hitTest(_ point:NSPoint)->NSView?{nil}
    override func draw(_ dirtyRect:NSRect){
        guard let c=NSGraphicsContext.current?.cgContext else{return}
        let w=bounds.width,y=bounds.midY
        let open=pen.id>=24 || pen == .wash
        pen.draw(c,x:w*(open ? 0.5:0.85),y:y,half:y-7,unit:w/(open ? 954:570),color:tint,back:rgb(0xF6F4F0),phase:phase+Double(pen.id)*0.71,weight:1.2,tail:0.97,ink:rgb(0x1B1B1A),mini:true,wide:true)
    }
}
#endif
