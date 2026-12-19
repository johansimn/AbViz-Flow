import Foundation
import CoreGraphics
import CoreText

enum Palette:Int,CaseIterable,Identifiable {
    case paper, silver, blue, wine, ash, carbon, linen, film
    var id:Int {rawValue}
    var name:String {["Paper","Negative","Blueprint","Oxide","Pencil","Carbon","Linen","Film"][id]}
    var colors:(CGColor,CGColor,CGColor){
        let colors=[(0xF6F4F0,0x16151B,0x1D1A21),(0x101110,0xECE8DF,0xFAF7F2),
                    (0x162BB2,0xF5F4EE,0xDEE7FF),(0x410F14,0xF8D8C5,0xF5B394),
                    (0xE1E0DD,0x353532,0xED4010),(0x141413,0xDBD8CA,0xEE4927),
                    (0xF0E7CE,0x1E36A2,0x192689),(0x0F1716,0xD0ECDB,0x9CE1B3)][id]
        return (rgb(colors.0),rgb(colors.1),rgb(colors.2))
    }
    var colored:Bool {self == .paper || self == .silver}
}
enum Span:Int,CaseIterable {
    case glide = -1,full=0,two=2,four=4,eight=8,sixteen=16
    var name:String{ self == .glide ? "Glide":self == .full ? "Whole track":"\(rawValue) bars" }
}
func clock(_ time:Double,_ fine:Bool=false)->String {
    let n=Int(floor(max(time,0)*100+0.00001))
    return String(format:"%02d:%02d",n/6000,n/100%60)+(fine ? String(format:".%02d",n%100):"")
}
struct Page {
    let left:Double,right:Double
    var length:Double {max(0.00001,right-left)}
    func at(_ fraction:Double)->Double{left+length*fraction}
    func position(_ t:Double)->Double{min(1,max(0,(t-left)/length))}
}
enum Tracking: String,CaseIterable {
    case scroll="Scroll left",center="Centered",moving="Moving"
}
struct Look {
    var pen:Pen = .wash
    var palette:Palette = .paper
    var pinned=true
    var scroll=true
    var tracking:Tracking {
        get { !pinned ? .moving : (scroll ? .scroll:.center) }
        set {pinned=newValue != .moving;scroll=newValue == .scroll}
    }
    // Physical pen units per second. Independent of instantaneous energy,
    // display refresh, export frame index, BPM estimates and the tail length.
    var scrollRate:Double {pinned && scroll ? 160+80*motion:0}
    var scrollOrigin=0.0
    mutating func setMotion(_ value:Double,at t:Double){
        // Pivot at the playhead. Otherwise changing speed three minutes in
        // can send hundreds of units of ink across the screen at once.
        if scrollRate>0 {scrollOrigin+=80*(motion-value)*t}
        motion=value
    }
    func phase(_ t:Double,_ audio:Response?)->Double{
        if scrollRate>0{return (t*scrollRate+scrollOrigin)/(78*Double.pi/4)}
        let beat=timed ? (t-grid.origin)/seconds:t*2
        return (audio?.travel ?? beat)*motion
    }
    var bleed=1.0
    var response=1.0
    var beatLock=true
    var fileOffset=0.0
    var titles=true
    var clean=true
    var wide=true
    var span:Span = .glide
    var motion=1.0
    var sourceName=""
    var artist=""
    var timed=true
    var openEnded=false
    var video=false
    var title="Side A"
    var grid=BeatGrid(bpm:128,origin:0,confidence:1)
    var meter=4
    var weight=1.05
    var tail=1.0
    var ruler=false
    var timeLabel=true
    var progress=true
    var high=false
    var seconds:Double {60/max(1,grid.bpm)}
    var head:CGColor {palette.colors.2}
    func page(_ t:Double,_ duration:Double)->Page{
        if openEnded {
            // No invented duration or percent when a remote player omits it.
            let start=12*floor(max(0,t)/12)
            return Page(left:start,right:start+12)
        }
        if span == .full {return Page(left:0,right:duration)}
        if span == .glide {
            // The cursor travels exactly one full pass while the ruler rolls
            // beneath it at a finer resolution. No page resets or seek history.
            let length=min(duration,timed ? Double(meter*4)*seconds:12)
            let left=max(0,min(1,t/max(0.000001,duration)))*(duration-length)
            return Page(left:left,right:left+length)
        }
        let size=Double(span.rawValue*meter)*seconds
        if size>=duration{return Page(left:0,right:duration)}
        let anchor=(grid.origin.truncatingRemainder(dividingBy:size)+size).truncatingRemainder(dividingBy:size)
        let time=min(max(0,t),max(0,duration-0.000001))
        let i=floor((time-anchor)/size+1e-10)
        var start=anchor+i*size
        // Avoid a tiny initial page before a late first beat.
        if start<0 {start=0}
        if start<size*0.5 {start=0}
        let end=start==0 ? (anchor>=size*0.5 ? anchor:size+anchor):start+size
        return Page(left:start,right:end)
    }
    func visible(_ t:Double,_ duration:Double,_ lane:Double=856)->Page{
        if scrollRate>0 {
            let half=lane/(2*scrollRate)
            return Page(left:t-half,right:t+half)
        }
        if !pinned && !openEnded{return page(t,duration)}
        let size = openEnded || !timed ? 12.0:Double(meter * (span.rawValue>0 ? span.rawValue:4))*seconds
        return Page(left:t-size/2,right:t+size/2)
    }
    func geometry(_ rect:CGRect)->(Double,Double,Double,Double,Double){
        let w=rect.width,h=rect.height
        let u=min(w/960,h/478), inset=52*u
        let center=video ? (high ? h-100*u:100*u) : h*0.5
        let half=video ? 51*u:min(w*0.63,h*0.31)
        return (u,inset,w-2*inset,center,half)
    }
}
