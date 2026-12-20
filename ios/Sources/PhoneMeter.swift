import AVFoundation
import QuartzCore

/// The iPhone's LiveMeter. The Mac taps the selected player's own output (Core Audio process
/// tap); iOS doesn't let one app hear another, so the iPhone listens through its microphone
/// and feeds the same LiveBank: the same bands, onsets and strokes. Nothing is recorded or
/// saved, as on the Mac.
final class LiveMeter {
    private let engine=AVAudioEngine()
    private var generation=UUID()
    private var running=false
    private(set) var bank:LiveBank?

    func start(_ source:MusicSource,completion:@escaping(String?)->Void){
        stop()
        let key=generation
        AVAudioApplication.requestRecordPermission{ [weak self] granted in
            DispatchQueue.main.async{
                guard let self,key==self.generation else{return}
                guard granted else{
                    completion("Allow the microphone for AbViz Flow in Settings to follow the sound.")
                    return
                }
                do {
                    try PhoneAudio.listen()
                    let input=self.engine.inputNode
                    let format=input.outputFormat(forBus:0)
                    guard format.sampleRate>0,format.channelCount>0 else{
                        throw VizError("This iPhone has no microphone input right now.")
                    }
                    let bank=LiveBank(format.sampleRate)
                    input.removeTap(onBus:0)
                    // Float32, deinterleaved: the layout LiveBank.consume reads.
                    input.installTap(onBus:0,bufferSize:256,format:format){ buffer,_ in
                        bank.consume(buffer.audioBufferList)
                    }
                    self.engine.prepare()
                    try self.engine.start()
                    self.running=true
                    self.bank=bank
                    completion(nil)
                } catch {
                    self.stop()
                    completion(error.localizedDescription)
                }
            }
        }
    }
    func stop(){
        generation=UUID();bank=nil
        if running {engine.inputNode.removeTap(onBus:0);engine.stop();running=false}
        PhoneAudio.stopListening()
    }
}

/// One audio session for the app: local tracks play out loud; listening keeps playing other
/// apps' music (mixing, through the speaker or headphones).
enum PhoneAudio {
    private static var listening=false
    /// Only the category: the session becomes active when AbViz plays a track (AVPlayer does
    /// that), so opening the app never stops other apps' music or a call.
    static func playback(){
        guard !listening else{return}
        try? AVAudioSession.sharedInstance().setCategory(.playback,mode:.default)
    }
    static func listen() throws {
        let session=AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord,mode:.measurement,
                                options:[.mixWithOthers,.defaultToSpeaker,.allowBluetoothA2DP])
        try session.setActive(true)
        listening=true
    }
    static func stopListening(){
        guard listening else{return}
        listening=false
        let session=AVAudioSession.sharedInstance()
        try? session.setActive(false,options:.notifyOthersOnDeactivation)
        try? session.setCategory(.playback,mode:.default)
    }
}
