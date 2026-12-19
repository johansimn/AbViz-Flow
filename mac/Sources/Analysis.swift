import Foundation
import AVFoundation

struct VizError: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

// The waveform is sampled once on import. Playback only reads this fixed map.
struct Sound {
    var level:Float = 0
    fileprivate var texture:Float = 0
    var bands=Bands()
}
struct Timeline {
    static let hz = 200.0
    let url:URL
    let frames:[Sound]
    let duration:Double
    func response(_ time:Double)->Response? {
        guard !frames.isEmpty else{return nil}
        return Response.read { lag in
            // A paused playhead can land exactly at the right edge.
            // Hold the last measured position instead of wrapping to zero.
            let z=min(Double(frames.count-1),(time-lag)*Self.hz)
            guard z>=0 else{return Bands()}
            let i=Int(z)
            return Bands.mix(frames[i].bands,frames[min(i+1,frames.count-1)].bands,Float(z-Double(i)))
        }
    }
}

private final class Analyzer {
    private let meter:SongMeter
    private let hop:Double
    private var total=0, bin=1, edge:Int
    private var peak:Float=0, difference:Float=0
    private var previous=[Float](repeating:0,count:64)
    init(rate:Double) {
        meter=SongMeter(rate:rate)
        hop=rate/Timeline.hz
        edge=Int(hop.rounded())
    }
    func feed(_ samples:[Float], channels:Int=1, count:Int?=nil, receive:(Sound)->Void) {
        // Measure each channel before combining. A phase-inverted stereo
        // source must still show a waveform even when its mono sum is zero.
        let n=count ?? (samples.count/channels)
        for i in 0..<n {
            for channel in 0..<channels {
                let raw=samples[i*channels+channel]
                let v=raw.isFinite ? max(-1,min(1,raw)):0
                meter.sample(v,channel)
                peak=max(peak,abs(v))
                difference=max(difference,abs(v-previous[channel]))
                previous[channel]=v
            }
            total+=1
            if total==edge {
                receive(Sound(level:peak,texture:difference,bands:meter.frame()))
                peak=0
                difference=0
                bin+=1
                edge=Int((Double(bin)*hop).rounded())
            }
        }
    }
    func finish(_ receive:(Sound)->Void) {
        if total>Int((Double(bin-1)*hop).rounded()) {
            receive(Sound(level:peak,texture:difference,bands:meter.frame()))
        }
    }
}

struct BeatGrid:Equatable {
    var bpm:Double
    var origin:Double
    var confidence:Double

    // Fit a single repeatable clock. The fit never alters playback speed.
    static func estimate(_ timeline:Timeline)->BeatGrid {
        let fallback=BeatGrid(bpm:120,origin:0,confidence:0)
        let frames=timeline.frames, hz=Timeline.hz
        guard frames.count>=Int(1.5*hz) else{return fallback}
        var peaks=[(time:Double,value:Double)]()
        var slow:Float=0, fast:Float=0, mean:Float=0
        var last = -100
        for (i,bin) in frames.enumerated() {
            let rise=max(0,bin.level-slow)+0.85*max(0,bin.texture-fast)
            let change=max(0,rise-mean*1.75)
            slow=max(bin.level,slow*0.90)
            fast=max(bin.texture,fast*0.89)
            mean+=(rise-mean)*0.035
            if change<0.003 {continue}
            let point=(time:Double(i)/hz,value:Double(change))
            if i-last>10 {
                peaks.append(point)
                last=i
            } else if let old=peaks.last,point.value>old.value {
                peaks[peaks.count-1]=point
            }
        }
        guard peaks.count>=4 else{return fallback}
        let maxValue=peaks.map{$0.value}.max() ?? 0
        peaks=peaks.filter{$0.value>=maxValue*0.045}
        guard peaks.count>=4, let first=peaks.first, let end=peaks.last,end.time-first.time>1 else{return fallback}

        // Use a busy section for the coarse search. Silence at either end does
        // not vote for a tempo and the search cost stays bounded on long files.
        var left=0, energy=0.0, bestEnergy=0.0, portion=0..<peaks.count
        for i in peaks.indices {
            energy+=peaks[i].value
            while peaks[i].time-peaks[left].time>55 {
                energy-=peaks[left].value
                left+=1
            }
            if energy>bestEnergy {bestEnergy=energy;portion=left..<(i+1)}
        }
        let candidate=peaks[portion]
        let anchor=candidate.first!.time
        let sum=candidate.reduce(0.0){$0+$1.value}
        var best=0.0, tempo=120.0, phase=0.0
        // Fold the attack timestamps at different periods. Dividing by
        // sqrt(tempo) penalizes unused subdivisions without favoring half-time.
        func test(_ rate:Double) {
            let period=60/rate
            let count=Int((period*hz).rounded())
            var votes=[Double](repeating:0,count:count)
            for p in candidate {
                let beats=(p.time-anchor)/period
                let z=Int(((beats-floor(beats))*Double(count)).rounded())%count
                votes[z]+=p.value
            }
            var score=0.0, index=0
            for j in votes.indices {
                var v=votes[j]
                for k in 1...7 {
                    let l=(j+count-k)%count, r=(j+k)%count
                    v+=(votes[l]+votes[r])*(1-Double(k*k)/64)
                }
                if v>score {score=v;index=j}
            }
            // Faster clocks also collect more accidental matches. Discount
            // the expected mass of a uniform phase distribution.
            let relative=(score-sum*7.5/Double(count))/sqrt(rate)
            if relative>best {
                best=relative
                tempo=rate
                phase=anchor+period*Double(index)/Double(count)
            }
        }
        for i in 220...840 {test(Double(i)*0.25)}
        let center=tempo
        for i in -15...15 {test(center+Double(i)*0.02)}

        // Refine the period by least squares against the annotated beat
        // numbers. Increase the window gradually for long recordings.
        var period=60/tempo
        for limit:Double in [60,180,600,Double.infinity] {
            var w=0.0, n=0.0, nn=0.0, e=0.0, ne=0.0
            for p in peaks where abs(p.time-anchor)<=limit {
                let x=((p.time-phase)/period).rounded()
                let delta=p.time-(phase+x*period)
                guard abs(delta)<0.035 else{continue}
                let mass=p.value*(1-abs(delta)/0.035)
                w+=mass;n+=mass*x;nn+=mass*x*x;e+=mass*delta;ne+=mass*x*delta
            }
            let d=w*nn-n*n
            guard d>0.000001 else{continue}
            let slope=(w*ne-n*e)/d
            phase+=(e-slope*n)/w
            period+=slope
        }
        let rate=60/period
        let whole=rate.rounded()
        tempo=abs(rate-whole)<min(0.10,0.015*rate/max(1,end.time-first.time)) ? whole:(rate*1000).rounded()/1000
        period=60/tempo
        phase=phase.truncatingRemainder(dividingBy:period)
        if phase<0 {phase+=period}
        if phase<0.004 || phase>period-0.004 {phase=0}
        let support=min(1,best*sqrt(center)/sum+7.5/period/hz)
        let confidence=max(0,min(1,(support-0.14)/0.65))
        return BeatGrid(bpm:tempo,origin:phase,confidence:confidence)
    }
}

func audioTrack(_ asset:AVAsset) throws -> AVAssetTrack {
    guard !asset.hasProtectedContent else {throw VizError("Protected audio can’t be opened. Choose a local, unprotected track.")}
    guard let track=asset.tracks(withMediaType:.audio).first else {throw VizError("No readable audio track. Try an unprotected WAV, MP3, M4A or MOV with sound.")}
    return track
}
private func analyzeAsset(_ url:URL, cancelled:()->Bool = {false}) throws -> Timeline {
    let asset=AVURLAsset(url:url,options:[AVURLAssetPreferPreciseDurationAndTimingKey:true])
    let track=try audioTrack(asset)
    let seconds=asset.duration.seconds
    guard seconds.isFinite,seconds>0 else{throw VizError("This file has no playable duration.")}
    let reader=try AVAssetReader(asset:asset)
    let out=AVAssetReaderTrackOutput(track:track,outputSettings:[
        AVFormatIDKey:kAudioFormatLinearPCM,AVLinearPCMIsFloatKey:true,AVLinearPCMBitDepthKey:32,
        AVLinearPCMIsNonInterleaved:false,AVLinearPCMIsBigEndianKey:false])
    guard reader.canAdd(out) else{throw VizError("No decoder for this audio codec.")}
    reader.add(out)
    guard reader.startReading() else{throw reader.error ?? VizError("Unable to read audio.")}
    var frames=[Sound](), dsp:Analyzer?
    var position=0
    while reader.status == .reading {
        if cancelled(){reader.cancelReading();throw CancellationError()}
        let more = try autoreleasepool { () throws -> Bool in
            guard let sample=out.copyNextSampleBuffer() else{return false}
            guard let data=CMSampleBufferGetDataBuffer(sample),let fmt=sample.formatDescription,
                  let desc=CMAudioFormatDescriptionGetStreamBasicDescription(fmt)?.pointee,
                  (8000...768000).contains(desc.mSampleRate),(1...64).contains(desc.mChannelsPerFrame) else{throw VizError("Audio format is unreadable.")}
            let rate=desc.mSampleRate
            if dsp==nil{dsp=Analyzer(rate:rate)}
            let channels=Int(desc.mChannelsPerFrame)
            let bytes=CMBlockBufferGetDataLength(data)
            var a=[Float](repeating:0,count:bytes/4)
            let ok=a.withUnsafeMutableBytes { raw -> Bool in
                guard let p=raw.baseAddress,raw.count==bytes else{return false}
                return CMBlockBufferCopyDataBytes(data,atOffset:0,dataLength:bytes,destination:p)==0
            }
            guard ok else {throw VizError("Couldn’t decode audio samples.")}
            let pts=sample.presentationTimeStamp.seconds
            if pts.isFinite {
                let expected=Int((max(-seconds,min(seconds,pts))*rate).rounded())
                while expected-position>16 {
                    if cancelled(){reader.cancelReading();throw CancellationError()}
                    let n=min(16384,expected-position)
                    dsp?.feed([Float](repeating:0,count:n*channels),channels:channels){frames.append($0)}
                    position+=n
                }
                if position-expected>16{a.removeFirst(min((position-expected)*channels,a.count))}
            }
            dsp?.feed(a,channels:channels){frames.append($0)}
            position+=a.count/channels
            return true
        }
        if !more {break}
    }
    if let error=reader.error {throw error}
    guard let dsp=dsp,position>0 else{throw VizError("No audio samples decoded.")}
    dsp.finish{frames.append($0)}
    if seconds>Double(frames.count)/Timeline.hz {
        var rest=Sound()
        rest.bands.travel=frames.last?.bands.travel ?? 0
        rest.bands.position=frames.last?.bands.position ?? 0
        frames.append(contentsOf:repeatElement(rest,count:max(0,Int(ceil(seconds*Timeline.hz))-frames.count)))
    }
    return Timeline(url:url,frames:frames,duration:seconds)
}

// AudioToolbox also handles PCM or compressed audio files in environments
// where the AVFoundation media service cannot open a reader.
private func analyzeAudioFile(_ url: URL, cancelled:()->Bool) throws -> Timeline {
    var handle:ExtAudioFileRef?
    guard ExtAudioFileOpenURL(url as CFURL,&handle)==noErr,let file=handle else{throw VizError("Unsupported audio container.")}
    defer{ExtAudioFileDispose(file)}
    var fmt=AudioStreamBasicDescription(), bytes=UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    guard ExtAudioFileGetProperty(file,kExtAudioFileProperty_FileDataFormat,&bytes,&fmt)==noErr else{throw VizError("Unknown audio format.")}
    let rate=fmt.mSampleRate
    let channels=Int(fmt.mChannelsPerFrame)
    guard rate.isFinite,(8000...768000).contains(rate),(1...64).contains(channels) else{throw VizError("Unsupported channel count or sample rate.")}
    var output=AudioStreamBasicDescription(mSampleRate:rate,mFormatID:kAudioFormatLinearPCM,mFormatFlags:kAudioFormatFlagsNativeFloatPacked,mBytesPerPacket:UInt32(4*channels),mFramesPerPacket:1,mBytesPerFrame:UInt32(4*channels),mChannelsPerFrame:UInt32(channels),mBitsPerChannel:32,mReserved:0)
    guard ExtAudioFileSetProperty(file,kExtAudioFileProperty_ClientDataFormat,bytes,&output)==noErr else{throw VizError("Cannot decode this audio.")}
    let a=Analyzer(rate:rate)
    var frames=[Sound](),count=0
    var samples=[Float](repeating:0,count:16384*channels)
    while true {
        if cancelled(){throw CancellationError()}
        var n:UInt32=16384
        let rc=samples.withUnsafeMutableBytes {ptr -> OSStatus in
            let b=AudioBuffer(mNumberChannels:UInt32(channels),mDataByteSize:UInt32(ptr.count),mData:ptr.baseAddress)
            var list=AudioBufferList(mNumberBuffers:1,mBuffers:b)
            return ExtAudioFileRead(file,&n,&list)
        }
        guard rc==noErr else{throw VizError("The audio stream is unreadable.")}
        guard n>0 else{break}
        let size=Int(n)
        count+=size
        a.feed(samples,channels:channels,count:size){frames.append($0)}
    }
    guard count>0 else { throw VizError("Empty audio file.") }
    a.finish{frames.append($0)}
    return Timeline(url:url,frames:frames,duration:Double(count)/rate)
}
func analyze(_ url:URL,cancelled:()->Bool={false}) throws -> Timeline {
    let movie=["mp4","mov","m4v","mkv","webm"].contains(url.pathExtension.lowercased())
    if !movie,let t=try? analyzeAudioFile(url,cancelled:cancelled){return t}
    if cancelled(){throw CancellationError()}
    do {return try analyzeAsset(url,cancelled:cancelled)}
    catch {
        if movie,let t=try? analyzeAudioFile(url,cancelled:cancelled){return t}
        throw error
    }
}
