import Foundation
import CoreGraphics
import CoreText

private enum Stock {
    // A fixed, fine paper tooth. No per-frame noise in stills or exports.
    static let texture:CGImage = {
        var seed:UInt32=390135
        let w=512
        var a=[UInt8](repeating:0,count:w*w)
        for i in a.indices{
            seed=seed &* 1664525 &+ 1013904223
            a[i]=UInt8(truncatingIfNeeded:seed>>24)
        }
        let provider=CGDataProvider(data:Data(a) as CFData)!
        return CGImage(width:w,height:w,bitsPerComponent:8,bitsPerPixel:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:[],provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
    }()
}

extension Look {
    func draw(_ c:CGContext,rect:CGRect,time:Double,timeline:Timeline,liveResponse:Response?=nil){
        let (u,l,width,cy,half)=geometry(rect)
        guard u>0 else{return}
        let w=rect.width,h=rect.height,t=max(0,min(time,timeline.duration))
        let right=w-l
        let view=visible(t,timeline.duration,width/u)
        let x=l+view.position(t)*width
        let (paper,ink,accent)=palette.colors
        let bg=video ? rgb(0x0C0C0C):paper
        let fg=video ? rgb(0xFCFAF4):ink
        let head=video ? rgb(0xffffff):accent
        let light=(bg.components?.first ?? 0)>0.58
        c.saveGState();defer{c.restoreGState()}
        c.clip(to:rect)
        c.translateBy(x:rect.minX,y:rect.minY)
        if !video {
            c.box(0,0,w,h,paper)
        }else {
            let a=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[rgb(0x050505).copy(alpha:0.67)!,rgb(0x050505).copy(alpha:0)!] as CFArray,locations:[0,1])!
            c.drawLinearGradient(a,start:CGPoint(x:0,y:high ? h:0),end:CGPoint(x:0,y:high ? h-219*u:219*u),options:[])
        }
        let sourceTime=max(0,min(timeline.duration,t+fileOffset/1000))
        let audio=response>0 ? (liveResponse ?? timeline.response(sourceTime))?.mode(beatLock):nil
        // During a moving pass a quiet forward impression recedes into
        // the left-hand wake. No jump in direction as the head travels.
        let future=(!pinned && !openEnded && pen.id<24) ? max(0,1-3*view.position(t)):0
        func render(_ flip:Bool,_ alpha:Double){
            guard alpha>0.001 else{return}
            c.saveGState()
            if alpha<0.999 {c.setAlpha(alpha*alpha*(3-2*alpha));c.beginTransparencyLayer(auxiliaryInfo:nil)}
            pen.draw(c,x:x,y:cy,half:half,unit:u,color:head,back:bg,phase:phase(t,audio),weight:weight,tail:tail,ink:fg,bleed:bleed,flip:flip,mono:!palette.colored || video,wide:wide && pinned && !video,response:audio,amount:response,scrollRate:scrollRate)
            if alpha<0.999 {c.endTransparencyLayer()}
            c.restoreGState()
        }
        render(true,future);render(false,1)
        if !video {
            c.saveGState()
            c.setAlpha(light ? 0.037:0.028)
            c.interpolationQuality = .none
            c.draw(Stock.texture,in:CGRect(x:0,y:0,width:288*u,height:288*u),byTiling:true)
            c.restoreGState()
        }
        guard !clean else{return}
        func label(_ text:String,_ x:Double,_ y:Double,_ size:Double,_ font:String,_ opacity:Double=1,_ align:Double=0,_ cap:Double=0){
            guard !text.isEmpty else{return}
            let attrs:[NSAttributedString.Key:Any]=[.init(kCTFontAttributeName as String):CTFontCreateWithName(font as CFString,size*u,nil),.init(kCTForegroundColorAttributeName as String):fg.copy(alpha:opacity)!]
            var line=CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:attrs))
            if cap>0 && CTLineGetTypographicBounds(line,nil,nil,nil)>cap{
                let end=CTLineCreateWithAttributedString(NSAttributedString(string:"…",attributes:attrs))
                line=CTLineCreateTruncatedLine(line,cap,.end,end) ?? end
            }
            c.saveGState();c.textMatrix = .identity
            c.textPosition=CGPoint(x:x-CTLineGetTypographicBounds(line,nil,nil,nil)*align,y:y)
            CTLineDraw(line,c);c.restoreGState()
        }
        if !video && titles {
            label(title,l,h-57*u,18,"HelveticaNeue-Medium",1,0,width*0.64)
            label(artist,l,h-75*u,12.5,"HelveticaNeue",0.72,0,width*0.64)
        }
        if timeLabel {
            let end=video || openEnded ? "":" / "+clock(timeline.duration)
            label(clock(t,true)+end,right,video ? cy-79*u:h-56*u,13,"Menlo-Regular",0.87,1)
        }
        if ruler {
            let tick=timed ? seconds:1.0,origin=timed ? grid.origin:0
            let increment=max(1,Int(ceil(7*u*view.length/(width*tick))))
            let start=Int(ceil((max(0,view.left)-origin)/tick))
            let end=Int(floor((min(timeline.duration,view.right)-origin)/tick))
            let base=cy-half-(video ? 5:12)*u
            if start<=end{
                let first=Int(ceil(Double(start)/Double(increment)))*increment
                for i in stride(from:first,through:end,by:increment){
                    let n=origin+Double(i)*tick
                    let strong=i%(timed ? meter:5)==0
                    let dx=l+width*view.position(n)
                    if video && timeLabel && dx>right-95*u {continue}
                    c.rule(dx,base,dx,base-(strong ? 10:4)*u,fg,u,strong ? 0.8:0.41)
                }
                c.rule(x,base+3*u,x,base-11*u,head,1.8*u)
            }
        }
        if !video && progress && !openEnded {
            let current=l+width*t/max(0.00001,timeline.duration)
            c.rule(l,43*u,right,43*u,fg,0.77*u,0.27)
            c.rule(l,43*u,current,43*u,head,1.08*u,0.93)
            c.rule(current,38*u,current,48*u,head,1.25*u)
        }
    }
}
