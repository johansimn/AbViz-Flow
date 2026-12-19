import Foundation
import AppKit

@main struct ClockCheck {
    static func main() {
        var c=LiveClock()
        c.observe(10,at:40,playing:true)
        // A deterministic ten-minute clock with +/- 2 ms sample jitter.
        var error=0.0
        for n in 1...9600 {
            let delta=Double(n)/16
            c.observe(10+delta+0.002*sin(Double(n)),at:40+delta,playing:true)
            error=max(error,abs(c.position(40+delta+0.03)-(10+delta+0.03)))
        }
        precondition(error<0.003)
        c.observe(55.333,at:640.1,playing:true)
        precondition(abs(c.position(640.14)-55.373)<0.001)
        precondition(!c.observe(5,at:640.03,playing:true))
        c.observe(55.4,at:640.167,playing:false)
        precondition(c.position(644)==55.4)
        c.seek(to:123,at:644.1,playing:false)
        precondition(!c.observe(55.4,at:644.15,playing:false))
        precondition(c.observe(123.002,at:644.16,playing:false))
        c.observe(123.002,at:645,playing:true)
        c.observe(123.002,at:645.14,playing:true)
        precondition(!c.advancing(645.15))
        c.observe(123.12,at:645.22,playing:true)
        precondition(c.advancing(645.25) && !c.advancing(646))
        precondition(c.position(647)<123.45)
        print("PASS simulated 600s, max jitter error",error,"seconds. Seek race, stall, delay, pause and resume")
        let token=UUID().uuidString.lowercased()
        let mix="abviz-flow://follow?service=output&session="+token
        precondition(MirrorRequest(URL(string:mix)!)?.source == .output)
        precondition(MirrorRequest(URL(string:mix+"&url=https://music.apple.com/us/song/1234")!) == nil)
        precondition(MirrorRequest(URL(string:mix+"&service=spotify")!) == nil)
        precondition(MirrorRequest(URL(string:mix.replacingOccurrences(of:"output",with:"other"))!) == nil)
        let base="abviz-flow://follow?service=spotify&session="+token
        precondition(MirrorRequest(URL(string:base)!)?.source == .spotify)
        precondition(MirrorRequest(URL(string:base+"&url=https://music.apple.com/us/song/1234")!) == nil)
        precondition(MirrorRequest(URL(string:base+"&service=apple")!) == nil)
        precondition(MirrorRequest(URL(string:base+"&url=https://other.invalid/foo")!) == nil)
        precondition(MirrorRequest(URL(string:base+"x")!) == nil)
        let mirror=Mirror(token,snapshot:{ MirrorSnapshot(service:"Spotify",title:"Fixture",artist:"Studio",track:1,position:1,duration:120,advancing:true,playing:true,status:"Live",tempo:nil,origin:nil,meter:4,remaining:0.2) },status:{_ in})
        let req="GET /clock HTTP/1.1\r\nHost: "+Mirror.host+"\r\nOrigin: "+Mirror.origin+"\r\nX-AbViz-Session: "+token
        func allows(_ req:String)->Bool{String(decoding:mirror.response(req),as:UTF8.self).contains("200 OK")}
        precondition(allows(req))
        for (before,after) in [(Mirror.host,"evil.example"),(Mirror.origin,"null"),(token,"mistyped"),("GET","POST"),("/clock","/seek")]{
            precondition(!allows(req.replacingOccurrences(of:before,with:after)))
        }
        precondition(!allows(req+"\r\nOrigin: http://localhost"))
        print("PASS tab pairing, origin, service and read-only endpoint checks")
    }
}
