#if os(macOS)
import AppKit
#else
import Foundation
#endif

enum MusicSource:String, CaseIterable, Identifiable {
    #if os(macOS)
    case spotify = "Spotify", apple = "Apple Music", output = "All Mac audio"
    #else
    // iPhone apps can't hear each other: the room, through the microphone.
    case spotify = "Spotify", apple = "Apple Music", output = "Microphone"
    #endif
    static let players:[Self] = [.spotify,.apple]
    var id:Self { self }
    var bundleID:String { self == .spotify ? "com.spotify.client" : (self == .apple ? "com.apple.Music":"") }
}

/// The application only accepts known catalog routes. Never pass a pasted
/// scheme, arbitrary query parameter, credentials or a redirect to Launch Services.
struct TrackLink {
    let source:MusicSource
    let url:URL
    let nativeURL:URL
    var spotifyTrack:String? {
        source == .spotify && nativeURL.absoluteString.hasPrefix("spotify:track:") ? nativeURL.absoluteString : nil
    }

    init?(_ raw:String) {
        let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard text.utf8.count<=4096, !text.isEmpty,
              text.rangeOfCharacter(from:.controlCharacters)==nil, !text.contains("\\") else{return nil}
        var input=text
        if text.lowercased().hasPrefix("spotify:") {
            let parts=text.components(separatedBy:":")
            guard parts.count==3,parts[1].range(of:"^[a-z]+$",options:.regularExpression) != nil,
                  parts[2].range(of:"^[0-9A-Za-z]{22}$",options:.regularExpression) != nil else{return nil}
            input="https://open.spotify.com/\(parts[1])/\(parts[2])"
        } else if text.hasPrefix("open.spotify.com/") || text.hasPrefix("music.apple.com/") {
            input="https://"+text
        }
        guard var parts=URLComponents(string:input), let host=parts.host?.lowercased(),
              let scheme=parts.scheme?.lowercased(),parts.port==nil,parts.user==nil,parts.password==nil else{return nil}
        var path=parts.path.split(separator:"/").map(String.init)
        guard !path.contains(".."),!path.contains("."),parts.path.rangeOfCharacter(from:.controlCharacters)==nil else{return nil}
        if host=="open.spotify.com" && scheme=="https" {
            if let first=path.first, first.range(of:"^intl-[a-zA-Z-]{2,9}$",options:.regularExpression) != nil {path.removeFirst()}
            if path.first=="embed" {path.removeFirst()}
            guard path.count==2,["track","album","playlist"].contains(path[0]),
                  path[1].range(of:"^[0-9A-Za-z]{22}$",options:.regularExpression) != nil,
                  let publicURL=URL(string:"https://open.spotify.com/\(path[0])/\(path[1])"),
                  let native=URL(string:"spotify:\(path[0]):\(path[1])") else{return nil}
            source = .spotify
            url=publicURL
            nativeURL=native
        } else if host=="music.apple.com" && ["https","music","musics"].contains(scheme) {
            var storefront=[String]()
            if let region=path.first,region.range(of:"^[A-Za-z]{2}$",options:.regularExpression) != nil {
                storefront=[path.removeFirst().lowercased()]
            }
            guard (2...3).contains(path.count),["album","song","playlist"].contains(path[0]),let key=path.last else{return nil}
            let pattern=path[0]=="playlist" ? "^pl\\.[0-9A-Za-z._-]{2,120}$" : "^[0-9]{1,20}$"
            guard key.range(of:pattern,options:.regularExpression) != nil else{return nil}
            let songs=parts.queryItems?.filter{$0.name=="i"} ?? []
            if !songs.isEmpty {
                guard songs.count==1,path[0]=="album",let song=songs[0].value,
                      song.range(of:"^[0-9]{1,20}$",options:.regularExpression) != nil else{return nil}
            }
            parts=URLComponents()
            parts.host=host;parts.scheme="https";parts.path="/"+(storefront+path).joined(separator:"/")
            if !songs.isEmpty {parts.queryItems=songs}
            guard let publicURL=parts.url else{return nil}
            parts.scheme="musics"
            guard let native=parts.url else{return nil}
            source = .apple
            url=publicURL
            nativeURL=native
        } else {return nil}
    }
}

// A web handoff only prefills the form. Playback and Automation always
// require a separate action in this app, even for a valid track URL.
enum WebHandoff {
    static func selection(_ url:URL)->String? {
        guard let p=URLComponents(url:url,resolvingAgainstBaseURL:false),
              p.scheme=="abviz-flow",p.host=="link",p.user==nil,p.password==nil,
              p.port==nil,p.path.isEmpty,p.fragment==nil else{return nil}
        guard let items=p.queryItems else{return ""}
        guard items.count==1,items[0].name=="url",let text=items[0].value,
              let link=TrackLink(text) else{return nil}
        return link.url.absoluteString
    }
}

struct DeckState {
    let title:String
    let artist:String
    let duration:Double
    let position:Double
    let playing:Bool
    let timestamp:Double
    let id:String
    var bpm:Double? = nil
    static var empty:Self {
        Self(title:"",artist:"",duration:0,position:0,playing:false,timestamp:ProcessInfo.processInfo.systemUptime,id:"")
    }
}

#if os(macOS)
// Apple Events to Spotify and Music. The iPhone's DeckLink is in ios/Sources/PhoneDeck.swift.
private typealias Event = NSAppleEventDescriptor
private func fourCC(_ key:String)->UInt32 {
    key.utf8.reduce(UInt32(0)){($0<<8) | UInt32($1)}
}

/// Each request addresses one running process. A polling read cannot relaunch
/// either application. The dictionary keys come from Music.sdef and Spotify.sdef.
final class DeckEndpoint {
    typealias Exchange=(NSAppleEventDescriptor)throws->NSAppleEventDescriptor
    private let source:MusicSource
    private let target:Event
    private let exchange:Exchange
    private var previous:DeckState?
    private var metadataTime = -Double.infinity

    init(_ source:MusicSource,pid:pid_t,exchange:@escaping Exchange = {
        try $0.sendEvent(options:[.waitForReply,.canInteract],timeout:1.2)
    }) {
        self.source=source
        target=Event(processIdentifier:pid)
        self.exchange=exchange
    }

    private func property(_ name:String,in parent:Event?=nil)throws->Event {
        let item=Event.record()
        item.setDescriptor(Event(typeCode:fourCC("prop")),forKeyword:fourCC("want"))
        item.setDescriptor(Event(enumCode:fourCC("prop")),forKeyword:fourCC("form"))
        item.setDescriptor(Event(typeCode:fourCC(name)),forKeyword:fourCC("seld"))
        item.setDescriptor(parent ?? .null(),forKeyword:fourCC("from"))
        guard let ref=item.coerce(toDescriptorType:fourCC("obj ")) else{throw NSError(domain:NSOSStatusErrorDomain,code:-1700)}
        return ref
    }

    @discardableResult
    private func send(_ suite:String,_ command:String,object:Event?=nil,value:Event?=nil)throws->Event {
        let event=Event(eventClass:fourCC(suite),eventID:fourCC(command),targetDescriptor:target,returnID:-1,transactionID:0)
        if let object {event.setParam(object,forKeyword:fourCC("----"))}
        if let value {event.setParam(value,forKeyword:fourCC("data"))}
        let reply=try exchange(event)
        if let code=reply.paramDescriptor(forKeyword:fourCC("errn"))?.int32Value,code != 0 {
            throw NSError(domain:NSOSStatusErrorDomain,code:Int(code))
        }
        return reply.paramDescriptor(forKeyword:fourCC("----")) ?? .null()
    }

    private func read(_ key:String,track:Bool=false)throws->Event {
        let field=try property(key,in:track ? property("pTrk"):nil)
        return try send("core","getd",object:field)
    }
    private func text(_ key:String,track:Bool=true)throws->String {
        let value=try read(key,track:track)
        guard value.descriptorType != fourCC("null"),value.descriptorType != fourCC("type") else{return ""}
        return value.stringValue?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
    }
    func open(_ link:TrackLink)throws {
        guard source == .spotify,let uri=link.spotifyTrack else{return}
        try send("spfy","PCtx",object:Event(string:uri))
        previous=nil
    }
    func toggle()throws{try send(source == .spotify ? "spfy":"hook","PlPs")}
    func skip(_ direction:Int)throws{
        guard direction != 0 else{return}
        try send(source == .spotify ? "spfy":"hook",direction>0 ? "Next":"Prev")
        previous=nil
    }
    func seek(_ seconds:Double)throws{
        guard seconds.isFinite else{return}
        try send("core","setd",object:property("pPos"),value:Event(double:max(0,seconds)))
    }

    // Music can report the clock of a catalog stream without a scriptable
    // library track. Only missing metadata is optional. Propagate access,
    // transport and cancellation failures to the session.
    private func musicField<T>(_ fallback:T,_ query:()throws->T)throws->T {
        do{return try query()}
        catch {
            if error is CancellationError || [-1743,-1744,-10004,-128,-600,-609,-1712].contains((error as NSError).code){throw error}
            return fallback
        }
    }

    func sample()throws->DeckState {
        let mode=try read("pPlS")
        let state=mode.descriptorType==fourCC("type") ? mode.typeCodeValue:mode.enumCodeValue
        if state==fourCC("kPSS") || state==0 {previous=nil;return .empty}
        let playing=state==fourCC("kPSP") || state==fourCC("kPSF")
        // Some streaming catalog items have no persistent library ID.
        let nativeID=try musicField(""){try text(source == .spotify ? "ID  ":"pPIS")}
        let key=source == .apple && nativeID.allSatisfy({$0=="0"}) ? "":nativeID
        let before=ProcessInfo.processInfo.systemUptime
        let raw=try read("pPos")
        let stamp=(before+ProcessInfo.processInfo.systemUptime)/2
        let seconds=raw.doubleValue
        guard raw.descriptorType != fourCC("null"),raw.descriptorType != fourCC("type"),seconds.isFinite else{previous=nil;return .empty}
        var info=previous
        if key.isEmpty || info?.id != key || stamp-metadataTime>1.5 || seconds+0.3<(info?.position ?? 0) {
            let title:String,artist:String,duration:Double
            var bpm:Double?
            if source == .apple && (state==fourCC("kPSP") || state==fourCC("kPSp")) {
                var name=try musicField(""){try text("pnam")}
                if name.isEmpty {name=try musicField(""){try text("pStT",track:false)}}
                title=name.isEmpty ? source.rawValue:name
                artist=try musicField(""){try text("pArt")}
                let length=try musicField(0.0){try read("pDur",track:true).doubleValue}
                duration=length.isFinite && length>0 ? length:0
                let tempo=try musicField(0.0){try read("pBPM",track:true).doubleValue}
                if (20...400).contains(tempo){bpm=tempo}
            }else{
                title=try text("pnam")
                artist=(try? text("pArt")) ?? ""
                // Spotify's macOS implementation returns milliseconds, even
                // though its SDEF describes the track duration in seconds.
                duration=try read("pDur",track:true).doubleValue / (source == .spotify ? 1000.0:1.0)
                guard duration.isFinite,duration>0,!title.isEmpty else{previous=nil;return .empty}
            }
            let identity=key.isEmpty ? "\(artist)|\(title)|\(duration)":key
            info=DeckState(title:title,artist:artist,duration:duration,position:0,playing:playing,timestamp:stamp,id:identity,bpm:bpm)
            metadataTime=stamp
        }
        guard let info else{return .empty}
        let position=info.duration>0 ? min(info.duration,max(0,seconds)):max(0,seconds)
        let result=DeckState(title:info.title,artist:info.artist,duration:info.duration,position:position,
                             playing:playing,timestamp:stamp,id:info.id,bpm:info.bpm)
        previous=result
        return result
    }
}

/// One serial worker per connection. A slow permission dialog never stalls
/// painting or prevents a switch to another provider.
private final class DeckSession {
    enum Action {case toggle,skip(Int),seek(Double)}
    private let queue=DispatchQueue(label:"studio.abviz.desktop-player",qos:.userInitiated)
    private let source:MusicSource
    private let lock=NSLock()
    private var cancelled=false
    private var lastSeek:Double?
    private var scheduledSeek=false
    private var endpoint:DeckEndpoint?
    private var authorized=false
    private var pendingLink:TrackLink?
    private var failures=0
    private var previousNotice:String?
    private var heldNotice:String?
    private var noticeUntil=0.0
    private var stopped=false
    private var interval=0.25
    private var nextPoll:DispatchWorkItem?
    private var observer:NSObjectProtocol?
    let app:NSRunningApplication
    let deliver:(DeckState?,String?)->Void
    private var name:String {source.rawValue}
    private var active:Bool {lock.withLock{!cancelled}}

    init(source:MusicSource,app:NSRunningApplication,link:TrackLink?,deliver:@escaping (DeckState?,String?)->Void){
        self.app=app;self.source=source;self.deliver=deliver
        pendingLink=link?.spotifyTrack==nil ? nil:link
    }
    func start(){
        let name = source == .apple ? "com.apple.Music.playerInfo":"com.spotify.client.PlaybackStateChanged"
        // The notification only wakes a real clock read. Never treat a
        // distributed notification payload as authenticated track metadata.
        observer=DistributedNotificationCenter.default().addObserver(forName:.init(name),object:nil,queue:.main){[weak self] _ in
            self?.queue.async{[weak self] in
                guard let self,self.active,!self.stopped,self.authorized else{return}
                self.schedule(0.008)
            }
        }
        queue.async{[weak self] in
            guard let self,self.active else{return}
            self.endpoint=DeckEndpoint(self.source,pid:self.app.processIdentifier){[weak self] request in
                guard let self,self.active,!self.app.isTerminated else{throw CancellationError()}
                if !self.authorized {
                    // Resolve the first-use prompt before any mutating command.
                    // If the user disconnects while deciding, discard the command.
                    let target=Event(processIdentifier:self.app.processIdentifier)
                    guard let address=target.aeDesc else{throw CancellationError()}
                    let status=withExtendedLifetime(target) {
                        AEDeterminePermissionToAutomateTarget(address,fourCC("core"),fourCC("getd"),true)
                    }
                    guard status==noErr else{throw NSError(domain:NSOSStatusErrorDomain,code:Int(status))}
                    guard self.active,!self.app.isTerminated else{throw CancellationError()}
                    self.authorized=true
                }
                return try request.sendEvent(options:[.waitForReply,.canInteract],timeout:1.2)
            }
            self.poll()
        }
    }
    func cancel(){
        lock.withLock{cancelled=true}
        if let observer{DistributedNotificationCenter.default().removeObserver(observer);self.observer=nil}
        queue.async{[weak self] in self?.nextPoll?.cancel()}
    }
    private func schedule(_ delay:Double){
        nextPoll?.cancel()
        let work=DispatchWorkItem{[weak self] in self?.poll()}
        nextPoll=work;queue.asyncAfter(deadline:.now()+delay,execute:work)
    }

    private func publish(_ state:DeckState?,_ message:String) {
        guard active else{return}
        let change=previousNotice != message
        previousNotice=message
        deliver(state,change ? message:nil)
    }
    private func hold(_ msg:String) {
        heldNotice=msg;noticeUntil=ProcessInfo.processInfo.systemUptime+3
        publish(nil,msg)
    }
    private func handle(_ error:Error,command:Bool=false) {
        guard active else{return}
        let code=(error as NSError).code
        switch code {
        case -1743,-1744,-10004,-128:
            stopped=true
            publish(.empty,"Allow AbViz Flow to control \(name) in System Settings › Privacy & Security › Automation, then reconnect.")
        case -600 where app.isTerminated,-609 where app.isTerminated:
            stopped=true
            publish(.empty,"\(name) closed. Reconnect to continue.")
        case -1728 where !command,-1719 where !command:
            publish(.empty,"Choose a song in \(name) and press Play.")
        default:
            if command {
                hold("This control is unavailable. Try it in \(name).")
            } else {
                failures+=1
                if failures>1 {
                    publish(.empty,"Waiting for \(name). Check playback in the app.")
                }
            }
        }
    }

    private func refresh() {
        guard active,!stopped,let endpoint else{return}
        do{
            let state=try endpoint.sample()
            failures=0
            interval=state.id.isEmpty ? 0.32:(state.playing ? 0.0625:0.12)
            let held=ProcessInfo.processInfo.systemUptime<noticeUntil ? heldNotice:nil
            publish(state,held ?? (state.id.isEmpty ? "Choose a song in \(name) and press Play.":""))
        }catch{handle(error)}
    }
    private func poll() {
        guard active,!stopped,let endpoint else{return}
        if app.isTerminated {
            stopped=true
            publish(.empty,"\(name) closed. Reconnect to continue.")
            return
        }
        let start=ProcessInfo.processInfo.systemUptime
        if app.isFinishedLaunching {
            if let link=pendingLink {
                pendingLink=nil
                // Never replay a mutating command on a timeout.
                do {try endpoint.open(link)}catch{handle(error,command:true)}
            }
            refresh()
        }
        if active && !stopped {
            let cost=ProcessInfo.processInfo.systemUptime-start
            schedule(failures>0 ? min(1,Double(failures)*0.16):max(0.015,interval-cost))
        }
    }

    func enqueue(_ action:Action) {
        if case .seek(let t)=action {
            guard t.isFinite else{return}
            // At most one queued seek while the pointer is being dragged.
            let schedule=lock.withLock{
                lastSeek=t
                if scheduledSeek{return false}
                scheduledSeek=true;return true
            }
            if schedule {
                queue.asyncAfter(deadline:.now()+0.012){[weak self] in
                    guard let self else{return}
                    let value=self.lock.withLock{()->Double? in
                        defer{self.scheduledSeek=false;self.lastSeek=nil}
                        return self.lastSeek
                    }
                    if let value{self.run(.seek(value))}
                }
            }
        }else{
            if case .skip = action {lock.withLock{lastSeek=nil}}
            queue.async{[weak self] in self?.run(action)}
        }
    }
    private func run(_ action:Action) {
        guard active,!stopped,let endpoint,!app.isTerminated else{return}
        do{
            switch action {
            case .seek(let t):try endpoint.seek(t)
            case .toggle:try endpoint.toggle()
            case .skip(let d):try endpoint.skip(d)
            }
            refresh();schedule(0.04)
        }catch{handle(error,command:true)}
    }
}

/// The UI owns this object. All public methods and both callbacks run on main.
final class DeckLink {
    var update:((DeckState)->Void)?
    var notice:((String)->Void)?
    private var source:MusicSource?
    private var session:DeckSession?
    private var connection=UUID()

    deinit {session?.cancel()}

    func disconnect(){
        connection=UUID()
        session?.cancel();session=nil;source=nil
    }
    func connect(_ source:MusicSource,link:TrackLink?=nil){
        disconnect()
        guard source != .output else{return}
        guard link==nil || link?.source==source else{
            notice?("Select the matching music app for this link.")
            return
        }
        self.source=source
        let token=connection
        let workspace=NSWorkspace.shared
        guard let application=workspace.urlForApplication(withBundleIdentifier:source.bundleID) else{
            notice?("Install \(source.rawValue) on this Mac, then reconnect.")
            return
        }
        notice?("Connecting to \(source.rawValue)…")
        let ready:(NSRunningApplication?,Error?)->Void = {[weak self] app,error in
            DispatchQueue.main.async{
                guard let self,self.connection==token else{return}
                guard error==nil,let app,!app.isTerminated,app.processIdentifier>0,app.bundleIdentifier==source.bundleID else{
                    self.notice?("Open \(source.rawValue) on this Mac and reconnect.")
                    return
                }
                let worker=DeckSession(source:source,app:app,link:link){[weak self] state,message in
                    DispatchQueue.main.async{
                        guard let self,self.connection==token else{return}
                        if let state {self.update?(state)}
                        if let message,self.connection==token {self.notice?(message)}
                    }
                }
                self.session=worker;worker.start()
            }
        }
        if let link,link.spotifyTrack==nil {
            // Music opens the selected item. It can require the user to press
            // Play there. Sending a blind Play would resume the previous song.
            workspace.open([link.nativeURL],withApplicationAt:application,configuration:.init(),completionHandler:ready)
        } else if let running=NSRunningApplication.runningApplications(withBundleIdentifier:source.bundleID).first(where:{!$0.isTerminated}) {
            ready(running,nil)
        } else {
            let config=NSWorkspace.OpenConfiguration()
            config.activates=link==nil
            workspace.openApplication(at:application,configuration:config,completionHandler:ready)
        }
    }
    func toggle(){session?.enqueue(.toggle)}
    func seek(_ seconds:Double){session?.enqueue(.seek(seconds))}
    func skip(_ direction:Int){session?.enqueue(.skip(direction))}
    func reveal(){
        if let app=session?.app,!app.isTerminated{
            if !app.activate() {
                if let url=app.bundleURL {NSWorkspace.shared.openApplication(at:url,configuration:.init(),completionHandler:nil)}
            }
        }else if let source{connect(source)}
    }
}
#endif
