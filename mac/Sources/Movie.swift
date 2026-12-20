import AVFoundation
import VideoToolbox
import CoreGraphics
import Foundation
import Darwin

/// Integer ratios keep long clips on the same time grid as an editor or DAW.
struct FrameRate: Hashable {
    let numerator: Int
    let denominator: Int
    var value: Double { Double(numerator) / Double(denominator) }
    var ratio: String { "\(numerator)/\(denominator)" }
    var label: String {
        if denominator == 1 { return "\(numerator)" }
        if denominator == 1001, let name=Self.ntsc.first(where: { $0.value == numerator })?.key { return name }
        return ratio
    }

    private static let ntsc = ["23.976":24000, "29.97":30000, "47.952":48000,
                               "59.94":60000, "119.88":120000, "239.76":240000]
    private static func gcd(_ a:Int, _ b:Int) -> Int {
        var x=a, y=b
        while y != 0 { (x,y)=(y,x%y) }
        return x
    }

    /// Fractions are always literal. Enter 2997/100 for precisely 29.97.
    init?(_ text:String) {
        let number=text.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
        guard (1...32).contains(number.count) else { return nil }
        func integer(_ string:String) -> Int? {
            guard !string.isEmpty,string.utf8.allSatisfy({ $0>=48 && $0<=57 }) else{return nil}
            return Int(string)
        }
        var n:Int,d:Int
        if number.contains("/") {
            let parts=number.components(separatedBy:"/").map{$0.trimmingCharacters(in:.whitespaces)}
            guard parts.count==2,let top=integer(parts[0]),let bottom=integer(parts[1]) else{return nil}
            n=top;d=bottom
        } else {
            let parts=number.components(separatedBy:".")
            guard parts.count<=2,integer(parts[0]) != nil else{return nil}
            var digits=parts.count==2 ? parts[1] : ""
            while digits.last=="0" {digits.removeLast()}
            let canonical=parts[0]+(digits.isEmpty ? "" : "."+digits)
            if let preset=Self.ntsc[canonical] {
                n=preset;d=1001
            } else {
                guard digits.count<=6,let top=integer(parts[0]+digits) else{return nil}
                n=top;d=(0..<digits.count).reduce(1) { a,_ in a*10 }
            }
        }
        guard n>0,d>0 else{return nil}
        let g=Self.gcd(n,d)
        n/=g;d/=g
        guard n<=Int(Int32.max),n>=d,n<=d*240 else{return nil}
        numerator=n;denominator=d
    }

    // Most rates can represent every 48 kHz audio sample and video frame
    // exactly on one clock. Unusual ratios keep exact frame intervals.
    var timescale: Int32 {
        let multiple=48000/Self.gcd(48000,numerator)
        if numerator*multiple <= 600_000_000 {return Int32(numerator*multiple)}
        return Int32(numerator*max(1,600_000/numerator))
    }
    func interval(_ index:Int) -> CMTime {
        let units=Int(timescale)/numerator*denominator
        return CMTime(value:Int64(index)*Int64(units),timescale:timescale)
    }
}

enum MovieFormat: String, CaseIterable, Hashable {
    case h264, hevc, proResProxy, proResLT, proRes, proResHQ, webm, av1, archive

    var title: String {
        switch self {
        case .h264: return "H.264 · MP4"
        case .hevc: return "HEVC · MP4"
        case .proResProxy: return "ProRes 422 Proxy · MOV"
        case .proResLT: return "ProRes 422 LT · MOV"
        case .proRes: return "ProRes 422 · MOV"
        case .proResHQ: return "ProRes 422 HQ · MOV"
        case .webm: return "VP9 · WebM"
        case .av1: return "AV1 · MP4"
        case .archive: return "FFV1 lossless · MKV"
        }
    }
    var ext:String {
        switch self {
        case .h264, .hevc, .av1: return "mp4"
        case .webm: return "webm"
        case .archive: return "mkv"
        default: return "mov"
        }
    }
    var needsFFmpeg:Bool { codec == nil }
    var audioLabel:String {
        if self == .webm {return "Opus · 192 kb/s"}
        if ext=="mp4" {return "AAC · 320 kb/s"}
        return "PCM · 24-bit"
    }
    fileprivate var codec:AVVideoCodecType? {
        switch self {
        case .h264: return .h264
        case .hevc: return .hevc
        case .proResProxy: return .proRes422Proxy
        case .proResLT: return .proRes422LT
        case .proRes: return .proRes422
        case .proResHQ: return .proRes422HQ
        case .webm, .av1, .archive: return nil
        }
    }
    fileprivate var proResProfile:String? {
        switch self {
        case .proResProxy: return "proxy"
        case .proResLT: return "lt"
        case .proRes: return "standard"
        case .proResHQ: return "hq"
        default: return nil
        }
    }
}

/// One export, run on a worker queue. Only cancel() is called from another queue.
final class MovieJob {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    private func check() throws {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { throw CancellationError() }
    }

    private struct Plan {
        let timeline: Timeline
        let source: URL
        let look: Look
        let width: Int
        let height: Int
        let fps: FrameRate
        let format: MovieFormat
        let frameCount: Int
        let firstSample:Int64
        let lastSample:Int64

        var proRes: Bool { format.ext=="mov" }
        var keyInterval: Int { Int(ceil(2*fps.value)) }
        var start:CMTime {CMTime(value:firstSample,timescale:48_000)}
        var end:CMTime {CMTime(value:lastSample,timescale:48_000)}
        var range:CMTimeRange { CMTimeRange(start:start,end:end) }
        func time(_ index: Int) -> CMTime {
            let origin=CMTimeConvertScale(start,timescale:fps.timescale,method:.roundHalfAwayFromZero)
            return CMTimeAdd(origin,fps.interval(index))
        }

        // The playhead always receives absolute source time, including after a trim.
        // Native frames already include the source image. The external encoder
        // receives a premultiplied transparent layer for its video compositor.
        func paint(_ index: Int, into base: UnsafeMutableRawPointer, stride: Int,
                   footage: MovieFootage? = nil) throws {
            let t = start.seconds + fps.interval(index).seconds
            let flags = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            guard let c = CGContext(data:base,width:width,height:height,bitsPerComponent:8,bytesPerRow:stride,
                                    space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:flags) else {
                throw VizError("Couldn’t prepare the video drawing surface.")
            }
            let rect=CGRect(x:0,y:0,width:width,height:height)
            if let footage=footage {
                try footage.draw(c,rect:rect,at:t)
            } else {
                c.clear(rect)
            }
            look.draw(c,rect:rect,time:t,timeline:timeline)
            c.flush()
        }
    }

    func run(timeline:Timeline, look:Look, width:Int, height:Int,
             fps:FrameRate, format:MovieFormat, start:Double, end:Double,
             output:URL, original:URL? = nil, exclusive:Bool=false, progress:@escaping(Double)->Void) throws {
        try check()
        guard timeline.duration.isFinite, timeline.duration>0, !timeline.frames.isEmpty,
              start.isFinite,end.isFinite,start>=0,end>start,end<=timeline.duration+0.000001,
              end < Double(Int64.max)/Double(Int32.max),
              (end-start)*fps.value < Double(Int32.max) else {
            throw VizError("Choose an in point and an out point inside the loaded track.")
        }
        guard (16...8192).contains(width),(16...8192).contains(height),width%2==0,height%2==0 else {
            throw VizError("Width and height must be even numbers between 16 and 8192.")
        }
        let first=Int64((start*48000).rounded())
        let last=Int64((min(end,timeline.duration)*48000).rounded())
        guard last>first else {throw VizError("The clip is shorter than one audio sample.")}
        let fileManager = FileManager.default
        guard output.isFileURL, timeline.url.isFileURL, fileManager.isReadableFile(atPath: timeline.url.path) else {
            throw VizError("Reopen the original audio and select a local output file.")
        }
        // A transcoded source has two paths to protect. Resolve aliases and
        // compare file identifiers for hard links and case-insensitive disks.
        let source=original ?? timeline.url
        guard !look.video || (source.isFileURL && fileManager.isReadableFile(atPath:source.path)) else {
            throw VizError("Reopen the original movie to include its picture.")
        }
        let dst = output.standardizedFileURL.resolvingSymlinksInPath()
        let destinationID = try? dst.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        for input in Set([timeline.url, original ?? timeline.url]) {
            let src = input.standardizedFileURL.resolvingSymlinksInPath()
            let sourceID = try? src.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
            guard src.path != dst.path, sourceID?.isEqual(destinationID) != true else {
                throw VizError("Choose a different file name to keep your source intact.")
            }
        }
        guard output.pathExtension.lowercased()==format.ext else {
            throw VizError("Use a .\(format.ext) file name for \(format.title).")
        }
        // Render beside the destination so the last rename is on the same volume.
        let stage = output.deletingLastPathComponent()
            .appendingPathComponent(".abviz-" + UUID().uuidString)
            .appendingPathExtension(format.ext)
        defer { try? fileManager.removeItem(at: stage) }
        let exactFrames=Double(last-first)/48000*fps.value
        let count=max(1,Int(ceil(exactFrames-2*exactFrames.ulp)))
        let plan = Plan(timeline:timeline,source:source,look:look,width:width,height:height,
                        fps:fps,format:format,frameCount:count,
                        firstSample:first,lastSample:last)
        var reported = 0.0
        var lastReport = ProcessInfo.processInfo.systemUptime
        progress(0)
        func report(_ completed: Int) {
            let value = 0.985 * Double(completed) / Double(count)
            let now = ProcessInfo.processInfo.systemUptime
            if value > reported && (now - lastReport >= 0.08 || completed == count) {
                reported = value
                lastReport = now
                progress(value)
            }
        }

        try check()
        if format.needsFFmpeg {
            guard let binary=FFmpeg.binary else {
                throw VizError("\(format.title) requires a local FFmpeg installation. Choose H.264, HEVC or ProRes for native encoding.")
            }
            try external(plan,stage,binary,report)
        } else {
            do {
                try native(plan, stage, report)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try check()
                let message = error.localizedDescription
                guard let binary = FFmpeg.binary else {
                    throw VizError("macOS couldn’t export this movie. \(message) Try a lower size or frame rate. An optional FFmpeg installation can handle additional codecs.")
                }
                try? fileManager.removeItem(at: stage)
                do {
                    reported=0
                    lastReport=ProcessInfo.processInfo.systemUptime
                    progress(0)
                    try external(plan, stage, binary, report)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    throw VizError("macOS export failed. \(message) FFmpeg also failed. \(error.localizedDescription)")
                }
            }
        }
        guard let size = try stage.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 else {
            throw VizError("The encoder produced an empty file.")
        }
        try check()
        let result = exclusive ? renamex_np(stage.path,output.path,UInt32(RENAME_EXCL)) : rename(stage.path,output.path)
        guard result == 0 else {
            throw VizError("Couldn’t save the movie. " + String(cString: strerror(errno)))
        }
        progress(1)
    }

    private func videoSettings(_ p: Plan, codec:AVVideoCodecType) -> [String: Any] {
        var result: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: p.width, AVVideoHeightKey: p.height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ]
        ]
        if !p.proRes {
            let target=Int(Double(p.width*p.height)*p.fps.value*(codec == .hevc ? 0.19 : 0.28))
            var options:[String:Any] = [
                AVVideoAverageBitRateKey: min(150_000_000,max(4_000_000,target)),
                AVVideoExpectedSourceFrameRateKey: p.fps.value,
                AVVideoMaxKeyFrameIntervalKey: p.keyInterval
            ]
            if codec == .h264 {options[AVVideoProfileLevelKey]=AVVideoProfileLevelH264HighAutoLevel}
            result[AVVideoCompressionPropertiesKey]=options
        }
        return result
    }

    private func native(_ p: Plan, _ stage: URL, _ report: (Int) -> Void) throws {
        let writer = try AVAssetWriter(outputURL: stage, fileType: p.proRes ? .mov : .mp4)
        guard let codec=p.format.codec else{throw VizError("This codec needs FFmpeg.")}
        let videoConfig = videoSettings(p,codec:codec)
        var audioConfig: [String: Any] = [AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2]
        if p.proRes {
            audioConfig[AVFormatIDKey] = kAudioFormatLinearPCM
            audioConfig[AVLinearPCMBitDepthKey] = 24
            audioConfig[AVLinearPCMIsFloatKey] = false
            audioConfig[AVLinearPCMIsBigEndianKey] = false
            audioConfig[AVLinearPCMIsNonInterleaved] = false
        } else {
            audioConfig[AVFormatIDKey] = kAudioFormatMPEG4AAC
            audioConfig[AVEncoderBitRateKey] = 320000
        }
        guard writer.canApply(outputSettings: videoConfig, forMediaType: .video),
              writer.canApply(outputSettings: audioConfig, forMediaType: .audio) else {
            throw VizError("The selected audio or video encoder isn’t available.")
        }
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: videoConfig)
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: audioConfig)
        video.mediaTimeScale = p.fps.timescale
        writer.movieTimeScale = p.fps.timescale
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: p.width, kCVPixelBufferHeightKey as String: p.height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()
        ])
        guard writer.canAdd(video) else { throw VizError("Couldn’t add the video track.") }
        writer.add(video)
        guard writer.canAdd(audio) else { throw VizError("Couldn’t add the audio track.") }
        writer.add(audio)
        writer.shouldOptimizeForNetworkUse = !p.proRes
        guard writer.startWriting() else { throw writer.error ?? VizError("Video encoder unavailable.") }
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.startSession(atSourceTime: p.start)
        guard let pool = adaptor.pixelBufferPool else { throw VizError("Couldn’t initialize the frame pool.") }

        let asset = AVURLAsset(url: p.timeline.url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let track = try audioTrack(asset)
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = p.range
        let samples = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
            AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false
        ])
        samples.alwaysCopiesSampleData = false
        guard reader.canAdd(samples) else { throw VizError("Couldn’t decode the soundtrack.") }
        reader.add(samples)
        guard reader.startReading() else { throw reader.error ?? VizError("Audio reader unavailable.") }
        defer { if reader.status == .reading { reader.cancelReading() } }

        let footage = p.look.video ? try MovieFootage(url:p.source,start:p.start,end:p.end) : nil
        var index = 0
        var audioDone = false
        var heardAudio = false
        var lastWrite = ProcessInfo.processInfo.systemUptime
        while index < p.frameCount || !audioDone {
            try check()
            guard writer.status == .writing else { throw writer.error ?? VizError("Video writer stopped.") }
            var advanced = false
            // Interleave ready tracks so a full audio or video queue can never block its peer.
            if !audioDone && audio.isReadyForMoreMediaData {
                try autoreleasepool {
                    if let data = samples.copyNextSampleBuffer() {
                        guard audio.append(data) else { throw writer.error ?? VizError("Couldn’t write audio.") }
                        heardAudio = true
                    } else {
                        guard reader.status == .completed, heardAudio else {
                            throw reader.error ?? VizError("No complete audio track was decoded.")
                        }
                        audio.markAsFinished()
                        audioDone = true
                    }
                }
                advanced = true
            }
            if index < p.frameCount && video.isReadyForMoreMediaData {
                try autoreleasepool {
                    var pixel: CVPixelBuffer?
                    guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixel) == kCVReturnSuccess,
                          let pixel = pixel else { throw VizError("Couldn’t allocate a video frame.") }
                    do {
                        guard CVPixelBufferLockBaseAddress(pixel, []) == kCVReturnSuccess else {
                            throw VizError("Couldn’t access the video buffer.")
                        }
                        defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
                        guard let dst = CVPixelBufferGetBaseAddress(pixel) else { throw VizError("Empty video buffer.") }
                        try p.paint(index, into: dst, stride: CVPixelBufferGetBytesPerRow(pixel),footage:footage)
                    }
                    try check()
                    guard adaptor.append(pixel, withPresentationTime: p.time(index)) else {
                        throw writer.error ?? VizError("Couldn’t write frame \(index + 1).")
                    }
                }
                index += 1
                if index == p.frameCount { video.markAsFinished() }
                report(index)
                advanced = true
            }
            if advanced {
                lastWrite = ProcessInfo.processInfo.systemUptime
            } else {
                if ProcessInfo.processInfo.systemUptime - lastWrite > 60 { throw VizError("The encoder stalled.") }
                Thread.sleep(forTimeInterval: 0.003)
            }
        }
        try check()
        guard writer.status == .writing else { throw writer.error ?? VizError("Encoding failed.") }
        writer.endSession(atSourceTime: p.end)
        let completion = DispatchSemaphore(value: 0)
        writer.finishWriting { completion.signal() }
        let deadline = DispatchTime.now() + 180
        while completion.wait(timeout: .now() + 0.05) == .timedOut {
            try check()
            if DispatchTime.now() > deadline { throw VizError("The encoder did not finish in time.") }
        }
        guard writer.status == .completed else { throw writer.error ?? VizError("Couldn’t finalize the movie.") }
    }

    // An optional local FFmpeg installation lets older or restricted hosts use
    // the same frame generator. No shell, live app audio or network protocols.
    private func external(_ p: Plan, _ stage: URL, _ binary: URL, _ report: (Int) -> Void) throws {
        #if os(macOS)
        let proc = Process()
        proc.executableURL = binary
        let yuv = p.proRes ? "yuv422p10le" : "yuv420p"
        let videoFilter = "scale=in_range=full:out_range=tv:out_color_matrix=bt709,format=\(yuv)," +
            "setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709:range=tv"
        // Trim after resampling to a common clock. Rebase audio PTS only after
        // excluding the prefix. Never pull extra music into a partial last frame.
        let audioFilter=FFmpeg.audioClock + "," +
            "atrim=start_sample=\(p.firstSample):end_sample=\(p.lastSample)," +
            "asetpts=PTS-STARTPTS,apad=whole_len=\(p.lastSample-p.firstSample)"
        var args = ["-nostdin", "-hide_banner", "-loglevel", "error", "-n", "-xerror", "-abort_on", "empty_output_stream",
                    "-protocol_whitelist", "pipe", "-f", "rawvideo", "-pixel_format", "bgra",
                    "-video_size", "\(p.width)x\(p.height)", "-framerate", p.fps.ratio, "-i", "pipe:0",
                    "-protocol_whitelist", "file,pipe", "-i", p.timeline.url.path]
        if p.look.video {
            args += ["-protocol_whitelist","file,pipe","-i",p.source.path]
            // Use the exact number and PTS of the supplied overlay frames as
            // the clock. FFmpeg applies the track’s display rotation on input.
            // Delayed video tracks remain black until the first frame. Use the
            // display aspect ratio, including any non-square source pixels.
            let w=p.width,h=p.height
            let composite="[0:v:0]settb=AVTB,split[ink][clock];" +
                "[clock]drawbox=x=0:y=0:w=iw:h=ih:color=black:t=fill:replace=1,format=bgr0[matte];" +
                "[2:v:0]settb=AVTB,setpts=PTS-\(p.firstSample)/48000/TB," +
                "scale=w='max(2,2*trunc(min(\(w),\(h)*dar)/2))':" +
                "h='max(2,2*trunc(min(\(h),\(w)/dar)/2))'," +
                "setsar=1,format=bgra[clip];" +
                "[matte][clip]overlay=x=(W-w)/2:y=(H-h)/2:format=rgb:eof_action=pass[base];" +
                "[base][ink]overlay=format=rgb:shortest=1:alpha=premultiplied," +
                (p.format == .archive ? "format=bgra":videoFilter) + "[out]"
            args += ["-filter_complex",composite,"-map","[out]"]
        } else {
            args += ["-map","0:v:0"]
            if p.format != .archive {args += ["-vf",videoFilter]}
        }
        args += ["-map", "1:a:0", "-map_metadata", "-1", "-map_chapters", "-1",
                 "-af",audioFilter,"-ac","2","-ar","48000","-fps_mode:v","passthrough",
                 "-enc_time_base:v","\(p.fps.denominator)/\(p.fps.numerator)"]
        if p.format != .archive {
            args += ["-color_primaries","bt709","-color_trc","bt709","-colorspace","bt709"]
        }
        if let profile=p.format.proResProfile {
            args += ["-c:v","prores_ks","-profile:v",profile,"-pix_fmt",yuv,"-c:a","pcm_s24le"]
        } else if p.format == .webm {
            args += ["-c:v","libvpx-vp9","-b:v","0","-crf","25","-row-mt","1","-cpu-used","3",
                     "-g","\(p.keyInterval)","-pix_fmt",yuv,"-c:a","libopus","-b:a","192k"]
        } else if p.format == .archive {
            args += ["-c:v","ffv1","-level","3","-slicecrc","1","-pix_fmt","bgra","-c:a","pcm_s24le"]
        } else {
            switch p.format {
            case .hevc:
                args += ["-c:v","libx265","-preset","medium","-crf","17","-tag:v","hvc1","-x265-params","log-level=error"]
            case .av1:
                args += ["-c:v","libaom-av1","-b:v","0","-crf","23","-cpu-used","6","-row-mt","1"]
            default:
                args += ["-c:v","libx264","-preset","medium","-crf","14"]
            }
            args += ["-g","\(p.keyInterval)","-pix_fmt",yuv,"-c:a","aac","-b:a","320k","-movflags","+faststart"]
        }
        if p.format.ext=="mov" || p.format.ext=="mp4" {
            args += ["-video_track_timescale","\(p.fps.timescale)","-movie_timescale","\(p.fps.timescale)"]
        }
        args += [stage.path]
        proc.arguments = args
        let pipe = Pipe()
        let input = pipe.fileHandleForWriting
        proc.standardInput = pipe
        proc.standardOutput = FileHandle.nullDevice
        let log = stage.appendingPathExtension("log")
        guard FileManager.default.createFile(atPath: log.path, contents: nil) else {
            throw VizError("Can’t write to the selected folder.")
        }
        defer { try? FileManager.default.removeItem(at: log) }
        let handle = try FileHandle(forWritingTo: log)
        defer { try? handle.close() }
        proc.standardError = handle
        let fd = input.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0, fcntl(fd, F_SETNOSIGPIPE, 1) == 0 else {
            throw VizError("Couldn’t open the video pipe.")
        }
        let exited = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in exited.signal() }
        try proc.run()
        defer {
            try? input.close()
            if proc.isRunning {
                proc.terminate()
                if exited.wait(timeout: .now() + 1.5) == .timedOut && proc.isRunning {
                    kill(proc.processIdentifier, SIGKILL)
                    _ = exited.wait(timeout: .now() + 1.5)
                }
            }
        }

        func failure() -> VizError {
            let raw = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            let summary = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).suffix(700))
            return VizError(summary.isEmpty ? "The local FFmpeg process stopped before completing the movie." : summary)
        }
        let length = p.width * p.height * 4
        let pixelData = UnsafeMutableRawPointer.allocate(byteCount: length, alignment: 64)
        defer { pixelData.deallocate() }
        for index in 0..<p.frameCount {
            try check()
            guard proc.isRunning else { throw failure() }
            try autoreleasepool { try p.paint(index, into: pixelData, stride: p.width * 4) }
            var offset = 0
            var lastWrite = ProcessInfo.processInfo.systemUptime
            while offset < length {
                try check()
                let written = Darwin.write(fd, pixelData.advanced(by: offset), length - offset)
                if written > 0 {
                    offset += written
                    lastWrite = ProcessInfo.processInfo.systemUptime
                } else if written < 0 && errno == EINTR {
                    continue
                } else if written < 0 && errno == EAGAIN {
                    guard proc.isRunning else { throw failure() }
                    if ProcessInfo.processInfo.systemUptime - lastWrite > 60 { throw VizError("FFmpeg stopped reading frames.") }
                    var state = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    _ = poll(&state, 1, 35)
                } else { throw failure() }
            }
            report(index + 1)
        }
        try input.close()
        let deadline = DispatchTime.now() + 180
        while exited.wait(timeout: .now() + 0.05) == .timedOut {
            try check()
            if DispatchTime.now() > deadline { throw VizError("FFmpeg did not finalize the file in time.") }
        }
        guard proc.terminationStatus == 0 else { throw failure() }
        #else
        // iPhone apps can't run FFmpeg: H.264, HEVC and ProRes are encoded natively.
        throw VizError("This codec needs FFmpeg on a Mac. Choose H.264, HEVC or ProRes.")
        #endif
    }
}

/// Sequential decode keeps a single picture and a single look-ahead sample.
/// The previous image can serve multiple output frames at high export rates.
private final class MovieFootage {
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput
    private let transform: CGAffineTransform
    private let natural: CGSize
    private let trackRange: CMTimeRange
    private var upcoming: CMSampleBuffer?
    private var current: CGImage?

    init(url:URL,start:CMTime,end:CMTime) throws {
        let asset=AVURLAsset(url:url,options:[AVURLAssetPreferPreciseDurationAndTimingKey:true])
        guard !asset.hasProtectedContent, let track=asset.tracks(withMediaType:.video).first else {
            throw VizError("No readable video track was found in this movie.")
        }
        natural=track.naturalSize
        transform=track.preferredTransform
        trackRange=track.timeRange
        guard natural.width>0,natural.height>0,natural.width.isFinite,natural.height.isFinite else {
            throw VizError("Invalid source picture dimensions.")
        }
        reader=try AVAssetReader(asset:asset)
        output=AVAssetReaderTrackOutput(track:track,outputSettings:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String:[String:Any]()
        ])
        output.alwaysCopiesSampleData=false
        guard reader.canAdd(output) else {throw VizError("No available decoder for this video.")}
        reader.add(output)
        // Include the sample displayed at a cut between two original frames.
        let lead=CMTime(seconds:max(0,start.seconds-1),preferredTimescale:48000)
        reader.timeRange=CMTimeRange(start:lead,end:end)
        guard reader.startReading() else {throw reader.error ?? VizError("Video reader unavailable.")}
        upcoming=output.copyNextSampleBuffer()
        guard upcoming != nil else { throw reader.error ?? VizError("The selection contains no video frames.") }
    }
    deinit {
        if reader.status == .reading { reader.cancelReading() }
    }
    func draw(_ c:CGContext,rect:CGRect,at t:Double) throws {
        c.saveGState()
        defer { c.restoreGState() }
        c.setFillColor(gray:0,alpha:1)
        c.fill(rect)
        while let sample=upcoming {
            let pts=sample.presentationTimeStamp.seconds
            guard pts.isFinite else {throw VizError("Missing presentation time in source movie.")}
            guard pts<=t+1e-7 else {break}
            guard let buffer=sample.imageBuffer else {throw VizError("The decoder returned an empty frame.")}
            var image:CGImage?
            guard VTCreateCGImageFromCVPixelBuffer(buffer,options:nil,imageOut:&image)==noErr,
                  let frame=image else {throw VizError("Couldn’t read a source video frame.")}
            current=frame
            upcoming=output.copyNextSampleBuffer()
        }
        if reader.status == .failed {throw reader.error ?? VizError("The video stream ended unexpectedly.")}
        guard let image=current, t<trackRange.end.seconds else {return}
        let raw=CGRect(origin:.zero,size:natural)
        let bounds=raw.applying(transform).standardized
        guard bounds.width>0,bounds.height>0,bounds.width.isFinite,bounds.height.isFinite else {
            throw VizError("Invalid video orientation.")
        }
        let scale=min(rect.width/bounds.width,rect.height/bounds.height)
        // The track matrix maps top-left coordinates. Convert into that space,
        // apply the complete transform (including mirrors), then map the image
        // back into its natural bottom-left drawing coordinates.
        c.translateBy(x:rect.midX,y:rect.midY)
        c.scaleBy(x:scale,y:-scale)
        c.translateBy(x:-bounds.midX,y:-bounds.midY)
        c.concatenate(transform)
        c.translateBy(x:0,y:natural.height)
        c.scaleBy(x:1,y:-1)
        c.interpolationQuality = .high
        c.draw(image,in:raw)
    }
}
