import Foundation
import Darwin
struct FFmpeg {
    // Match the exporter's clock. Decoding a video straight to a WAV would
    // otherwise erase initial silence before its first timestamped sample.
    static let audioClock = "aresample=48000:async=1:first_pts=0"
    static var binary: URL? {
        #if !os(macOS)
        return nil // no helper processes on iPhone: AVFoundation decodes alone
        #else
        let paths=[ProcessInfo.processInfo.environment["ABVIZ_FFMPEG"] ?? ProcessInfo.processInfo.environment["ABYVIZ_FFMPEG"] ?? "",
                   "/opt/homebrew/bin/ffmpeg","/usr/local/bin/ffmpeg","/opt/local/bin/ffmpeg"]
        guard let path=paths.first(where:{!$0.isEmpty && $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath:$0)}) else{return nil}
        return URL(fileURLWithPath:path)
        #endif
    }
    static func open(_ url:URL, cancelled:()->Bool) throws -> Timeline {
        do { return try analyze(url,cancelled:cancelled) }
        catch {
            if cancelled(){throw CancellationError()}
            guard let exe=binary else{throw VizError("Couldn’t open this file. Check for a readable audio track or install FFmpeg for more formats. "+error.localizedDescription)}
            #if os(macOS)
            let target=FileManager.default.temporaryDirectory.appendingPathComponent("AbViz-"+UUID().uuidString+".wav")
            let proc=Process()
            proc.executableURL=exe
            proc.arguments=["-nostdin","-loglevel","error","-xerror","-n","-protocol_whitelist","file,pipe","-i",url.path,
                            "-map","0:a:0","-vn","-af",audioClock,"-ac","2","-ar","48000","-c:a","pcm_s24le","-rf64","auto",target.path]
            proc.standardError=FileHandle.nullDevice
            proc.standardOutput=FileHandle.nullDevice
            do {
                try proc.run()
                while proc.isRunning {
                    if cancelled(){
                        proc.terminate()
                        let deadline=DispatchTime.now()+1.5
                        while proc.isRunning && DispatchTime.now()<deadline { Thread.sleep(forTimeInterval:0.035) }
                        if proc.isRunning { kill(proc.processIdentifier,SIGKILL) }
                        throw CancellationError()
                    }
                    Thread.sleep(forTimeInterval:0.035)
                }
                guard proc.terminationStatus==0 else{throw VizError("No decodable audio found. Try exporting an unprotected stereo WAV.")}
                return try analyze(target,cancelled:cancelled)
            } catch {try? FileManager.default.removeItem(at:target);throw error}
            #else
            _=exe
            throw VizError("Couldn’t open this file. Check for a readable audio track.")
            #endif
        }
    }
}
