#if os(macOS)
import AppKit
#endif
import AVFoundation
import MediaPlayer
import Security

struct PlaybackTitle: Equatable {
    var title:String
    var artist:String

    static func clean(_ value:String?) -> String {
        guard let value else{return ""}
        return String(value.prefix(512)).components(separatedBy:.controlCharacters)
            .joined(separator:" ").split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
    }

    // The stream is configured for complete snapshots, never deltas. Only
    // extract display strings. No artwork or playback history is persisted.
    static func decode(_ line:Data) -> PlaybackTitle? {
        struct Entry:Decodable {
            var title:String?
            var artist:String?
            var playing:Bool?
            var isPlaying:Bool?
            var playbackRate:Double?
            var bundleIdentifier:String?
        }
        struct Envelope:Decodable {var payload:Entry?}
        let decoder=JSONDecoder()
        guard let entry=(try? decoder.decode(Envelope.self,from:line))?.payload ?? (try? decoder.decode(Entry.self,from:line)),
              entry.bundleIdentifier != "studio.abviz.flow",
              entry.playing ?? entry.isPlaying ?? ((entry.playbackRate ?? 1)>0) else{return nil}
        let title=clean(entry.title)
        guard !title.isEmpty else{return nil}
        return PlaybackTitle(title:title,artist:clean(entry.artist))
    }

    static func file(_ asset:AVURLAsset) -> PlaybackTitle {
        let tags=asset.commonMetadata
        func field(_ key:AVMetadataKey)->String {
            clean(AVMetadataItem.metadataItems(from:tags,withKey:key,keySpace:.common).first?.stringValue)
        }
        let name=field(.commonKeyTitle)
        return PlaybackTitle(title:name.isEmpty ? asset.url.deletingPathExtension().lastPathComponent:name,
                             artist:field(.commonKeyArtist))
    }
}

// A read-only metadata subscription, entirely separate from the Core Audio
// capture and render threads. A player change never resets the rolling tape.
#if os(macOS)
final class OutputTitles {
    private var worker:Process?
    private var ticket=UUID()
    private let queue=DispatchQueue(label:"studio.abviz.metadata",qos:.utility)

    private static func command() -> (URL,[String])? {
        // Use the installed, signed copy of Boring Notch, when available.
        // No executable is downloaded, copied into AbViz or loaded in-process.
        let app=URL(fileURLWithPath:"/Applications/boringNotch.app")
        let script=app.appendingPathComponent("Contents/Resources/mediaremote-adapter.pl").path
        let framework=app.appendingPathComponent("Contents/Frameworks/MediaRemoteAdapter.framework").path
        let args=["stream","--no-diff","--debounce=120"]
        if FileManager.default.fileExists(atPath:script) {
            var code:SecStaticCode?,requirement:SecRequirement?
            let condition = #"anchor apple generic and identifier "theboringteam.boringnotch" and certificate leaf[subject.OU] = "JPWMG84CH8""#
            if SecRequirementCreateWithString(condition as CFString,[],&requirement)==errSecSuccess,
               SecStaticCodeCreateWithPath(app as CFURL,[],&code)==errSecSuccess,let code,let requirement,
               SecStaticCodeCheckValidity(code,SecCSFlags(rawValue:kSecCSCheckNestedCode),requirement)==errSecSuccess {
                return (URL(fileURLWithPath:"/usr/bin/perl"),[script,framework]+args)
            }
        }
        for path in ["/opt/homebrew/bin/media-control","/usr/local/bin/media-control"] {
            if FileManager.default.isExecutableFile(atPath:path){return (URL(fileURLWithPath:path),args)}
        }
        return nil
    }
    func start(_ update:@escaping (PlaybackTitle?)->Void) {
        stop()
        let key=ticket
        queue.async{[weak self] in
            guard let (exe,args)=Self.command() else{return}
            DispatchQueue.main.async{[weak self] in
                guard let self,self.ticket==key else{return}
                let task=Process(),pipe=Pipe()
                task.executableURL=exe;task.arguments=args
                task.standardOutput=pipe;task.standardError=FileHandle.nullDevice
                task.standardInput=FileHandle.nullDevice
                do{try task.run()}catch{return}
                self.worker=task
                self.queue.async{[weak self] in
                    var bytes=Data(),discard=false
                    let input=pipe.fileHandleForReading
                    defer {try? input.close()}
                    var previous:PlaybackTitle?
                    // A title-only notification can be much smaller than a read
                    // buffer. Deliver it immediately even when the stream is idle.
                    while true {
                        let data=input.availableData
                        guard !data.isEmpty else{break}
                        var start=data.startIndex
                        while start<data.endIndex {
                            let end=data[start...].firstIndex(of:10) ?? data.endIndex
                            if !discard && bytes.count+(end-start)<12*1024*1024 {
                                bytes.append(contentsOf:data[start..<end])
                            } else {discard=true}
                            if end<data.endIndex {
                                let next=discard ? nil:PlaybackTitle.decode(bytes)
                                if next != previous {
                                    previous=next
                                    DispatchQueue.main.async{[weak self] in
                                        guard self?.ticket==key else{return}
                                        update(next)
                                    }
                                }
                                bytes.removeAll(keepingCapacity:false);discard=false
                            }
                            start=end+1
                        }
                    }
                    DispatchQueue.main.async{[weak self] in
                        guard let self,self.ticket==key else{return}
                        self.worker=nil;update(nil)
                        DispatchQueue.main.asyncAfter(deadline:.now()+4){[weak self] in
                            if self?.ticket==key {self?.start(update)}
                        }
                    }
                }
            }
        }
    }
    func stop(){
        ticket=UUID()
        guard let task=worker else{return}
        worker=nil
        if task.isRunning {
            task.terminate()
            DispatchQueue.global().asyncAfter(deadline:.now()+0.5){
                if task.isRunning {kill(task.processIdentifier,SIGKILL)}
            }
        }
    }
    deinit {stop()}
}
#else
/// The Mac reads the system mix's Now Playing title; an iPhone app can't.
final class OutputTitles {
    func start(_ deliver:@escaping (PlaybackTitle?)->Void){}
    func stop(){}
}
#endif

// Advertise only the local track that AbViz is actually playing. A passive
// visualizer must never replace another player in the system media controls.
final class LocalNowPlaying {
    private var targets=[(MPRemoteCommand,Any)]()
    private lazy var info=MPNowPlayingInfoCenter.default()
    func publish(_ p:Player){
        guard !p.linked,p.ready else{return}
        if targets.isEmpty {
            guard p.playing else{return}
            let center=MPRemoteCommandCenter.shared()
            func add(_ command:MPRemoteCommand,_ action:@escaping (Player,MPRemoteCommandEvent)->Void){
                let token=command.addTarget{[weak p] event in
                    DispatchQueue.main.async{
                        if let p,!p.linked,p.ready,!p.sheet {action(p,event)}
                    }
                    return .success
                }
                targets.append((command,token))
            }
            add(center.playCommand){p,_ in if !p.playing {p.toggle()}}
            add(center.pauseCommand){p,_ in if p.playing {p.toggle()}}
            add(center.togglePlayPauseCommand){p,_ in p.toggle()}
            add(center.changePlaybackPositionCommand){p,e in
                if let seek=e as? MPChangePlaybackPositionCommandEvent {p.seek(seek.positionTime)}
            }
        }
        info.nowPlayingInfo=[MPMediaItemPropertyTitle:p.title,
            MPMediaItemPropertyArtist:p.look.artist.isEmpty ? "AbViz Flow":p.look.artist,
            MPMediaItemPropertyPlaybackDuration:p.total,
            MPNowPlayingInfoPropertyElapsedPlaybackTime:p.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate:p.playing ? 1.0:0.0]
        info.playbackState=p.playing ? .playing:.paused
    }
    func clear(){
        guard !targets.isEmpty else{return}
        for (command,token) in targets {command.removeTarget(token)}
        targets.removeAll()
        info.playbackState = .stopped
        info.nowPlayingInfo=nil
    }
}
