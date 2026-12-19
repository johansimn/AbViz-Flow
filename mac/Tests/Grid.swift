import Foundation

@main struct GridCheck {
    static func synthetic(_ bpm:Double,offset:Double,seconds:Double=33,subdivisions:Bool=true)->Timeline {
        var track=Array(repeating:Sound(),count:Int(seconds*Timeline.hz))
        var time=offset, beat=0
        while time<seconds {
            let i=Int((time*Timeline.hz).rounded())
            let weight:Float=(beat%4==0) ? 1.0:(subdivisions ? 0.68:1)
            if i<track.count {track[i]=Sound(level:weight)}
            if subdivisions {
                let half=Int(((time+30/bpm)*Timeline.hz).rounded())
                if half<track.count {track[half]=Sound(level:0.24)}
            }
            beat+=1
            time+=60/bpm
        }
        return Timeline(url:URL(fileURLWithPath:"test.wav"),frames:track,duration:seconds)
    }
    static func verify(_ data:Timeline,bpm:Double,offset:Double) -> Bool {
        let grid=BeatGrid.estimate(data)
        let error=abs((grid.origin-offset).remainder(dividingBy:60/bpm))
        let delta=abs(grid.bpm-bpm)
        print(String(format:"target %.3f / %.3fs, found %.3f / %.3fs, phase error %.2fms, confidence %.3f",bpm,offset,grid.bpm,grid.origin,error*1000,grid.confidence))
        return error<0.017 && delta<0.06 && grid.confidence>0
    }
    // Write a stereo recording whose channels exactly cancel when summed.
    // A non-integer samples-per-bin ratio exercises the wave indexing too.
    static func stereo() throws -> Timeline {
        let rate=44_100, count=rate*12+1
        let url=URL(fileURLWithPath:"build/"+UUID().uuidString+".wav")
        defer {try? FileManager.default.removeItem(at:url)}
        var bytes=Data()
        func tag(_ s:String) {bytes.append(contentsOf:s.utf8)}
        func u32(_ n:Int) {var v=UInt32(n).littleEndian;withUnsafeBytes(of:&v){bytes.append(contentsOf:$0)}}
        func i16(_ n:Int) {var v=Int16(n).littleEndian;withUnsafeBytes(of:&v){bytes.append(contentsOf:$0)}}
        tag("RIFF");u32(36+4*count);tag("WAVEfmt ");u32(16)
        i16(1);i16(2);u32(rate);u32(rate*4);i16(4);i16(16)
        tag("data");u32(count*4)
        for i in 0..<count {
            let x=Double(i)/Double(rate)-0.147
            let t=x.truncatingRemainder(dividingBy:60.0/116)
            let v=(x>=0 && t<0.06) ? Int(24_000*exp(-t*76)*cos(2*Double.pi*120*t)):0
            i16(v);i16(-v)
        }
        try bytes.write(to:url)
        let track=try analyze(url)
        precondition(track.frames.count==2401)
        precondition(track.frames.map{$0.level}.max()! > 0.7)
        return track
    }
    static func main() throws {
        let demo=try analyze(URL(fileURLWithPath:"Assets/Side A.wav"))
        precondition(demo.frames.count==6000 && demo.duration==30)
        precondition(demo.frames.allSatisfy{(0...1).contains($0.level)})
        var ok=verify(demo,bpm:128,offset:0)
        ok=verify(try stereo(),bpm:116,offset:0.147) && ok
        for (tempo,offset) in [(64.0,0.130),(80,0.32),(108.6,0.06),(120,0),(128,0.197),(152,0.18),(174,0.085),(203,0.08)] {
            for useSubdivisions in [true,false] {
                let timeline=synthetic(tempo,offset:offset,subdivisions:useSubdivisions)
                ok=verify(timeline,bpm:tempo,offset:offset) && ok
            }
        }
        ok=verify(synthetic(127.3,offset:0.182,seconds:240),bpm:127.3,offset:0.182) && ok
        let silent=Timeline(url:demo.url,frames:Array(repeating:Sound(),count:4000),duration:20)
        precondition(BeatGrid.estimate(silent)==BeatGrid(bpm:120,origin:0,confidence:0))
        for pathname in CommandLine.arguments.dropFirst() {
            let data=try analyze(URL(fileURLWithPath:pathname))
            print(pathname,BeatGrid.estimate(data))
        }
        if !ok {exit(1)}
        print("PASS beat grid, silence, offsets, paired subdivisions, duration and peak bounds.")
    }
}
