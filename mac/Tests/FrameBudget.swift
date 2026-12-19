import Foundation
import AppKit
import Metal
@main struct FrameBudget{
    static func main()throws{
        print("GPU",MTLCreateSystemDefaultDevice()?.name ?? "none")
        let data=try analyze(URL(fileURLWithPath:"Assets/Side A.wav"))
        var look=Look()
        let (bg,base,accent)=look.palette.colors
        var wet=RibbonMesh(),dry=RibbonMesh()
        let frame=InkFrame()
        var worst=0
        for pen in Pen.allCases{
            var times=[Double]()
            for i in 0..<130 {
                let start=CACurrentMediaTime()
                let r=data.response(Double(i)/120+0.45)!.mode(true)
                pen.draw(nil,x:0,y:0,half:334,unit:2,color:accent,back:bg,phase:look.phase(Double(i)/120,r),weight:look.weight,tail:look.tail,ink:base,bleed:look.bleed,wide:true,response:r,amount:1.1,scrollRate:look.scrollRate,recording:frame)
                dry.build(frame.dry,SIMD2<Float>(2,2.57))
                wet.build(frame.wet,SIMD2<Float>(repeating:0.5))
                if i>=10{times.append((CACurrentMediaTime()-start)*1000)}
                let count=dry.vertices.count+wet.vertices.count
                worst=max(worst,count)
                precondition(count*MemoryLayout<StrokeVertex>.stride<4*1024*1024)
                for mesh in [dry,wet]{
                    precondition(!mesh.vertices.isEmpty && mesh.vertices.allSatisfy{$0.point.x.isFinite && $0.point.y.isFinite && $0.edge.x.isFinite && $0.edge.y.isFinite})
                }
            }
            times.sort()
            print(pen.title,String(format:"mesh median %.3f ms p95 %.3f ms",times[60],times[113]))
        }
        print("Peak vertex count",worst)
        guard CommandLine.arguments.contains("--reference") else{return}
        for (width,height) in [(1920,1080),(3200,1800)]{
            let c=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:4*width,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            let rect=CGRect(x:0,y:0,width:width,height:height)
            for pen in [Pen.wash,.score,.flourish,.ruffle]{
                look.pen=pen
                var times=[Double]()
                for i in 0..<66 {
                    autoreleasepool {
                        let t=Double(i)/120+0.45
                        let start=CACurrentMediaTime()
                        look.draw(c,rect:rect,time:t,timeline:data)
                        c.flush()
                        if i>5{times.append((CACurrentMediaTime()-start)*1000)}
                    }
                }
                times.sort()
                print(width,pen.title,String(format:"median %.2f ms p95 %.2f ms",times[30],times[56]))
                fflush(stdout)
            }
        }
    }
}
