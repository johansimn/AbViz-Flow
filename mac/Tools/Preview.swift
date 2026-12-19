import Cocoa

@main struct Preview{
    static func main()throws{
        let demo=try analyze(URL(fileURLWithPath:"Assets/Side A.wav"))
        var look=Look()
        look.grid=BeatGrid.estimate(demo)
        let args=CommandLine.arguments
        if args.count>1 && args[1]=="test" {
            let w=960,h=540
            var seen=Set<Data>()
            precondition(Set(Pen.sets.flatMap{$0})==Set(Pen.allCases))
            precondition(Pen.sets.count==Pen.groups.count && Pen.sets.allSatisfy{$0.count==6})
            for pen in Pen.allCases{
                look.pen=pen
                let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                let area=CGRect(x:0,y:0,width:w,height:h)
                look.draw(c,rect:area,time:3.144,timeline:demo)
                let output=Data(bytes:c.data!,count:w*h*4)
                precondition(seen.insert(output).inserted)
                look.draw(c,rect:area,time:3.144,timeline:demo)
                precondition(output==Data(bytes:c.data!,count:w*h*4))
                do {
                    try NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/test-\(pen.id).png"))
                }
            }
            print(seen.count,"distinct cursors, repeatable after seeks")
            for pen in Pen.allCases {
                let dim=284
                let target=CGContext(data:nil,width:dim,height:dim,bitsPerComponent:8,bytesPerRow:dim*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                func sample(_ phase:Double)->Data{
                    target.clear(CGRect(x:0,y:0,width:dim,height:dim))
                    pen.draw(target,x:142,y:142,half:98,unit:1,color:look.head,back:rgb(0x070710),phase:phase,weight:1,tail:1)
                    return Data(bytes:target.data!,count:dim*dim*4)
                }
                let first=sample(0.12)
                let later=sample(0.86)
                precondition(first != later && sample(0.12)==first,pen.title)
            }
            print("PASS motion independent of horizontal transport, 30 pens")
            for mode in Span.allCases{
                look.span=mode
                for anchor in [-2.1,0,0.11,1.42,3.75,7.23,22.23] {
                    look.grid.origin=anchor
                    for i in 0...3000 {
                        let t=Double(i)/100,page=look.page(t,30)
                        look.pinned=true
                        precondition(abs(look.visible(t,30).position(t)-0.5)<0.00001)
                        look.pinned=false
                        precondition(look.visible(t,30).position(t)==page.position(t))
                        precondition(page.left<=t+1e-7 && page.right>=t-1e-7)
                        precondition(abs(page.at(page.position(t))-t)<1e-6)
                    }
                }
            }
            look.span = .eight
            look.grid=BeatGrid(bpm:128,origin:0,confidence:1)
            precondition(look.page(30,30).left==15)
            print("PASS page boundaries and seeking")
            return
        }
        // Record the built-in demo through the player’s normal drawing routine.
        if args.count==2 && ["wash","flourish","score"].contains(args[1]) {
            switch args[1] {
            case "flourish":
                look.pen = .flourish;look.palette = .linen;look.bleed=0;look.weight=1.4
            case "score":
                look.pen = .score;look.palette = .paper;look.bleed=1.22;look.weight=1.24
            default:
                look.pen = .wash;look.palette = .silver;look.response=1.64
            }
            look.clean=args[1] != "score"
            look.ruler=args[1]=="score"
            look.artist="AbViz Flow"
            let start:Double=args[1]=="wash" ? 0:args[1]=="flourish" ? 7.5:15
            let bitmap=CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            let canvas=CGContext(data:nil,width:1920,height:1080,bitsPerComponent:8,bytesPerRow:4*1920,
                                 space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:bitmap)!
            for frame in 0..<450 {
                try autoreleasepool {
                    look.draw(canvas,rect:CGRect(x:0,y:0,width:1920,height:1080),time:start+Double(frame)/60,timeline:demo)
                    try FileHandle.standardOutput.write(contentsOf:Data(bytesNoCopy:canvas.data!,count:1920*1080*4,deallocator:.none))
                }
            }
            return
        }
        if args.count==3 && ["response","precision"].contains(args[1]) {
            look.pen = .wash
            look.response=1
            let dest=URL(fileURLWithPath:args[2])
            try MovieJob().run(timeline:demo,look:look,width:1920,height:1080,fps:FrameRate(args[1]=="precision" ? "120":"60")!,format:.h264,start:0,end:args[1]=="precision" ? 8:12,output:dest,original:nil,exclusive:true){_ in}
            return
        }
        if args.count==3 && args[1]=="print" {
            look.pen = .score
            look.bleed=1.26
            look.tail=1.18
            look.clean=true
            try MovieJob().run(timeline:demo,look:look,width:1080,height:1920,fps:FrameRate("60")!,format:.h264,start:0,end:demo.duration,output:URL(fileURLWithPath:args[2]),original:nil,exclusive:true){_ in}
            return
        }
        if args.count>1 && args[1]=="movie" {
            let input=URL(fileURLWithPath:args[2])
            let data=try FFmpeg.open(input,cancelled:{false})
            defer{if data.url != input{try? FileManager.default.removeItem(at:data.url)}}
            look.grid=BeatGrid.estimate(data);look.video=true
            look.pinned = false
            try MovieJob().run(timeline:data,look:look,width:720,height:1280,fps:FrameRate("60")!,format:.h264,start:0,end:data.duration,output:URL(fileURLWithPath:args[3]),original:input,exclusive:true){_ in}
            return
        }
        let w=1920,h=1080
        let flags=CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:flags)!
        let area=CGRect(x:0,y:0,width:w,height:h)
        let order:[Pen]=[.score,.veil,.flourish,.selvedge,.wash,.spool,.ruffle,.slip]
        let colors:[Palette]=[.paper,.silver,.linen,.ash,.paper,.carbon,.blue,.paper]
        for i in 0..<1800 {
            try autoreleasepool {
                let t=Double(i)/60
                let index=i/225
                look.pen=order[index]
                look.palette=colors[index]
                look.artist=look.pen.title
                look.pinned = index != 4 && index != 5
                look.span = .glide
                look.ruler = index == 4 || index == 5
                look.weight = [1.06,1.19,1.34,1.16,1.08,1.26,1.25,1.14][index]
                look.bleed = [1.18,0.45,0.02,0.1,0.98,0.78,0.13,1.02][index]
                look.draw(c,rect:area,time:t,timeline:demo)
                try FileHandle.standardOutput.write(contentsOf:Data(bytesNoCopy:c.data!,count:w*h*4,deallocator:.none))
            }
        }
    }
}
