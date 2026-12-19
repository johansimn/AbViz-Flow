import AppKit

// These fixtures never launch or send events to real music apps.
private typealias AE=NSAppleEventDescriptor
private func code(_ key:String)->UInt32{key.utf8.reduce(UInt32(0)){($0<<8) | UInt32($1)}}
private final class FakePlayer {
    var song="one",duration=239.321,position=42.625,mode="kPSP"
    var error=0
    var actions=[String]()
    var apple=false
    var textID=true
    var unavailable=Set<UInt32>()
    var streamTitle="Live from the studio"
    func exchange(_ event:AE)throws->AE {
        let response=AE(eventClass:code("aevt"),eventID:code("ansr"),targetDescriptor:nil,returnID:-1,transactionID:0)
        if error != 0 {
            response.setParam(AE(int32:Int32(error)),forKeyword:code("errn"))
            return response
        }
        let parameter=event.paramDescriptor(forKeyword:code("----"))
        var answer=AE.null()
        if event.eventClass==code("core") {
            precondition(parameter?.descriptorType==code("obj "))
            let record=parameter!.coerce(toDescriptorType:code("reco"))!
            precondition(record.forKeyword(code("want"))?.typeCodeValue==code("prop"))
            precondition(record.forKeyword(code("form"))?.enumCodeValue==code("prop"))
            let key=record.forKeyword(code("seld"))!.typeCodeValue
            let root=record.forKeyword(code("from"))!
            if [code("pPos"),code("pPlS"),code("pStT")].contains(key) {
                precondition(root.descriptorType==code("null"))
            }else{
                precondition(root.descriptorType==code("obj "))
                let nested=root.coerce(toDescriptorType:code("reco"))!
                precondition(nested.forKeyword(code("seld"))!.typeCodeValue==code("pTrk"))
            }
            if event.eventID==code("setd"){
                precondition(key==code("pPos"))
                position=event.paramDescriptor(forKeyword:code("data"))!.doubleValue
                actions.append("seek")
            }else{
                precondition(event.eventID==code("getd"))
                if unavailable.contains(key) {
                    response.setParam(AE(int32:-1728),forKeyword:code("errn"))
                    return response
                }
                switch key {
                case code("pStT"):precondition(apple);answer=AE(string:streamTitle)
                case code("pPlS"):answer=AE(enumCode:code(mode))
                case code("pPos"):answer=AE(double:position)
                case code("pPIS"),code("ID  "):
                    precondition(key==code(apple ? "pPIS":"ID  "))
                    if textID{answer=AE(string:"id-\(song)")}
                case code("pBPM"):precondition(apple);answer=AE(int32:127)
                case code("pnam"):answer=AE(string:song)
                case code("pArt"):answer=AE(string:"test artist")
                case code("pDur"):answer=apple ? AE(double:duration) : AE(int32:Int32((duration*1000).rounded()))
                default:preconditionFailure()
                }
            }
        }else{
            precondition(event.eventClass==code(apple ? "hook":"spfy"))
            switch event.eventID {
            case code("PlPs"):actions.append("toggle")
            case code("PCtx"):actions.append(parameter!.stringValue!)
            case code("Next"):actions.append("next")
            case code("Prev"):actions.append("prev")
            default:preconditionFailure()
            }
        }
        response.setParam(answer,forKeyword:code("----"))
        return response
    }
}
@main struct DeckLinkTests {
    static func main()throws {
        let id="6rqhFgbbKwnb9MLmUQDhG6", sp="spotify:track:"+id
        let valid=[
            sp,"https://open.spotify.com/track/"+id+"?si=tracking","open.spotify.com/intl-de/track/"+id,
            "https://open.spotify.com/embed/track/"+id,"https://open.spotify.com/playlist/"+id,
            "https://music.apple.com/us/song/round-trip/1345612?l=en",
            "https://music.apple.com/us/album/name/1345612?i=123456&tracking=unneeded",
            "https://music.apple.com/fr/playlist/test/pl.u-12345",
            "music://music.apple.com/gb/song/12966832",
            "musics://music.apple.com/jp/album/日本/1345612?i=123456"
        ]
        precondition(WebHandoff.selection(URL(string:"abviz-flow://link")!)=="")
        precondition(WebHandoff.selection(URL(string:"abviz-flow://link?url=https%3A%2F%2Fexample.org%2Ftrack")!)==nil)
        precondition(WebHandoff.selection(URL(string:"abviz-flow://play?url="+sp)!)==nil)
        for (i,item) in valid.enumerated() {
            let escaped=item.addingPercentEncoding(withAllowedCharacters:.alphanumerics)!
            let handoff=URL(string:"abviz-flow://link?url="+escaped)!
            precondition(WebHandoff.selection(handoff)==TrackLink(item)?.url.absoluteString)
            let link=TrackLink(item)!
            precondition(link.source==(i<5 ? MusicSource.spotify:.apple))
            precondition(!link.url.absoluteString.contains("tracking"))
            if i<4{precondition(link.spotifyTrack==sp)}
            if i==6{precondition(link.nativeURL.absoluteString=="musics://music.apple.com/us/album/name/1345612?i=123456")}
        }
        let invalid=["","http://open.spotify.com/track/"+id,"https://open.spotify.com.example.org/track/"+id,
                     "https://open.spotify.com@evil.invalid/track/"+id,"https://u:p@open.spotify.com/track/"+id,
                     "https://open.spotify.com:444/track/"+id,"spotify:track:"+id+";e","spotify:track:123",
                     "https://music.apple.com/us/song/123%0a4","https://music.apple.com/us/album/test/123?i=hello",
                     "https://music.apple.com/us/album/test/123?i=42&i=21","file:///us/song/2342",
                     "https://music.apple.com/us/album/../123","https://music.apple.com/redirect?to=example.org"]
        for item in invalid{precondition(TrackLink(item)==nil,"Rejected input accepted: \(item)")}
        print("PASS \(valid.count) catalog links and \(invalid.count) invalid inputs")
        for source in MusicSource.players{
            let fake=FakePlayer();fake.apple=source == .apple
            let player=DeckEndpoint(source,pid:1,exchange:fake.exchange)
            let start=ProcessInfo.processInfo.systemUptime
            var sample=try player.sample()
            precondition(sample.duration==239.321 && sample.position==42.625 && sample.playing && sample.title=="one")
            precondition(sample.bpm==(fake.apple ? 127:nil))
            precondition(sample.timestamp>=start && sample.timestamp<=ProcessInfo.processInfo.systemUptime)
            fake.mode="kPSp";sample=try player.sample()
            precondition(!sample.playing && sample.position==42.625)
            fake.song="two";fake.position=0;sample=try player.sample()
            precondition(sample.id=="id-two" && sample.position==0 && sample.title=="two")
            try player.toggle();try player.seek(123.456);try player.skip(-1);try player.skip(1)
            precondition(fake.position==123.456)
            try player.open(TrackLink(sp)!)
            precondition(fake.actions==["toggle","seek","prev","next"]+(fake.apple ? []:[sp]))
            fake.textID=false;sample=try player.sample()
            precondition(sample.id.contains("test artist") && sample.position==123.456)
            if fake.apple {
                fake.unavailable=[code("pPIS"),code("pnam"),code("pArt")]
                fake.mode="kPSP";fake.position=63.7
                sample=try player.sample()
                precondition(sample.playing && sample.position==63.7 && sample.duration==239.321)
                precondition(sample.title==fake.streamTitle && !sample.id.isEmpty)
                fake.unavailable.insert(code("pDur"))
                sample=try player.sample()
                precondition(sample.playing && sample.position==63.7 && sample.duration==0)
                precondition(sample.title==fake.streamTitle && !sample.id.isEmpty)
                fake.mode="kPSp";fake.unavailable.insert(code("pStT"))
                sample=try player.sample()
                precondition(!sample.playing && sample.title=="Apple Music" && !sample.id.isEmpty)
                precondition(sample.position==63.7 && sample.duration==0)
                fake.unavailable.remove(code("pnam"))
                sample=try player.sample()
                precondition(sample.title==fake.song && sample.duration==0 && sample.position==63.7)
                print("PASS Music stream title, optional native duration, playing and paused elapsed clocks, generic title fallback")
            }
            fake.mode="kPSS";sample=try player.sample()
            precondition(!sample.playing && sample.duration==0 && sample.id.isEmpty)
            fake.error = -1743
            do{_=try player.sample();preconditionFailure()}catch{precondition((error as NSError).code == -1743)}
            print("PASS \(source.rawValue) native event fixtures, time units, title changes, transport, permission refusal")
        }
    }
}
