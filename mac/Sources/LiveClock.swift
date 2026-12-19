import Foundation

// Time is in seconds on the Mac's monotonic clock. Never mix this with
// wall-clock dates or assume a poll interval is exactly its scheduled value.
struct LiveClock {
    static let horizon = 0.32
    private(set) var sampleTime = -Double.infinity
    private(set) var running = false
    private var raw = 0.0
    private var anchor = 0.0
    private var lastMotion = -Double.infinity
    private var beforeSeek = 0.0
    private var waitingForSeek = false

    func position(_ t:Double)->Double {
        anchor + (running ? min(Self.horizon,max(0,t-sampleTime)):0)
    }
    func advancing(_ t:Double)->Bool {running && t-sampleTime<Self.horizon}

    mutating func seek(to value:Double,at t:Double,playing:Bool){
        beforeSeek=position(t)
        waitingForSeek=true
        raw=value;anchor=value;sampleTime=t;lastMotion=t;running=playing
    }
    @discardableResult
    mutating func observe(_ value:Double,at stamp:Double,playing:Bool)->Bool {
        guard stamp.isFinite,value.isFinite,stamp>=sampleTime else{return false}
        let dt=stamp-sampleTime
        if waitingForSeek && dt<0.19 && abs(value-beforeSeek)<0.32 && abs(value-anchor)>0.16 {
            return false
        }
        let predicted=position(stamp),delta=value-predicted
        let moved=abs(value-raw)>0.0001
        if moved || !playing || !sampleTime.isFinite || waitingForSeek {lastMotion=stamp}
        let frozen=playing && !moved && stamp-lastMotion>=0.125
        let continuous = !waitingForSeek && running && playing && dt<0.25
        if continuous && !moved && !frozen {
            // Some players publish their position more slowly than the poll.
            anchor=predicted
        } else if continuous && moved && abs(delta)<0.032 {
            anchor=value-0.35*delta
        } else {
            // A seek, pause, fresh track or stall supersedes all predictions.
            anchor=value
        }
        running=playing && !frozen
        waitingForSeek=false
        raw=value;sampleTime=stamp
        return true
    }
}

// No URLs from the page are executed. Opening a request always requires
// confirmation in the Mac app before it starts observing a player.
struct MirrorRequest {
    let source:MusicSource
    let session:String
    let selection:TrackLink?
    var code:String {String(session.suffix(6)).uppercased()}
    init?(_ url:URL) {
        guard let p=URLComponents(url:url,resolvingAgainstBaseURL:false),
              p.scheme=="abviz-flow",p.host=="follow",p.user==nil,p.password==nil,
              p.port==nil,p.path.isEmpty,p.fragment==nil,let items=p.queryItems,
              (2...3).contains(items.count),Set(items.map(\.name)).count==items.count,
              items.allSatisfy({["session","service","url"].contains($0.name)}),
              let service=items.first(where:{$0.name=="service"})?.value,
              ["spotify","apple","output"].contains(service),
              let token=items.first(where:{$0.name=="session"})?.value,
              let uuid=UUID(uuidString:token),uuid.uuidString.lowercased()==token else{return nil}
        session=token
        source=service=="output" ? .output:(service=="apple" ? .apple:.spotify)
        if let item=items.first(where:{$0.name=="url"}) {
            guard let text=item.value,let link=TrackLink(text),link.source==source else{return nil}
            selection=link
        }else{selection=nil}
    }
}

struct MirrorSnapshot:Encodable {
    var service:String, title:String, artist:String
    var track:Int
    var position:Double, duration:Double, advancing:Bool, playing:Bool
    var status:String
    var tempo:Double?, origin:Double?, meter:Int
    var remaining:Double
    var levels:Response? = nil
    var input:String? = nil
}
