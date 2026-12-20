#if os(macOS)
import AppKit
#endif
import CoreAudio
import QuartzCore
import os

#if os(macOS)
// Allowlist the selected desktop player and audio helpers inside its app.
// A missing player must never fall back to the system mix.
enum OutputMatch {
    static func matches(_ source:MusicSource,_ id:String?,_ binary:URL?,_ root:URL?)->Bool {
        guard source != .output else{return false}
        if id==source.bundleID{return true}
        guard let path=binary?.standardizedFileURL.path,let app=root?.standardizedFileURL.path else{return false}
        return path.hasPrefix(app+"/Contents/")
    }
    static func objects(_ source:MusicSource)->[AudioObjectID]{
        guard source != .output else{return []}
        let system=AudioObjectID(kAudioObjectSystemObject)
        var a=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyProcessObjectList,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var bytes:UInt32=0
        guard AudioObjectGetPropertyDataSize(system,&a,0,nil,&bytes)==noErr,bytes>0,bytes<=65536 else{return []}
        var ids=[AudioObjectID](repeating:0,count:Int(bytes)/4)
        guard AudioObjectGetPropertyData(system,&a,0,nil,&bytes,&ids)==noErr else{return []}
        let root=NSWorkspace.shared.urlForApplication(withBundleIdentifier:source.bundleID)
        return ids.filter{ id in
            var pid:pid_t=0,size=UInt32(MemoryLayout<pid_t>.size)
            a.mSelector=kAudioProcessPropertyPID
            guard AudioObjectGetPropertyData(id,&a,0,nil,&size,&pid)==noErr,pid>0 else{return false}
            if let app=NSRunningApplication(processIdentifier:pid),matches(source,app.bundleIdentifier,app.executableURL,root){return true}
            // Some HAL audio helpers have no NSRunningApplication entry.
            var name:Unmanaged<CFString>?
            size=UInt32(MemoryLayout.size(ofValue:name))
            a.mSelector=kAudioProcessPropertyBundleID
            guard AudioObjectGetPropertyData(id,&a,0,nil,&size,&name)==noErr,let bundle=name?.takeRetainedValue() as String? else{return false}
            return bundle==source.bundleID || (source == .spotify && bundle.hasPrefix("com.spotify.client.helper"))
        }
    }
}
#endif

private struct Ring {
    var frames=[Bands](repeating:Bands(),count:720)
    var end=0,valid=0,epoch=0
    var attackAt=0.0
    var stamp=0.0,audible = -Double.infinity
    mutating func put(_ b:Bands,at t:Double){
        frames[end]=b;end=(end+1)%frames.count;valid=min(valid+1,frames.count)
        stamp=t
        if max(b.low,b.mid,b.high)>0.008{audible=t}
    }
    func read(_ lag:Double)->Bands{
        let p=max(0,lag*200),i=Int(p)
        guard i<valid else{return Bands()}
        let index=(end+frames.count-1-i)%frames.count
        let next=i+1<valid ? frames[(index+frames.count-1)%frames.count]:Bands()
        return Bands.mix(frames[index],next,Float(p-Double(i)))
    }
}

// The audio thread owns the filter state. The preallocated history stores
// only levels. Never wait on the display or allocate audio buffers here.
final class LiveBank {
    private let ring=OSAllocatedUnfairLock(initialState:Ring())
    // Take a bounded snapshot on the reader. Never retain the writer's
    // array (copy-on-write would allocate in the audio callback).
    private let snapshot=OSAllocatedUnfairLock(initialState:Ring())
    private let meter:SongMeter
    private var accum=0.0,epoch=0
    private let rate:Double
    init(_ rate:Double){self.rate=rate;meter=SongMeter(rate:rate)}
    func consume(_ list:UnsafePointer<AudioBufferList>){
        let buffers=UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating:list))
        guard let first=buffers.first,let p=first.mData,first.mNumberChannels>0 else{return}
        let channels=Int(first.mNumberChannels),count=Int(first.mDataByteSize)/4/channels
        let lhs=p.assumingMemoryBound(to:Float.self)
        var rhs:UnsafePointer<Float>?
        if channels==1 && buffers.count>1 && buffers[1].mDataByteSize>=first.mDataByteSize,let r=buffers[1].mData{
            rhs=UnsafePointer(r.assumingMemoryBound(to:Float.self))
        }
        if let next=ring.withLockIfAvailable({$0.epoch}),next != epoch {
            epoch=next;meter.reset();accum=0
        }
        let now=CACurrentMediaTime()
        for n in 0..<count{
            let l=lhs[n*channels],r=channels>1 ? lhs[n*channels+1]:(rhs?[n] ?? l)
            meter.sample(l.isFinite ? max(-1,min(1,l)):0,0)
            meter.sample(r.isFinite ? max(-1,min(1,r)):0,1)
            accum+=200
            if accum>=rate {
                accum-=rate
                let frame=meter.frame(),time=now-Double(count-n-1)/rate
                _=ring.withLockIfAvailable { r in
                    if r.epoch==epoch {
                        r.put(frame,at:time)
                        if meter.triggered {r.attackAt=now}
                    }
                }
            }
        }
    }
    func clear(){ring.withLock{$0.epoch+=1;$0.valid=0;$0.attackAt=0;$0.audible = -.infinity}}
    func signal(delay:Double=0,attack:((Double)->Void)?=nil)->Response? {
        let t=CACurrentMediaTime()
        return snapshot.withLock{ window in
            ring.withLock { source in
                window.valid=source.valid;window.end=source.end
                window.stamp=source.stamp;window.audible=source.audible;window.attackAt=source.attackAt
                window.frames.withUnsafeMutableBufferPointer{ out in
                    source.frames.withUnsafeBufferPointer{ input in
                        out.baseAddress!.update(from:input.baseAddress!,count:input.count)
                    }
                }
            }
            let age=t-window.stamp
            guard window.valid>0,age<0.32,t-window.audible<3.4 else{return nil}
            if delay==0,window.attackAt>0,t-window.attackAt<0.15 {attack?(window.attackAt)}
            var result=Response.read{window.read(max(0,$0+delay-age))}
            // Only continue an already measured gesture for up to one
            // short audio packet. Never predict or fabricate a strike.
            if age>delay,let position=result.position,position>0 {
                let step=min(0.016,age-delay)
                result.position=min(ceil(position),position+step*result.positionRate*exp(-step*4))
                result.travel=(result.travel ?? 0)+step*result.velocity
            }
            return result
        }
    }
}

#if os(macOS)
// The process tap. The iPhone's LiveMeter (microphone) is in ios/Sources/PhoneMeter.swift.
// The two tap types have opposite meanings for an empty process list.
// Keep them separate and fail closed if a player has no output process.
enum TapScope {
    case player([AudioObjectID])
    case allOutput
    func descriptionForTap() throws -> CATapDescription {
        let desc:CATapDescription
        switch self {
        case let .player(ids):
            guard !ids.isEmpty else{throw VizError("Play on this Mac, then try again.")}
            desc=CATapDescription(stereoMixdownOfProcesses:ids)
            desc.isExclusive=false
        case .allOutput:
            // AbViz pauses its local player before the session starts.
            desc=CATapDescription(stereoGlobalTapButExcludeProcesses:[])
            desc.isExclusive=true
        }
        desc.name="AbViz Flow";desc.uuid=UUID();desc.isPrivate=true
        desc.muteBehavior = .unmuted
        return desc
    }
}

private final class TapDevice {
    var tap:AudioObjectID=0,device:AudioObjectID=0,io:AudioDeviceIOProcID?
    func start(_ scope:TapScope)throws->LiveBank{
        let desc=try scope.descriptionForTap()
        guard AudioHardwareCreateProcessTap(desc,&tap)==noErr,tap != 0 else{
            throw VizError("Check System Audio Recording access for AbViz Flow, then try again.")
        }
        var address=AudioObjectPropertyAddress(mSelector:kAudioTapPropertyFormat,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var fmt=AudioStreamBasicDescription(),size=UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(tap,&address,0,nil,&size,&fmt)==noErr,fmt.mFormatID==kAudioFormatLinearPCM,
          fmt.mFormatFlags & kAudioFormatFlagIsFloat != 0,fmt.mBitsPerChannel==32,(8000...384000).contains(fmt.mSampleRate)
        else{throw VizError("This output format is unavailable. Try the Mac speakers.")}
        let sub:[String:Any]=[kAudioSubTapUIDKey:desc.uuid.uuidString,kAudioSubTapDriftCompensationKey:true]
        let options:[String:Any]=[kAudioAggregateDeviceNameKey:"AbViz Flow meter",kAudioAggregateDeviceUIDKey:UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey:true,kAudioAggregateDeviceIsStackedKey:false,
            kAudioAggregateDeviceTapAutoStartKey:true,kAudioAggregateDeviceTapListKey:[sub]]
        guard AudioHardwareCreateAggregateDevice(options as CFDictionary,&device)==noErr,device != 0 else{
            throw VizError("Couldn’t open this audio output. Try reconnecting.")
        }
        let meter=LiveBank(fmt.mSampleRate)
        let result=AudioDeviceCreateIOProcIDWithBlock(&io,device,nil){_,input,_,_,_ in meter.consume(input)}
        guard result==noErr,let io,AudioDeviceStart(device,io)==noErr else{
            throw VizError("Check System Audio Recording access for AbViz Flow. Timing is still linked.")
        }
        return meter
    }
    func stop(){
        if let io{AudioDeviceStop(device,io);AudioDeviceDestroyIOProcID(device,io);self.io=nil}
        if device != 0{AudioHardwareDestroyAggregateDevice(device);device=0}
        if tap != 0{AudioHardwareDestroyProcessTap(tap);tap=0}
    }
    deinit{stop()}
}

final class LiveMeter {
    private let queue=DispatchQueue(label:"studio.abviz.meter",qos:.userInitiated)
    private var device:TapDevice?
    private var generation=UUID()
    private(set) var bank:LiveBank?
    func start(_ source:MusicSource,completion:@escaping(String?)->Void){
        stop()
        let key=generation
        let scope:TapScope = source == .output ? .allOutput : .player(OutputMatch.objects(source))
        queue.async{[weak self] in
            guard let self else{return}
            let tap=TapDevice()
            do{
                let bank=try tap.start(scope)
                self.device=tap
                DispatchQueue.main.async{
                    guard key==self.generation else{return}
                    self.bank=bank;completion(nil)
                }
            }catch{
                tap.stop()
                DispatchQueue.main.async{
                    guard key==self.generation else{return}
                    completion(error.localizedDescription)
                }
            }
        }
    }
    func stop(){
        generation=UUID();bank=nil
        queue.async{ [weak self] in self?.device?.stop();self?.device=nil }
    }
}
#endif
