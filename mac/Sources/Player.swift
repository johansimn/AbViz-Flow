import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

private final class Ticket {
    let lock=NSLock()
    var stop=false
    func cancel(){lock.lock();stop=true;lock.unlock()}
    var cancelled:Bool{lock.lock();defer{lock.unlock()};return stop}
}

// A zero preference means no application ceiling. Resolve it against the
// player window's screen before passing a finite value to Core Animation.
enum PreviewRate:Int,CaseIterable {
    case maximum=0, fps120=120, fps60=60, fps30=30
    static let key="previewFramesPerSecond"
    var label:String { self == .maximum ? "∞ Max":"\(rawValue) fps" }
    func target(on display:Int)->Int {
        let current=display>0 ? display:60
        return self == .maximum ? current:min(rawValue,current)
    }
    static var saved:PreviewRate {
        PreviewRate(rawValue:UserDefaults.standard.integer(forKey:key)) ?? .maximum
    }
}

final class Player: ObservableObject {
    let av=AVPlayer()
    @Published var look=Look()
    @Published var cursorGroup=0
    @Published var tab="Cursors"
    @Published var title="Side A"
    @Published var data:Timeline?
    @Published var elapsed=0.0
    @Published var playing=false
    @Published var loop=true
    @Published var loading=false
    @Published var volume:Float=0.65
    @Published var manual=false
    @Published var full=false
    @Published var over=false
    @Published var sheet=false
    @Published var error:String?
    @Published var a=0.0
    @Published var b=0.0
    @Published var width="1920"
    @Published var height="1080"
    @Published var rate="120"
    @Published var previewRate=PreviewRate.saved {
        didSet {UserDefaults.standard.set(previewRate.rawValue,forKey:PreviewRate.key)}
    }
    @Published var previewFPS=0
    var displayDetail=""
    @Published var codec=MovieFormat.h264
    @Published var render:Double?
    @Published var result:URL?
    @Published var folder="~/Movies"
    @Published var name=""
    @Published var temporary=false
    private(set) var original:URL?
    private var estimate=BeatGrid(bpm:120,origin:0,confidence:0)
    private var token=Ticket()
    private var endToken:NSObjectProtocol?
    private var tick:Any?
    private var job:MovieJob?
    private var taps=[Double]()
    private var oldVolume:Float=0.65
    private var userSeek=false
    private var resume=false
    let remote=DeckLink()
    @Published var service:MusicSource?
    @Published var serviceMessage=""
    @Published var linkPanel=false
    /// iPhone: shows the Files picker (the Mac opens an NSOpenPanel instead).
    @Published var picking=false
    @Published var linkHint=false
    @Published var linkText=""
    private var linkTrack=""
    @Published var mirrorRequest:MirrorRequest?
    @Published var browserState=""
    @Published var visualOffset=0.0
    private let meter=LiveMeter()
    private let outputTitles=OutputTitles()
    private let localInfo=LocalNowPlaying()
    var renderBank:LiveBank? {linked && metering && !userSeek ? meter.bank:nil}
    @Published private(set) var pendingAudio=false
    @Published var linkAudio=true
    @Published var metering=false
    @Published var meterNote=""
    private var held:Response?
    private var lastHeard=0.0
    private var startedAt=0.0
    // Show measured sound separately from playback position. Never light
    // the audio indicator just because Spotify’s transport is advancing.
    var reactionStatus:String {
        if liveStatus != "Live"{return liveStatus}
        if look.response==0{return "React off"}
        return inputLabel
    }
    var activity:Double {
        guard reactionStatus=="Audio live",let r=held else{return 0}
        return min(1,0.27*r.energy+0.34*r.kick+0.23*r.snap+0.58*abs(r.punch))
    }
    var inputLabel:String{
        if !linked{return "Track audio"}
        if pendingAudio{return "Waiting for play"}
        if metering {
            if !playing && held != nil{return "Paused"}
            if lastHeard>0 && CACurrentMediaTime()-lastHeard<0.48{return "Audio live"}
            return CACurrentMediaTime()-startedAt>3 ? "No signal":"Listening…"
        }
        if service == .output{return "Audio unavailable"}
        return manual && look.timed ? "Beat grid":"Clock only"
    }
    func stopMeter(){
        outputTitles.stop()
        if service == .output {updateOutputTitle(nil)}
        pendingAudio=false;metering=false;meter.stop();meterNote="";held=nil;lastHeard=0;startedAt=0
    }
    func react(){
        guard let source=service else{return}
        if source == .output && metering {detach();return}
        if metering || pendingAudio {
            linkAudio=false;stopMeter();return
        }
        startListening(source)
    }
    private func startListening(_ source:MusicSource){
        if source != .output{linkAudio=true}
        pendingAudio=false;metering=true;startedAt=CACurrentMediaTime()
        meterNote=""
        if look.response==0{look.response=1}
        if source == .output {
            outputTitles.start{[weak self] in self?.updateOutputTitle($0)}
        }
        meter.start(source){[weak self] error in
            guard let self else{return}
            if let error {self.stopMeter();self.meterNote=error}
            else {
                self.startedAt=CACurrentMediaTime()
            }
        }
    }
    func retryAudio(){
        guard let source=service,metering else{return}
        stopMeter()
        startListening(source)
    }
    func liveSignal()->Response? {
        guard linked,ready else{return nil}
        if metering {
            if playing && !userSeek && live.advancing(ProcessInfo.processInfo.systemUptime) {
                if let signal=meter.bank?.signal(delay:max(0,-visualOffset/1000)) {
                    lastHeard=CACurrentMediaTime();held=signal
                }else if lastHeard>0 {held=held?.resting()}
            }
            if let held{return held}
        }
        if service != .output && manual && look.timed{return Response.beat(pictureTime-look.grid.origin,look.seconds)}
        return nil
    }
    private func resetMeterHistory(){
        held=nil;lastHeard=0;meter.bank?.clear();startedAt=CACurrentMediaTime()
    }
    private var mirror:Mirror?
    private var live=LiveClock()
    private var serial=0
    private var linkedGrids=[String:(BeatGrid,Int)]()
    private var trackKey:String {(service?.rawValue ?? "")+"|"+linkTrack}
    var pictureTime:Double {
        let position=now
        guard linked && !userSeek else{return position}
        return min(total,max(0,position+visualOffset/1000))
    }
    var liveStatus:String {
        if userSeek{return "Seeking"}
        if !playing{return "Paused"}
        return live.advancing(ProcessInfo.processInfo.systemUptime) ? "Live":"Waiting"
    }
    private func storeGrid(){
        guard service != .output,!linkTrack.isEmpty,manual else{return}
        if linkedGrids.count>=200{linkedGrids.removeAll()}
        linkedGrids[trackKey]=(look.grid,look.meter)
    }
    func snapshot()->MirrorSnapshot?{
        guard let service else{return nil}
        let at=ProcessInfo.processInfo.systemUptime
        let left=max(0,min(LiveClock.horizon,LiveClock.horizon-(at-live.sampleTime)))
        let moving=ready && !userSeek && playing && live.advancing(at)
        return MirrorSnapshot(service:service.rawValue,title:ready ? title:"",artist:look.artist,track:serial,
                     position:ready ? now:0,duration:look.openEnded ? 0:total,advancing:moving,playing:playing,
                     status:ready ? liveStatus:serviceMessage,
                     tempo:look.timed ? look.grid.bpm:nil,origin:look.timed ? look.grid.origin:nil,
                     meter:look.meter,remaining:moving ? left:0,levels:liveSignal(),input:inputLabel)
    }
    func stopMirror(){
        mirror?.stop();mirror=nil;browserState=""
    }
    func acceptMirror(withAudio:Bool=false){
        guard let r=mirrorRequest,!sheet,job==nil else{return}
        let withAudio = r.source == .output || withAudio
        mirrorRequest=nil;linkPanel=false
        if r.selection != nil || service != r.source || !ready {
            attach(r.source,link:r.selection,withAudio:withAudio)
        }else if withAudio {
            if !metering && !pendingAudio {
                if playing{startListening(r.source)}else{pendingAudio=true}
            }
        }else{stopMeter()}
        stopMirror()
        mirror=Mirror(r.session,snapshot:{[weak self] in self?.snapshot()},status:{[weak self] in self?.browserState=$0})
        mirror?.start()
    }
    func retryService(){
        guard let source=service else{return}
        guard source != .output else{return}
        serviceMessage="Connecting to "+source.rawValue+"…"
        remote.connect(source)
    }
    private var parked:(Timeline?,Double,Double,Double,Look,String,Bool,BeatGrid)?
    private var pulse:Timer?
    var linked:Bool{service != nil}
    var canExport:Bool{!linked && ready && !linkPanel}
    var total:Double{data?.duration ?? 0}
    var now:Double{
        if !playing || userSeek {return elapsed}
        if linked {
            return min(total,max(0,live.position(ProcessInfo.processInfo.systemUptime)))
        }
        let n=av.currentTime().seconds
        return n.isFinite ? min(total,max(0,n)):elapsed
    }
    var ready:Bool {data != nil && !loading && job==nil}
    var validated:(Int,Int)? {
        guard let w=Int(width),let h=Int(height),(16...8192).contains(w),(16...8192).contains(h),w%2==0,h%2==0 else{return nil}
        return (w,h)
    }
    var aspect:Double {
        if linked{return 16/9}
        if let (w,h)=validated{return Double(w)/Double(h)}
        return 16/9
    }
    var warning:String?{
        if validated==nil{return "Enter even dimensions between 16 and 8192."}
        if FrameRate(rate)==nil{return "Enter 1 to 240 fps, including fractions such as 60000/1001."}
        if codec.needsFFmpeg && FFmpeg.binary==nil{return "This codec needs FFmpeg. H.264 and ProRes are built in."}
        if b<=a || a<0 || b>total+0.000001{return "Set the clip inside the recording."}
        return nil
    }
    func attach(_ source:MusicSource,link:TrackLink?=nil,withAudio:Bool=false) {
        guard !sheet,job==nil else{return}
        if source == .output && (!withAudio || link != nil){return}
        storeGrid();stopMirror();stopMeter();mirrorRequest=nil
        linkPanel=false;linkText=""
        token.cancel();loading=false
        if !linked {
            pause();localInfo.clear()
            parked=(data,elapsed,a,b,look,title,manual,estimate)
        }
        remote.disconnect()
        pulse?.invalidate()
        linkHint=link != nil && link?.spotifyTrack==nil
        look.openEnded=false
        service=source;serviceMessage="Connecting to "+source.rawValue+"…"
        data=nil;elapsed=0;playing=false;userSeek=false;resume=false;a=0;b=0
        linkTrack="";live=LiveClock();taps=[];manual=false
        look.sourceName=source.rawValue;look.video=false;look.timed=false
        look.span = .glide
        look.title="";look.artist="";title=source.rawValue
        if source == .output {
            // Use a continuous session clock, independent of player metadata.
            // The meter alone supplies the energy and onsets. Quiet stays quiet.
            serviceMessage=""
            look.tracking = .scroll
            let start=ProcessInfo.processInfo.systemUptime
            observeOutput(start:start,at:start)
            startListening(.output)
            let timer=Timer(timeInterval:1.0/12.0,repeats:true){[weak self] _ in
                self?.observeOutput(start:start,at:ProcessInfo.processInfo.systemUptime)
            }
            RunLoop.main.add(timer,forMode:.common);pulse=timer
            return
        }
        remote.update={ [weak self] state in self?.receive(state) }
        remote.notice={ [weak self] message in self?.serviceMessage=message }
        linkAudio=withAudio
        pendingAudio=withAudio
        remote.connect(source,link:link)
        let timer=Timer(timeInterval:1.0/12.0,repeats:true){[weak self] _ in
            guard let p=self,p.linked,p.playing,!p.userSeek,!p.full else{return}
            let time=p.now
            if abs(time-p.elapsed)>0.001{p.elapsed=time}
        }
        RunLoop.main.add(timer,forMode:.common);pulse=timer
    }
    func updateOutputTitle(_ label:PlaybackTitle?) {
        guard service == .output else{return}
        let name=label?.title ?? "Mac audio"
        let subtitle=label.map { $0.artist.isEmpty ? "All apps":$0.artist } ?? "All apps"
        if title != name {title=name;look.title=name}
        if look.artist != subtitle {look.artist=subtitle}
    }
    func observeOutput(start:Double,at stamp:Double){
        guard service == .output,stamp>=start else{return}
        receive(DeckState(title:linkTrack.isEmpty ? "Mac audio":title,artist:linkTrack.isEmpty ? "All apps":look.artist,duration:0,position:stamp-start,
                          playing:true,timestamp:stamp,id:"output"))
    }
    func receive(_ state:DeckState) {
        guard let source=service else{return}
        guard !state.id.isEmpty, state.duration.isFinite, state.duration>=0, state.position.isFinite, state.position>=0, state.position<1e8, state.duration<1e8 else {
            if data != nil {
                storeGrid();resetMeterHistory();live=LiveClock();serial+=1;taps=[];manual=false;look.timed=false
                playing=false;elapsed=0;data=nil;linkTrack="";a=0;b=0
                userSeek=false;title=source.rawValue;look.title="";look.artist=""
            }
            return
        }
        guard state.timestamp.isFinite else{return}
        let change=linkTrack != state.id || title != state.title || state.artist != look.artist
        let unknown=state.duration==0
        let duration=unknown ? max(60,ceil(state.position/60)*60+60):state.duration
        if change || abs(total-duration)>0.01 || unknown != look.openEnded {
            if !linkTrack.isEmpty && change {linkHint=false}
            look.openEnded=unknown
            if unknown && !look.pinned {look.tracking = .scroll}
            if unknown{look.span = .glide}
            if change {
                storeGrid();resetMeterHistory();serial+=1
                look.scrollOrigin=0;linkTrack=state.id;title=state.title;look.title=state.title;look.artist=state.artist
                userSeek=false;live=LiveClock();taps=[];manual=false
                look.timed=false
                if look.span != .full {look.span = .glide}
                estimate=BeatGrid(bpm:state.bpm ?? 120,origin:0,confidence:state.bpm==nil ? 0:1)
                look.grid=estimate;look.timed=state.bpm != nil
                if let (saved,bars)=linkedGrids[trackKey] {
                    look.grid=saved;look.timed=true;look.meter=bars;manual=true
                }
            }
            // No streamed PCM or media asset in the timeline.
            data=Timeline(url:URL(string:"abviz-progress://desktop")!,frames:[],duration:duration)
            a=0;b=duration
        }
        if let bpm=state.bpm,estimate.bpm != bpm || estimate.confidence==0 {
            estimate=BeatGrid(bpm:bpm,origin:0,confidence:1)
            if !manual {look.grid=estimate;look.timed=true}
        }
        if !change && !userSeek && abs(live.position(state.timestamp)-state.position)>0.45 {resetMeterHistory()}
        guard !userSeek,live.observe(state.position,at:state.timestamp,playing:state.playing) else{return}
        if playing != state.playing{taps=[];playing=state.playing}
        if pendingAudio && playing && !metering {startListening(source)}
        let next=state.playing ? now:min(b,max(0,state.position))
        if elapsed != next && (source != .output || !full) {elapsed=next}
    }
    func detach(){
        guard linked else{return}
        storeGrid();stopMirror();stopMeter();live=LiveClock()
        remote.disconnect();pulse?.invalidate();pulse=nil
        service=nil;look.openEnded=false;linkHint=false;userSeek=false;playing=false;serviceMessage="";linkTrack=""
        if let (track,last,x,y,style,name,adjusted,grid)=parked{
            data=track;elapsed=last;a=x;b=y;title=name;manual=adjusted;estimate=grid
            look.span=style.span;look.video=style.video;look.scrollOrigin=style.scrollOrigin
            look.title=style.title;look.grid=style.grid;look.sourceName="";look.artist=style.artist;look.timed=true
            look.meter=style.meter
            parked=nil;taps=[]
        }else{data=nil}
    }
    func followLink(withAudio:Bool=false){
        guard let item=TrackLink(linkText) else{return}
        attach(item.source,link:item,withAudio:withAudio)
    }
    func start(){
        guard tick==nil else{return}
        av.volume=volume
        tick=av.addPeriodicTimeObserver(forInterval:CMTime(value:1,timescale:15),queue:.main){[weak self] _ in
            guard let self=self,!self.linked else{return}
            if self.av.currentItem?.status == .failed && self.playing{
                self.pause()
                self.error=self.av.currentItem?.error?.localizedDescription ?? "This file could not play."
            }
            if self.playing && !self.userSeek && !self.full {self.elapsed=self.now}
        }
        demo()
    }
    func demo(){
        if let url=Bundle.main.url(forResource:"Side A",withExtension:"wav"){open(url)}
    }
    func close(){
        detach();token.cancel();job?.cancel()
        if let tick=tick{av.removeTimeObserver(tick);self.tick=nil}
        releaseTrack()
    }
    func releaseTrack(){
        localInfo.clear();av.pause();playing=false;userSeek=false
        if let o=endToken {NotificationCenter.default.removeObserver(o);endToken=nil}
        av.replaceCurrentItem(with:nil)
        if let d=data,d.url.isFileURL,d.url != original{try? FileManager.default.removeItem(at:d.url)}
        data=nil
    }
    func select(){
        #if os(macOS)
        guard !sheet,!linkPanel,render==nil,let win=NSApp.mainWindow ?? NSApp.windows.first(where:{$0.canBecomeMain}) else{return}
        let picker=NSOpenPanel()
        picker.message="Choose a song or a video with audio"
        picker.canChooseDirectories=false
        picker.beginSheetModal(for:win){ [weak self] result in
            if result == .OK,let url=picker.url {self?.open(url)}
        }
        #else
        guard !sheet,!linkPanel,render==nil else{return}
        picking=true
        #endif
    }
    func open(_ url:URL){
        guard url.isFileURL,job==nil,!sheet,!linkPanel else{return}
        detach();pause();token.cancel();let request=Ticket();token=request;loading=true;error=nil
        DispatchQueue.global(qos:.userInitiated).async{
            do{
                let track=try FFmpeg.open(url,cancelled:{request.cancelled})
                let estimated=BeatGrid.estimate(track)
                let asset=AVURLAsset(url:url)
                let label=PlaybackTitle.file(asset)
                let video=asset.tracks(withMediaType:.video).first
                var size=CGSize(width:1920,height:1080)
                let hasVideo=video != nil && asset.isPlayable && !["mp3","flac","m4a","wav","aif","aiff","ogg","opus"].contains(url.pathExtension.lowercased())
                if hasVideo,let video=video{
                    let rect=CGRect(origin:.zero,size:video.naturalSize).applying(video.preferredTransform)
                    if rect.width>0 && rect.height>0 {size=rect.size}
                }
                DispatchQueue.main.async{[weak self] in
                    guard let self=self,!request.cancelled else{
                        if track.url != url{try? FileManager.default.removeItem(at:track.url)}
                        return
                    }
                    self.releaseTrack()
                    self.estimate=estimated;self.manual=false;self.look.grid=estimated
                    self.look.scrollOrigin=0;self.look.video=hasVideo;self.title=label.title;self.look.artist=label.artist
                    self.look.title=self.title;self.taps=[]
                    self.a=0;self.b=track.duration;self.elapsed=0
                    self.width=String(max(16,min(8192,Int(size.width/2)*2)))
                    self.height=String(max(16,min(8192,Int(size.height/2)*2)))
                    self.original=url;self.data=track
                    let item=AVPlayerItem(url:hasVideo ? url:track.url)
                    self.av.replaceCurrentItem(with:item)
                    self.endToken=NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:item,queue:.main){[weak self]_ in
                        guard let self=self,!self.linked,!self.userSeek,self.playing else{return}
                        if self.loop{self.seek(self.a);self.av.play()}
                        else{self.pause();self.elapsed=self.b}
                    }
                    self.loading=false
                }
            }catch{
                DispatchQueue.main.async{[weak self] in
                    if !request.cancelled{self?.loading=false;self?.error=error.localizedDescription}
                }
            }
        }
    }
    func pause(){
        elapsed=now;av.pause();playing=false;resume=false;localInfo.publish(self)
    }
    func toggle(){
        guard ready,service != .output else{return}
        if linked {remote.toggle();return}
        if playing{pause();return}
        if elapsed<a || elapsed>=b-0.0001 {seek(a)}
        playing=true;av.play();localInfo.publish(self)
    }
    func gain(_ v:Float){volume=v;av.volume=v}
    func mute(){
        if volume>0{oldVolume=volume;gain(0)}else{gain(oldVolume)}
    }
    func seek(_ t:Double){
        guard service != .output,data != nil,t.isFinite else{return}
        elapsed=min(b,max(a,t))
        if linked {
            taps=[];resetMeterHistory();live.seek(to:elapsed,at:ProcessInfo.processInfo.systemUptime,playing:playing)
            remote.seek(elapsed);return
        }
        if !userSeek {localInfo.publish(self)}
        av.seek(to:CMTime(seconds:elapsed,preferredTimescale:60000),toleranceBefore:.zero,toleranceAfter:.zero)
    }
    func scrub(_ t:Double){
        if linked {
            guard service != .output,data != nil,t.isFinite else{return}
            userSeek=true;elapsed=min(b,max(a,t));return
        }
        if !userSeek{resume=playing;av.pause();userSeek=true}
        seek(t)
    }
    func stopScrub(){
        guard userSeek else{return}
        userSeek=false
        if linked {seek(elapsed);return}
        if resume {
            if elapsed>=b && !loop {playing=false}
            else {if elapsed>=b{seek(a)};av.play()}
        }
        resume=false;localInfo.publish(self)
    }
    func bounds(_ x:Double,_ y:Double) {
        guard !linked,x.isFinite,y.isFinite,total>0 else{return}
        let minSpan=min(0.05,total)
        a=min(max(0,x),total-minSpan)
        b=min(total,max(a+minSpan,y))
        av.currentItem?.forwardPlaybackEndTime=b>=total ? .invalid:CMTime(seconds:b,preferredTimescale:48000)
        if elapsed<a || elapsed>=b {seek(a)}
    }
    func jump(_ dir:Int){
        if !look.timed {seek(now+Double(dir)*5);return}
        let beat=(now-look.grid.origin)/look.seconds
        let n=dir>0 ? floor(beat+0.01)+1:ceil(beat-0.01)-1
        seek(look.grid.origin+n*look.seconds)
    }
    func tempo(_ x:Double){
        guard x.isFinite else{return}
        look.grid.bpm=max(20,min(400,x));manual=true;look.timed=true
    }
    func align(_ x:Double){
        guard x.isFinite else{return}
        look.grid.origin=min(total,max(0,x));manual=true;look.timed=true
    }
    func tap(){
        let follows=linked && playing
        let now=follows ? self.now:ProcessInfo.processInfo.systemUptime
        if let prev=taps.last {
            if now-prev>3.1 || now<prev{taps=[]}
            else if now-prev<0.12{return}
        }
        taps.append(now);if taps.count>9{taps.removeFirst()}
        if taps.count>=2 {
            tempo((Double(taps.count-1)*6000/(now-taps[0])).rounded()/100)
            if follows {
                let period=look.seconds
                let mean=taps.enumerated().reduce(0.0){$0+$1.element-Double($1.offset)*period}/Double(taps.count)
                // The first tap establishes beat one. Later taps refine the tempo.
                let base=look.grid.origin
                if taps.count==2{align(mean)}
                else {
                    let beat=mean+Double(taps.count-1)*period
                    let step=((beat-base)/period).rounded()
                    align(beat-step*period)
                }
            }
        }
    }
    func resetTiming(){
        linkedGrids[trackKey]=nil
        look.grid=estimate;manual=false;taps=[];look.timed = !linked || estimate.confidence>0
        if linked {
            look.span = .glide
        }
    }
    func exportPanel(){
        guard canExport,!sheet else{return}
        pause();result=nil;name=String(title.prefix(32))+" - "+look.pen.title;sheet=true
    }
    func browse(){
        #if os(macOS)
        guard let win=NSApp.keyWindow else{return}
        let p=NSOpenPanel();p.canChooseFiles=false;p.canChooseDirectories=true;p.prompt="Use folder"
        p.beginSheetModal(for:win){[weak self] response in
            if response == .OK,let url=p.url {self?.folder=url.path}
        }
        #endif
    }
    var quitting=false
    func cancel(){job?.cancel()}
    func save(_ quick:Bool){
        guard canExport,let timeline=data,let fps=FrameRate(rate),let (w,h)=validated,warning==nil else{return}
        do {
            let fm=FileManager.default
            let path=(folder as NSString).expandingTildeInPath
            guard quick || path.hasPrefix("/") else{throw VizError("Choose an existing folder.")}
            let dir=quick ? fm.temporaryDirectory.appendingPathComponent("Playhead-"+UUID().uuidString,isDirectory:true):URL(fileURLWithPath:path,isDirectory:true)
            if quick || folder=="~/Movies"{try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])}
            var isDir:ObjCBool=false
            guard fm.fileExists(atPath:dir.path,isDirectory:&isDir),isDir.boolValue,fm.isWritableFile(atPath:dir.path) else{throw VizError("Choose an existing folder with write access.")}
            var stem=String(name.filter{$0 != "/" && $0 != ":" && !$0.isNewline}.prefix(56)).trimmingCharacters(in:.whitespacesAndNewlines)
            if stem.lowercased().hasSuffix("."+codec.ext){stem=String(stem.dropLast(codec.ext.count+1))}
            if stem.isEmpty || stem.hasPrefix("."){stem="Playhead"}
            var url=dir.appendingPathComponent(stem+"."+codec.ext),index=2
            while fm.fileExists(atPath:url.path){url=dir.appendingPathComponent(stem+" (\(index))."+codec.ext);index+=1}
            let task=MovieJob(),start=a,end=b,style=look,format=codec,source=original,output=url
            temporary=quick;job=task;render=0;result=nil
            DispatchQueue.global(qos:.userInitiated).async{
                let res=Result{try task.run(timeline:timeline,look:style,width:w,height:h,fps:fps,format:format,start:start,end:end,output:output,original:source,exclusive:true){f in
                    DispatchQueue.main.async{[weak self] in if self?.job === task {self?.render=f}}
                }}
                DispatchQueue.main.async{[weak self] in
                    guard let self=self else{return}
                    self.job=nil;self.render=nil
                    #if os(macOS)
                    if self.quitting {self.close();NSApp.reply(toApplicationShouldTerminate:true);return}
                    #endif
                    switch res {
                    case .success:self.result=output
                    case .failure(let e):if !(e is CancellationError){self.error=e.localizedDescription}
                    }
                }
            }
        }catch{self.error=error.localizedDescription}
    }
}
