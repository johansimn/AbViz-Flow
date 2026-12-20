import Foundation
import AppKit

// Feed the actual player with timed replies. No Automation permission,
// launched apps, live account access or password is involved.
@main struct Follow {
    static func main(){
        for hz in [24,30,60,75,90,120,144,165,240,360,480,540] {
            precondition(PreviewRate.maximum.target(on:hz)==hz)
            for cap in PreviewRate.allCases where cap != .maximum {
                precondition(cap.target(on:hz)==min(hz,cap.rawValue))
            }
        }
        precondition(PreviewRate.maximum.target(on:0)==60)
        precondition(PreviewRate.maximum.target(on:-1)==60)
        precondition(FrameRate("∞")==nil && FrameRate("240")?.value==240)
        print("PASS uncapped display rates through 540 Hz, lower caps and independent export rates")
        // Description construction alone never registers or starts an audio tap.
        precondition((try? TapScope.player([]).descriptionForTap()) == nil)
        let mix=try! TapScope.allOutput.descriptionForTap()
        let scoped=try! TapScope.player([42]).descriptionForTap()
        precondition(mix.isExclusive && mix.isPrivate && !scoped.isExclusive && scoped.isPrivate)
        let system=Player()
        system.attach(.output)
        precondition(!system.linked && !system.metering)
        system.service = .output
        system.look.sourceName=MusicSource.output.rawValue
        let t=ProcessInfo.processInfo.systemUptime
        for delta in [0.0,0.08,59.99,60.01,3601.27,86400.23] {
            system.observeOutput(start:t-86400.23,at:t-86400.23+delta)
            precondition(system.ready && system.playing && system.look.openEnded && system.total>delta)
            precondition(!system.canExport && !system.look.timed && system.liveSignal()==nil)
        }
        let snap=system.snapshot()!
        precondition(snap.duration==0 && snap.track==1 && snap.advancing && snap.position>=86400.22)
        func label(_ raw:String) -> PlaybackTitle? {PlaybackTitle.decode(Data(raw.utf8))}
        let first=label(#"{"payload":{"title":"  Night drive  ","artist":"Studio","playing":true}}"#)
        precondition(first==PlaybackTitle(title:"Night drive",artist:"Studio"))
        precondition(label(#"{"payload":{"title":"old","playing":false}}"#)==nil)
        precondition(label(#"{"payload":{"title":"idle","playbackRate":0}}"#)==nil)
        precondition(label(#"{"payload":{"title":"self","bundleIdentifier":"studio.abviz.flow"}}"#)==nil)
        precondition(label(#"{"payload":null}"#)==nil && label("broken")==nil)
        system.updateOutputTitle(first)
        system.observeOutput(start:t-86400.23,at:t+0.1)
        let updated=system.snapshot()!
        precondition(updated.title=="Night drive" && updated.artist=="Studio" && updated.track==snap.track)
        system.updateOutputTitle(label(#"{"title":"Second track","playing":true}"#))
        precondition(system.title=="Second track" && system.look.artist=="All apps")
        system.updateOutputTitle(nil)
        precondition(system.title=="Mac audio" && system.snapshot()!.track==snap.track)
        print("PASS dynamic Now Playing titles, pause, malformed data and continuous tracking")
        system.scrub(0);system.stopScrub();system.seek(10);system.toggle()
        precondition(system.now>86400 && system.playing)
        system.detach()
        precondition(!system.metering && !system.linked)
        print("PASS explicit output choice, separate tap scopes, 24h open-ended session and blocked seeks")
        for source in MusicSource.players {
            let p=Player()
            precondition(p.linkAudio && !p.metering && !p.pendingAudio)
            p.service=source
            p.look.sourceName=source.rawValue
            func send(_ pos:Double,playing:Bool,length:Double=227.35,name:String="Midnight",age:Double=0) {
                p.receive(DeckState(title:name,artist:"Catalog test",duration:length,position:pos,playing:playing,timestamp:ProcessInfo.processInfo.systemUptime-age,id:name))
            }
            send(73.125,playing:true,age:0.14)
            precondition(p.playing && p.ready && !p.look.timed && !p.canExport)
            precondition(p.data!.frames.isEmpty && p.total==227.35)
            precondition(p.inputLabel=="Clock only" && p.reactionStatus=="Clock only" && p.activity==0)
            p.look.response=0
            precondition(p.reactionStatus=="React off")
            p.look.response=1
            let now=p.now
            precondition(now>73.258 && now<73.5)
            send(73.719,playing:false)
            precondition(p.reactionStatus=="Paused")
            precondition(p.elapsed==73.719 && p.now==p.elapsed)
            p.tempo(97);p.align(0.25)
            precondition(p.manual && p.look.timed)
            p.scrub(161.675)
            send(73.719,playing:false)
            precondition(p.now==161.675)
            p.stopScrub();send(73.719,playing:false,age:0.1)
            precondition(p.now==161.675)
            p.exportPanel();precondition(!p.sheet)
            send(0.22,playing:true,length:318,name:"Second track")
            precondition(p.playing && p.total==318 && !p.manual && !p.look.timed && p.look.title=="Second track")
            for n in 0..<300 {
                let time=Double(n)*1.06
                let r=p.look.page(time,p.total)
                precondition(abs(r.position(time)-time/p.total)<0.0001)
            }
            let c=CGContext(data:nil,width:960,height:540,bitsPerComponent:8,bytesPerRow:960*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            func frame(_ filename:String){
                p.look.draw(c,rect:CGRect(x:0,y:0,width:960,height:540),time:p.now,timeline:p.data!)
                try! NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/"+filename+".png"))
            }
            send(154.26,playing:false,length:318,name:"Second track")
            frame(source == .apple ? "music-timed":"spotify-timed")
            send(217.65,playing:false,length:0,name:"Elapsed only")
            precondition(p.look.openEnded && p.now==217.65 && p.ready)
            let page=p.look.page(p.now,p.total)
            precondition(page.left==216 && page.right==228)
            frame("elapsed-only")
            p.receive(.empty)
            precondition(!p.ready && !p.playing && !p.canExport)
            p.detach();p.close()
            precondition(!p.metering && !p.pendingAudio)
            print("PASS",source.rawValue,"audio preference, clock-only, reaction off, pause, detach")
            print("PASS",source.rawValue,"transport interpolation, scrubbing, track switch, timing reset, no remote export, missing duration")
        }
    }
}
