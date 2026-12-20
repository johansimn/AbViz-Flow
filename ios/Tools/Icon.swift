import Cocoa

// The iPhone icon: the Mac icon's Wash mark on a full square (iOS rounds the corners itself).
@main struct Icon{
    static func main() throws {
        let c=CGContext(data:nil,width:1024,height:1024,bitsPerComponent:8,bytesPerRow:4096,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(rgb(0xF3F0EA));c.fill(CGRect(x:0,y:0,width:1024,height:1024))
        Pen.wash.draw(c,x:706*1.03-15,y:512,half:350*1.03,unit:1.93*1.03,color:rgb(0x151513),back:rgb(0xF3F0EA),phase:1.13,weight:2.8,tail:1.11,ink:rgb(0x181717),bleed:1.43)
        try NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
    }
}
