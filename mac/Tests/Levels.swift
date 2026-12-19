import CoreAudio
import Foundation
import AppKit

@main struct Levels {
    static func tone(_ freq:Double)->Bands {
        let m=SongMeter(rate:48000)
        var b=Bands()
        for i in 0..<4800 {
            let x=Float(0.04*sin(Double(i)*freq*2*Double.pi/48000))
            m.sample(x,0);m.sample(-x,1)
            if (i+1)%240==0 {b=m.frame()}
        }
        return b
    }
    static func main()throws{
        // Deliberately irregular attacks, including a pair only 110ms
        // apart, 80 and 160 BPM passages and a long rest.
        let events=[0.13,0.88,1.63,2.38,2.75,2.86,3.125,3.5,3.875,4.08,4.71,6.42]
        for hz in [24000.0,44100.0,48000.0] {
            let sensor=SongMeter(rate:hz)
            var detected=[Double](),previous=0.0,bin=1
            var k=0
            for i in 0..<Int(7*hz) {
                let t=Double(i)/hz
                while k+1<events.count && t>=events[k+1]{k+=1}
                let dt=t-events[k]
                let freq=[63.0,820.0,6200.0][k%3]
                let v=dt<0 ? Float(0):Float(0.36*sin(2*Double.pi*freq*dt)*exp(-dt*35))
                sensor.sample(v,0);sensor.sample(-v,1)
                if i+1==Int((Double(bin)*hz/200).rounded()){
                    let f=sensor.frame()
                    if f.punch*previous<=0 && abs(f.punch)>0.18 {detected.append(Double(bin-1)/200)}
                    previous=f.punch;bin+=1
                }
            }
            print("Triggers",hz,detected)
            precondition(detected.count==events.count)
            let worst=zip(events,detected).map{abs($0-$1)}.max()!
            precondition(worst<=0.010001)
            print("PASS 12 attacks at",hz,"max timestamp error",worst*1000,"ms")
        }
        let silence=tone(0),low=tone(63),mid=tone(820),air=tone(9200)
        precondition(silence==Bands())
        print("Band test",low,mid,air)
        precondition(low.low>mid.low*4 && mid.mid>air.mid && air.high>mid.high*4)
        var cadence=Cadence()
        func section(_ spacing:Int)->Double {
            let start=cadence.travel
            var fast=0.0,slow=10.0
            for i in 0..<1800 {
                let age=i%spacing
                var frame=Bands(low:0.3,mid:0.24,high:0.05,kick:Float(exp(-Double(age)/18)))
                let before=cadence.travel
                cadence.step(&frame)
                precondition(frame.travel>=before && frame.velocity<=5.901)
                if i>600 {
                    if age==9 {fast=max(fast,frame.velocity)}
                    if age==spacing-2 {slow=min(slow,frame.velocity)}
                }
            }
            precondition(fast>slow*1.7)
            print("Measured tempo",cadence.bpm,"motion",slow,"to",fast)
            precondition(abs(cadence.bpm-12000/Double(spacing))<4)
            return cadence.travel-start
        }
        let slow=section(150),fast=section(75)
        precondition(fast>1.5*slow)
        for _ in 0..<400 {var b=Bands();cadence.step(&b)}
        precondition(cadence.velocity==0)
        cadence.reset();precondition(cadence.travel==0)
        let data=try analyze(URL(fileURLWithPath:"Assets/Side A.wav"))
        precondition(data.response(data.duration)!.travel==data.frames.last!.bands.travel)
        let beats=data.frames.map{$0.bands.kick},cuts=data.frames.map{$0.bands.snap}
        print("kick range",beats.min()!,beats.max()!,"snap",cuts.min()!,cuts.max()!)
        print("first beats",stride(from:0,to:400,by:10).map{Int(beats[$0]*100)})
        precondition(beats.max()! - beats.min()! > 0.6 && cuts.max()! > 0.5)
        for t in [1.645,6.777,15.1,23.9] {
            let actual=data.response(t)!
            precondition(actual.travel!>0 && actual.velocity>0 && actual.trail.allSatisfy{$0.isFinite})
            precondition(data.response(t-0.1)!.travel! < actual.travel!)
            _=data.response(t+1)
            precondition(data.response(t)!.travel==actual.travel)
        }
        print("PASS adaptive tempo, surge, silence, reset and repeatable position")
        let context=CGContext(data:nil,width:480,height:270,bitsPerComponent:8,bytesPerRow:480*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        var style=Look()
        let quiet=Timeline(url:data.url,frames:[Sound](repeating:Sound(),count:data.frames.count),duration:data.duration)
        func frame(_ track:Timeline,_ live:Response?=nil)->Data{
            style.draw(context,rect:CGRect(x:0,y:0,width:480,height:270),time:1.90,timeline:track,liveResponse:live)
            return Data(bytes:context.data!,count:480*270*4)
        }
        for pen in Pen.allCases{
            style.pen=pen;style.response=1
            let ink=frame(data)
            precondition(ink != frame(quiet) && ink==frame(quiet,data.response(1.9)))
            style.beatLock=false
            precondition(frame(data) != ink)
            style.beatLock=true
            style.response=0
            precondition(frame(data)==frame(quiet))
        }
        // A single short hit must cross the left side at its measured
        // source time and must never be mirrored onto the right.
        style=Look()
        precondition(style.tracking == .scroll)
        let anchor=style.phase(253.74,nil)
        style.setMotion(1.92,at:253.74)
        precondition(abs(style.phase(253.74,nil)-anchor)<0.000001)
        style=Look()
        let impulse=Timeline(url:data.url,frames:(0..<1000).map { i in
            var f=Sound()
            f.bands.punch = (200...205).contains(i) ? 1:0
            return f
        },duration:5)
        for speed in [0.25,1,2] {
            style.motion=speed
            let v=style.scrollRate
            for t in [1.25,1.5,1.75,2.0] {
                let history=impulse.response(t)!.mode(true)
                let bend=InkBend(history,1,t*v/78,0,v)
                let i=bend.field.indices.max{bend.field[$0].shift<bend.field[$1].shift}!
                let peak=Double(i-256)*2
                precondition(abs(peak+(t-1.0125)*v)<5)
                precondition(bend.field[256...].allSatisfy{abs($0.shift)<0.001})
                let page=style.visible(t,5)
                precondition(abs((page.position(1.0125)-0.5)*856-peak)<5)
            }
        }
        print("PASS signed strikes move left with the beat ruler at all speeds, no future echo")
        style=Look()
        for pen in Pen.allCases {
            style.pen=pen
            func drawQuiet(_ t:Double)->Data {
                style.draw(context,rect:CGRect(x:0,y:0,width:480,height:270),time:t,timeline:quiet)
                return Data(bytes:context.data!,count:480*270*4)
            }
            let first=drawQuiet(1.7)
            precondition(first != drawQuiet(1.82) && first == drawQuiet(1.7),pen.title)
            style.tracking = .center
            precondition(drawQuiet(1.7) == drawQuiet(1.82),pen.title)
            style.tracking = .scroll
        }
        print("PASS 30 styles keep scrolling between hits and seek exactly. Original Centered preserved.")
        let bank=LiveBank(48000)
        var sine=(0..<960).map{Float(0.15*sin(Double($0)/48000*2*Double.pi*74))}
        sine.withUnsafeMutableBytes{ptr in
            var list=AudioBufferList(mNumberBuffers:1,mBuffers:AudioBuffer(mNumberChannels:1,mDataByteSize:UInt32(ptr.count),mData:ptr.baseAddress))
            bank.consume(&list)
        }
        precondition((bank.signal()?.low ?? 0)>0.2)
        bank.clear()
        precondition(bank.signal()==nil)
        precondition(!OutputMatch.matches(.spotify,"org.example",URL(fileURLWithPath:"/Applications/Other.app/Contents/Other"),URL(fileURLWithPath:"/Applications/Spotify.app")))
        print("PASS all 30 styles differ at the same timestamp, match the live signal, and restore the original when disabled. Live audio callback and reset passed.")
    }
}
