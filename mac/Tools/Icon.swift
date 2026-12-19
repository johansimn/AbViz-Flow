import Cocoa

@main struct Icon{
    static func main() throws {
        let c=CGContext(data:nil,width:1024,height:1024,bitsPerComponent:8,bytesPerRow:4096,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        let box=CGPath(roundedRect:CGRect(x:86,y:86,width:852,height:852),cornerWidth:192,cornerHeight:192,transform:nil)
        c.saveGState()
        c.setShadow(offset:CGSize(width:0,height:-11),blur:23,color:CGColor(gray:0,alpha:0.48))
        c.addPath(box);c.setFillColor(rgb(0xF3F0EA));c.fillPath()
        c.restoreGState()
        c.addPath(box);c.clip()
        Pen.wash.draw(c,x:706,y:512,half:350,unit:1.93,color:rgb(0x151513),back:rgb(0xF3F0EA),phase:1.13,weight:2.8,tail:1.11,ink:rgb(0x181717),bleed:1.43)
        try NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/icon.png"))
    }
}
