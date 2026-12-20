import SwiftUI
import AVFoundation
import QuartzCore
import UIKit

// The iPhone's canvas: the Mac's Canvas.swift on UIKit. Drawing happens in the Mac's
// coordinates (origin bottom left, y up), so every pen, ruler and label is the same picture;
// touches are mapped into the same space.

struct Monitor:UIViewRepresentable {
    @ObservedObject var deck:Player
    func makeUIView(context:Context)->FilmView{ FilmView(deck) }
    func updateUIView(_ view:FilmView,context:Context){ view.sync() }
    func sizeThatFits(_ size:ProposedViewSize,uiView:FilmView,context:Context)->CGSize?{
        guard let w=size.width,let h=size.height,w.isFinite,h.isFinite else{return nil}
        return CGSize(width:w,height:h)
    }
}

final class FilmView:UIView {
    let video=AVPlayerLayer()
    let drawing=Drawing()
    weak var player:Player?
    init(_ deck:Player) {
        super.init(frame:.zero)
        player=deck;layer.backgroundColor=rgb(0)
        video.videoGravity = .resizeAspect
        layer.addSublayer(video)
        drawing.deck=deck;addSubview(drawing)
        sync()
    }
    required init?(coder:NSCoder){fatalError()}
    override func layoutSubviews(){
        super.layoutSubviews()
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

final class Drawing:UIView {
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

    override init(frame:CGRect){
        super.init(frame:frame)
        isOpaque=false;backgroundColor = .clear;contentMode = .redraw
        isMultipleTouchEnabled=false
    }
    required init?(coder:NSCoder){fatalError()}

    private func syncRate(){
        guard let deck,let window else{return}
        let hz=window.windowScene?.screen.maximumFramesPerSecond ?? 60
        let rate=deck.previewRate.target(on:hz)
        guard rate != requestedHz || hz != displayHz else{return}
        requestedHz=rate;displayHz=hz
        let fps=Float(rate)
        link?.preferredFrameRateRange=CAFrameRateRange(minimum:fps,maximum:fps,preferred:fps)
        driver?.setDisplayRate(rate)
        fpsStart=0;frames=0;latency.removeAll(keepingCapacity:true)
    }
    private func presented(_ t:Double,_ attack:Double,metal:Bool){
        guard usesMetal==metal,let deck,deck.playing else{return}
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
    override func traitCollectionDidChange(_ previous:UITraitCollection?){
        super.traitCollectionDidChange(previous)
        resizeInk()
    }
    func resizeInk(){
        if usesMetal {
            fast?.resize(bounds,Double(window?.screen.scale ?? UIScreen.main.scale))
            fast?.surface.frame=bounds
            publish()
        }else{setNeedsDisplay()}
    }
    private var dragPage:Page?
    private var gripX:Double?
    private var pendingTap:DispatchWorkItem?
    private var isScrubbing=false
    private var touchStart=CGPoint.zero
    override func didMoveToWindow(){
        super.didMoveToWindow()
        link?.invalidate();link=nil;requestedHz=0
        if window == nil {driver?.submit(nil);driver=nil;usesMetal=false;fast?.surface.removeFromSuperlayer()}
        if window != nil {
            let display=CADisplayLink(target:self,selector:#selector(frameUpdate))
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
                fast.resize(bounds,Double(window?.screen.scale ?? UIScreen.main.scale))
                fast.surface.frame=bounds
                layer.addSublayer(fast.surface)
                if driver==nil {driver=InkDriver(fast,rate:requestedHz)}
            }else{driver?.submit(nil);fast?.surface.removeFromSuperlayer()}
            setNeedsDisplay()
        }
        link?.isPaused = usesMetal || !deck.playing
        if !deck.playing || changed {
            fpsStart=0;latency.removeAll(keepingCapacity:true)
            if deck.previewFPS>0 {DispatchQueue.main.async{[weak deck] in deck?.previewFPS=0}}
        }
        if usesMetal {publish()}else if !deck.playing || changed {setNeedsDisplay()}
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
    @objc func frameUpdate(){setNeedsDisplay()}
    override func draw(_ rect:CGRect){
        guard let deck=deck,let data=deck.data,let c=UIGraphicsGetCurrentContext() else{return}
        c.clear(bounds)
        guard !usesMetal else{return}
        // The Mac's NSView space: y up from the bottom edge.
        c.translateBy(x:0,y:bounds.height);c.scaleBy(x:1,y:-1)
        deck.look.draw(c,rect:bounds,time:deck.pictureTime,timeline:data,liveResponse:deck.liveSignal())
        if deck.playing {
            let time=CACurrentMediaTime()
            DispatchQueue.main.async{[weak self] in self?.presented(time,0,metal:false)}
        }
    }

    // MARK: Touch: the Mac's click, drag and double click.

    private func macPoint(_ touch:UITouch)->CGPoint {
        let p=touch.location(in:self)
        return CGPoint(x:p.x,y:bounds.height-p.y)
    }
    private static let doubleTap=0.3
    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?){
        guard let touch=touches.first,let p=deck,p.ready else{return}
        pendingTap?.cancel();gripX=nil
        if touch.tapCount==2{dragPage=nil;p.full.toggle();return}
        let point=macPoint(touch);touchStart=point
        let (u,_,lane,y,half)=p.look.geometry(bounds)
        let base=43*u
        if !p.look.openEnded && !p.look.video && !p.look.clean && p.look.progress && abs(point.y-base)<19*u {
            dragPage=Page(left:0,right:p.total)
        }else if abs(point.y-y)<=half+40*u {
            if p.look.scrollRate>0 {gripX=point.x}
            let whole=p.look.span == .glide && !p.look.pinned && !p.look.openEnded
            dragPage=whole ? Page(left:0,right:p.total):p.look.visible(p.now,p.total,lane/max(0.0001,u))
        }else {
            dragPage=nil
        }
        isScrubbing=false
    }
    private func seekTime(_ point:CGPoint,dragging:Bool)->Double?{
        guard let p=deck,let page=dragPage else{return nil}
        let (u,l,w,_,_)=p.look.geometry(bounds)
        guard u>0 else{return nil}
        if dragging,let gripX {
            return page.at(0.5+(gripX-point.x)/w)
        }
        return page.at(min(1,max(0,(point.x-l)/w)))
    }
    override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?){
        guard let touch=touches.first,let p=deck else{return}
        let point=macPoint(touch)
        // A little slop so a tap isn't read as a scrub.
        guard isScrubbing || hypot(point.x-touchStart.x,point.y-touchStart.y)>6 else{return}
        guard let time=seekTime(point,dragging:true) else{return}
        isScrubbing=true;p.scrub(time)
        setNeedsDisplay()
    }
    override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?){
        defer {dragPage=nil;gripX=nil;isScrubbing=false}
        guard let touch=touches.first,let player=deck,touch.tapCount<2 else{return}
        if isScrubbing {player.stopScrub();return}
        guard let time=seekTime(macPoint(touch),dragging:false) else{
            // Outside the lane: play or pause, unless a second tap makes it a double tap.
            let task=DispatchWorkItem{ [weak player] in player?.toggle() }
            pendingTap=task
            DispatchQueue.main.asyncAfter(deadline:.now()+Self.doubleTap,execute:task)
            return
        }
        let source=player.data?.url, title=player.title
        let task=DispatchWorkItem{ [weak player] in
            guard let player,player.ready,player.data?.url==source,player.title==title else{return}
            player.seek(time)
        }
        pendingTap=task
        DispatchQueue.main.asyncAfter(deadline:.now()+Self.doubleTap,execute:task)
    }
    override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?){
        if isScrubbing {deck?.stopScrub()}
        dragPage=nil;gripX=nil;isScrubbing=false
    }
}

struct Miniature:UIViewRepresentable{
    let pen:Pen,ink:CGColor,playing:Bool
    func makeUIView(context:Context)->Sample{Sample()}
    func updateUIView(_ view:Sample,context:Context){
        view.paused=playing
        if view.pen != pen || view.tint != ink {view.pen=pen;view.tint=ink;view.setNeedsDisplay()}
    }
}

final class Sample:UIView{
    private var display:CADisplayLink?
    var paused=false {didSet{display?.isPaused=paused}}
    private var phase=0.0
    override init(frame:CGRect){
        super.init(frame:frame)
        isOpaque=false;backgroundColor = .clear;contentMode = .redraw;isUserInteractionEnabled=false
    }
    required init?(coder:NSCoder){fatalError()}
    override func didMoveToWindow(){
        super.didMoveToWindow()
        display?.invalidate();display=nil
        if window != nil && !UIAccessibility.isReduceMotionEnabled {
            let timer=CADisplayLink(target:self,selector:#selector(step))
            timer.preferredFrameRateRange=CAFrameRateRange(minimum:12,maximum:24,preferred:20)
            timer.add(to:.main,forMode:.common);display=timer;timer.isPaused=paused
        }
    }
    @objc private func step(){
        guard window != nil,!isHidden else{return}
        phase=ProcessInfo.processInfo.systemUptime*1.3;setNeedsDisplay()
    }
    var pen:Pen = .wash
    var tint=rgb(0x191918)
    override func draw(_ rect:CGRect){
        guard let c=UIGraphicsGetCurrentContext() else{return}
        c.translateBy(x:0,y:bounds.height);c.scaleBy(x:1,y:-1)
        let w=bounds.width,y=bounds.midY
        let open=pen.id>=24 || pen == .wash
        pen.draw(c,x:w*(open ? 0.5:0.85),y:y,half:y-7,unit:w/(open ? 954:570),color:tint,back:rgb(0xF6F4F0),phase:phase+Double(pen.id)*0.71,weight:1.2,tail:0.97,ink:rgb(0x1B1B1A),mini:true,wide:true)
    }
}
