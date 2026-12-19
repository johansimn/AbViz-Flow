import CoreGraphics
import Foundation
import Accelerate

enum Pen:Int,CaseIterable,Identifiable {
    case wash, delta, slip, hem, current, eddy
    case flourish, coil, skitter, bow, spool, carbon
    case voile, flute, selvedge, ruffle, skein, folio
    case gliss, score, reeds, glide, ligature, cascade
    case veil, parting, gauze, knot, drift, swell
    var id:Int { rawValue }
    var title:String { ["Wash","Delta","Slip","Hem","Current","Eddy",
        "Flourish","Coil","Skitter","Bow","Spool","Carbon",
        "Voile","Flute","Selvedge","Ruffle","Skein","Folio",
        "Gliss","Score","Reeds","Glide","Ligature","Cascade",
        "Veil","Parting","Gauze","Knot","Drift","Swell"][id] }
    static let groups=["Wet ink","Freehand","Pleats","Notation","Air"]
    static let sets:[[Pen]]=[
        [.wash,.score,.slip,.delta,.eddy,.hem],
        [.flourish,.coil,.skitter,.bow,.spool,.carbon],
        [.voile,.flute,.selvedge,.ruffle,.skein,.folio],
        [.gliss,.current,.reeds,.glide,.ligature,.cascade],
        [.veil,.parting,.gauze,.knot,.drift,.swell]
    ]
}

extension CGContext {
    func box(_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ ink:CGColor,_ alpha:Double=1,_ r:Double=0){
        guard w>0,h>0 else{return}
        let rect=CGRect(x:x,y:y,width:w,height:h)
        setFillColor(ink.copy(alpha:alpha)!)
        if r>0 { addPath(CGPath(roundedRect:rect,cornerWidth:r,cornerHeight:r,transform:nil));fillPath() }
        else{fill(rect)}
    }
    func rule(_ x:Double,_ y:Double,_ x2:Double,_ y2:Double,_ ink:CGColor,_ width:Double=1,_ alpha:Double=1){
        setStrokeColor(ink.copy(alpha:alpha)!);setLineWidth(width)
        move(to:CGPoint(x:x,y:y));addLine(to:CGPoint(x:x2,y:y2));strokePath()
    }
}
func rgb(_ n:Int)->CGColor {CGColor(red:Double((n>>16)&255)/255,green:Double((n>>8)&255)/255,blue:Double(n&255)/255,alpha:1)}

// Ink spreads at a fixed physical scale on a small second plate. Both
// scales of diffusion come from the paths drawn on THIS frame. There is
// no feedback buffer, including when rendering frames out of order.
private final class Bath {
    static let w=480,h=164
    let ctx:CGContext
    init?(){
        guard let c=CGContext(data:nil,width:Self.w,height:Self.h,bitsPerComponent:8,bytesPerRow:4*Self.w,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return nil}
        ctx=c;c.translateBy(x:240,y:82);c.scaleBy(x:0.5,y:0.5)
        c.setLineJoin(.round);c.setLineCap(.round)
    }
    func printOn(_ c:CGContext, amount:Double,light:Bool){
        guard let raw=ctx.data else{return}
        let count=Self.w*Self.h*4
        let buffer=UnsafeMutableRawPointer.allocate(byteCount:count,alignment:64)
        defer{buffer.deallocate()}
        var a=vImage_Buffer(data:raw,height:UInt(Self.h),width:UInt(Self.w),rowBytes:Self.w*4)
        var b=vImage_Buffer(data:buffer,height:UInt(Self.h),width:UInt(Self.w),rowBytes:Self.w*4)
        let flags=vImage_Flags(kvImageEdgeExtend | kvImageDoNotTile)
        c.saveGState();defer{c.restoreGState()}
        c.setBlendMode(light ? .multiply:.screen)
        c.interpolationQuality = .medium
        for (r,k) in [(UInt32(5),0.57),(UInt32(15),0.89)]{
            vImageBoxConvolve_ARGB8888(&a,&b,nil,0,0,r,r,nil,flags)
            vImageBoxConvolve_ARGB8888(&b,&a,nil,0,0,r,r,nil,flags)
            c.setAlpha(min(1,k*amount))
            if let image=ctx.makeImage(){c.draw(image,in:CGRect(x:-480,y:-164,width:960,height:328))}
        }
    }
}

// Both renderers use these exact paths, including the wet impressions.
// Coordinates are in pen units so display density never changes the gesture.
final class InkFrame {
    struct Line {
        let points:[CGPoint], width:Double, color:CGColor, alpha:Double
    }
    var wet=[Line](),dry=[Line]()
    var exposure=0.0
    func reset(){
        wet.removeAll(keepingCapacity:true);dry.removeAll(keepingCapacity:true)
        exposure=0
    }
}

struct Threads {
    let p:Double,trail:Double,mini:Bool,scrolling:Bool
    fileprivate let ink:CGColor, weight:Double, light:Bool
    fileprivate let bath:Bath?
    fileprivate let recording:InkFrame?
    fileprivate let bend:InkBend?
    fileprivate let buffer:Strokes
    fileprivate final class Strokes {
        var paths:[(CGPath,Double,CGColor)]=[]
    }
    // Store a path once. The wet and dry impressions must register on
    // the same line at every export resolution and every display scale.
    func trace(_ count:Int,_ width:Double,_ opacity:Double,_ curve:(Double)->CGPoint){
        strand(count,width,opacity,nil,curve)
    }
    func strand(_ count:Int,_ width:Double,_ opacity:Double,_ dye:CGColor?,_ curve:(Double)->CGPoint){
        guard opacity>0 else{return}
        let steps=mini ? max(6,count/3) : count
        let number=recording?.dry.count ?? buffer.paths.count
        var points=[CGPoint]();points.reserveCapacity(steps+1)
        if let bend{
            let lane=sin(Double(number)*0.38-1.85)
            let edge=sin(Double(number)*0.81+1.32)
            for i in 0...steps{points.append(bend.warp(curve(Double(i)/Double(steps)),lane,edge))}
        }else{
            for i in 0...steps {points.append(curve(Double(i)/Double(steps)))}
        }
        let alpha=min(1,opacity)
        if let f=recording {
            if f.exposure>0 {
                f.wet.append(.init(points:points,width:(4.5+4.8*width)*sqrt(weight),color:dye ?? ink,alpha:min(0.84,alpha*0.81)))
            }
            f.dry.append(.init(points:points,width:width*weight,color:ink,alpha:alpha))
            return
        }
        let path=CGMutablePath()
        path.addLines(between:points)
        if let c=bath?.ctx{
            c.setStrokeColor((dye ?? ink).copy(alpha:min(0.84,alpha*0.81))!)
            c.setLineWidth((4.5+4.8*width)*sqrt(weight))
            c.addPath(path);c.strokePath()
        }
        buffer.paths.append((path,mini ? max(2.6,width*weight):width*weight,ink.copy(alpha:mini ? min(1,alpha+0.1):alpha)!))
    }
    // Distinct dyes for successive threads, mixed by the wet plate only.
    func dye(_ i:Int)->CGColor {
        let bright=[0x15A36B,0xAEED25,0xFF6E08,0xFF3E0C,0xAB52D1,0x3525C6,0x0085F8,0x009D91]
        let dark=[0x71DE8E,0xDBDE48,0xE86613,0xF34827,0xCB579B,0x8166F3,0x1C8BCC,0x06AC7D]
        return rgb((light ? bright:dark)[(i%8+8)%8])
    }
}

extension Pen {
    func draw(_ c:CGContext?,x:Double,y:Double,half:Double,unit:Double,color:CGColor,back:CGColor,phase:Double,weight:Double,tail:Double,ink:CGColor?=nil,bleed:Double=0,mini:Bool=false,flip:Bool=false,mono:Bool=false,wide:Bool=false,response:Response?=nil,amount:Double=1,scrollRate:Double=0,recording:InkFrame?=nil){
        guard unit>0 && half>0 else{return}
        c?.saveGState();defer{c?.restoreGState()}
        let input=amount>0 && !mini ? response:nil
        let weight=weight*(input?.pressure(amount) ?? 1)
        let bleed=bleed*(input?.dye(amount) ?? 1)
        let black=ink ?? color
        let light=(back.components?.first ?? 0)>0.58
        let diffuse=bleed>0 && !mini && tail>0
        let bath=diffuse && recording==nil ? Bath():nil
        let wetPlate=(id<6 || (18...23).contains(id))
        recording?.reset()
        if diffuse {recording?.exposure=bleed*(wetPlate ? 1:0.23)}
        let p=phase*Double.pi/4
        let s=Threads(p:p,trail:tail,mini:mini,scrolling:scrollRate>0,ink:black,weight:weight,light:light,bath:bath,recording:recording,bend:input.map{InkBend($0,amount,p,id/6,scrollRate)},buffer:Threads.Strokes())
        if let c {
            c.translateBy(x:x,y:y)
            c.scaleBy(x:unit*(flip ? -1:1),y:half/130)
            c.setLineCap(.round);c.setLineJoin(.round)
        }
        func line(_ wet:Bool,_ x:Double,_ y:Double,_ x2:Double,_ y2:Double,_ color:CGColor,_ width:Double,_ alpha:Double){
            if let recording {
                let item=InkFrame.Line(points:[CGPoint(x:x,y:y),CGPoint(x:x2,y:y2)],width:width,color:color,alpha:alpha)
                if wet{recording.wet.append(item)}else{recording.dry.append(item)}
            }else{(wet ? bath?.ctx:c)?.rule(x,y,x2,y2,color,width,alpha)}
        }
        if tail>0 {
            switch id/6 {
            case 0: if wide && self == .wash {silk(s,mono)}else{wet(s,id,mono)}
            case 1: Hand.draw(s,id-6)
            case 2: Pleats.draw(s,id-12)
            case 3: notation(s,id-18,mono)
            default: air(s,id-24)
            }
        }
        // A moving meniscus of ink along a precise vertical hairline.
        if diffuse{
            for j in 0..<6 {
                let q=Double(j)
                let v=82*sin(1.09*p+q*2.41)+9*cos(q+2*p)
                line(true,0,v-12,0,v+12,mono || !wetPlate ? black:s.dye(j+1),6.5+5*cos(2.45*q-p),0.64)
            }
            if wetPlate {
                // Exposure concentrates where the dry strokes meet the scan.
                // A narrow dark spine spreads in unequal lengths like ink.
                line(true,0,-94,0,94,black,4.4,0.79)
                for j in 0..<11 {
                    let q=Double(j),phase=p+q*2.01
                    let y=85*sin(phase*0.84)+10*cos(phase+q)
                    let reach=9+39*pow(cos(q+p*1.3),4)
                    line(true,-reach,y,0.36*reach,y,black,4+2*cos(phase),0.59)
                    line(true,-1,y-4,1,y+4,black,10+4*sin(phase),0.6)
                }
            }
            if let c {bath?.printOn(c,amount:bleed*(wetPlate ? 1:0.23),light:light)}
        }
        if let c { for (path,width,dye) in s.buffer.paths{
            c.setLineWidth(width);c.setStrokeColor(dye)
            c.addPath(path);c.strokePath()
        }}
        if wetPlate && !mini && bleed>0 && tail>0 {
            for j in 0..<12 {
                let f=Double(j)
                let y=85*sin((p+f*2.01)*0.84)+10*cos(p+f*3.01)
                let k=pow(cos(f+p*1.3),4)
                line(false,-7*k,y,9*k,y,black,0.55*weight,min(1,bleed)*0.58)
                line(false,0,y-4,0,y+3,black,weight*(2.3+2.6*k),min(1,bleed)*0.47)
            }
        }
        let stroke=(mini ? 4.6:1.02)*weight
        line(false,0,-130,0,130,color,stroke,0.99)
        let hit=(input?.punch ?? 0)*min(1.15,amount)
        let accent=abs(hit)
        let glide=54*sin(p*1.3+0.2)+18*sin(p*2.13)
        let v=glide*(1-0.72*accent)+66*hit
        let spread=17+12*accent
        line(false,0,v-spread,0,v+spread,color,stroke*(1.95+accent*1.4),1)
    }
    // The signed distance on either side of the head offsets a single
    // continuous ribbon. The full-width wash can be returned to one side.
    private func silk(_ s:Threads,_ mono:Bool){
        if s.scrolling {
            // Transport each curl at the same speed as the audio trace.
            // The envelope belongs to the page. The ink belongs to time.
            for i in 0..<23 {
                let d=Double(i)/11-1
                let radius=s.trail*(427+16*sin(4*d)+6*cos(13*d))
                s.strand(448,i%6==0 ? 1.18:0.60,0.82-abs(d)*0.19,mono ? nil:s.dye(1+i/4)){ t in
                    let x=t*2-1,px=x*radius,b=s.p+px/78
                    let k=1.2*d+0.17*sin(b*0.47+5*d)
                    let envelope=pow(max(0,1-x*x),0.65)
                    let a=56*sin(b+0.81*k)+25*cos(1.5*b-k*0.92+0.9)
                    let f=17*sin(2*b+1.6*k+0.7*sin(0.73*b))
                    let dx=19*cos(1.6*b+1.9*d)*envelope*min(1,s.trail)
                    return CGPoint(x:px+dx,y:(a+f+11*d)*envelope+9*sin(1.09*b))
                }
            }
            return
        }
        for i in 0..<23 {
            let d=Double(i)/11-1
            let p=s.p*0.78
            let k=1.2*d+0.17*sin(p*0.47+5*d)
            let r=427+21*sin(4*d+p*0.36)+7*cos(13*d-p)
            s.strand(292,i%6==0 ? 1.18:0.60,0.82-abs(d)*0.19,mono ? nil:s.dye(1+i/4)){ t in
                let x=t*2-1, b=x*5.5+p
                let a=56*sin(b+0.81*k)+25*cos(1.5*b-k*0.92+0.9)
                let f=17*sin(2*b+1.6*k+0.7*sin(4*x+p*0.47))
                let envelope=pow(max(0,1-x*x),0.65)
                let dx=21*cos(1.6*b+1.9*d)*envelope
                let y=(a+f+11*d)*envelope+9*sin(6*x+p*0.76)
                return CGPoint(x:s.trail*(x*r+dx),y:y)
            }
        }
    }

    private func wet(_ s:Threads,_ k:Int,_ mono:Bool){
        let p=s.p,t=s.trail
        func line(_ i:Int,_ count:Int,_ w:Double,_ a:Double,_ f:(Double)->CGPoint){
            s.strand(count,w,a,mono ? nil:s.dye(i),f)
        }
        switch k {
        case 0:
            // Each strand records the position of a virtual pen at an
            // earlier moment. The new stroke unspools into the old one.
            for i in 0..<17 {
                let n=Double(i)/16,d=2*n-1
                let lag=0.78*d+0.26*sin(d*5.1+p*0.43)
                let length=t*(381+51*cos(d*4.7+p*0.77)+31*sin(d*9.2-p))
                line(1+i/3,200,i%5==0 ? 1.28:0.64,0.83-0.19*abs(d)){u in
                    let x=u*length
                    let r=p-x/68
                    let a=43*sin(1.14*r+lag)+24*sin(1.87*r-0.4+1.4*d)
                    let b=16*cos(0.59*r-d*2.6)+12*sin(r*2.2+d*4.9)
                    let drift=6*d+10*d*sin(0.5*p)
                    return CGPoint(x:-x+u*18*sin(3*r+lag),y:a+b+drift)
                }
            }
        case 1:
            for i in 0..<24 {
                let d=Double(i)/23-0.5
                let l=405*t*(1-0.27*d*d)
                line(i/4+2,130,0.63,0.6){u in
                    let q=p-u*6.4
                    let v=sin(u*Double.pi)
                    let bend=34*cos(q*0.82+1.8*d)+57*sin(1.3*q-d)
                    let x = -l*u+85*t*v*sin(q+2.91*d+0.5)
                    return CGPoint(x:x,y:bend*v+45*d+u*27*sin(p*0.43))
                }
            }
        case 2:
            for i in 0..<9 {
                let d=Double(i)/8
                line(i,240,i==4 ? 1.45:0.82,0.87){u in
                    let q=p-10*u
                    let a=1.73*q+d*1.1
                    let curl=(1-exp(-14*u))*(1-u*0.7)
                    let x=t*(-420*u+87*curl*sin(a))
                    let y=41*cos(q*0.54)+76*curl*sin(a*1.03+d*0.2+1.7)
                    return CGPoint(x:x,y:y)
                }
            }
        case 3:
            for i in 0..<13{
                let d=Double(i)/12
                line(i/2,240,0.88,0.77){u in
                    let q=p-7*u
                    let y=48*cos(q)+33*sin(q*1.31+d*4.1)
                    let coil=18*sin(7*q+d*2.51)*sin(q)
                    return CGPoint(x:t*(-422*u+16*(1-u)*sin(7*q+d*2.51)*min(1,u*10)),y:y+coil)
                }
            }
        case 4:
            for i in 0..<15{
                let d=Double(i)/14
                line(i/2,168,0.71,0.7){u in
                    let q=p-7*u
                    let deflect=0.5+0.49*sin(1.41*q+2.5*d)
                    let a=(1-exp(-u*13))*(80*sin(q+d*3.8)+25*cos(p+u*3))
                    return CGPoint(x:t*(-428*u-58*(1-u)*deflect*(1-exp(-20*u))),y:a*deflect+22*sin(q))
                }
            }
        default:
            for i in 0..<12 {
                let d=Double(i)/11
                line(i/2,284,0.84,0.8){u in
                    let q=7.4*u-p*0.71
                    let a=sin(q*2.7+d*1.2)
                    let v=sin(u*Double.pi)
                    let x=t*(-u*378+v*(102*a-58*cos(q+d*2.15)))
                    let y=46*cos(q*2.7+d*1.21)+52*sin(q+sin(2.4*d))
                    return CGPoint(x:x,y:y)
                }
            }
        }
    }
    private func notation(_ s:Threads,_ k:Int,_ mono:Bool){
        let p=s.p
        let n=[11,14,15,5,8,11][k]
        for j in 0..<n {
            let d=Double(j),v=d/Double(n-1),a=2*v-1
            let lag=0.38*d+0.41*cos(d*3.07)
            let l=s.trail*(327+70*cos(0.74*p+lag)+23*sin(p+3.27*d))
            let r=sin(p+lag)
            // Unevenly spaced ink lines from a rolling score, with a
            // smooth attack. They don't depend on the amplitude of a file.
            let y=72*a+9*cos(1.71*d)
            s.strand(190,j%4==0 ? 1.31:0.78,0.88,mono ? nil:s.dye(Int(7*v))){u in
                let q=p-u*7.4
                let x = -u*l
                let ease=1-exp(-5*u)
                let loop=sin(u*Double.pi)
                switch k{
                case 0:
                    let a=35*tanh(4*sin(0.8*q+lag))
                    return CGPoint(x:x,y:y*0.77+ease*a+22*cos(p)*exp(-10*u))
                case 1:
                    let z=sin(q*0.68+1.18*lag)
                    let dip=26*exp(-31*z*z)
                    return CGPoint(x:x+sin(q*5+lag)*dip*ease,y:y-3+dip*(j%2==0 ? 1:-1)+4*r)
                case 2:
                    let bend=47*a*exp(-u*6)*cos(p+1.35*d)
                    let flex=15*loop*cos(q+v)
                    return CGPoint(x:x*(0.88+0.12*a*r),y:y*0.8+bend+flex)
                case 3:
                    let t=3.1*sin(q*0.54+lag)+2.9*sin(q*0.41+lag+d)
                    return CGPoint(x:x,y:29*a+54*tanh(t)+13*sin(q*0.72))
                case 4:
                    let turn=q*1.2+lag
                    let radius=20+10*cos(turn+lag)
                    let spin=turn*2
                    return CGPoint(x:x+radius*loop*sin(spin),y:y+loop*radius*cos(spin)+10*sin(p+2*d))
                default:
                    let slide=tanh(2*sin(q*0.84+lag/3))
                    let old=21*sin(lag*4)+41*slide
                    let end=32*sin(p*0.89+lag)
                    return CGPoint(x:x,y:old+end+16*a*cos(u*12+p+lag))
                }
            }
        }
    }

    private func air(_ s:Threads,_ k:Int){
        let n=[21,13,18,8,6,15][k]
        let p=s.p
        for j in 0..<n{
            let d=Double(j)/Double(n-1)-0.5
            s.trace(256,j==0 ? 1.27:0.74,0.81-abs(d)*0.34){u in
                let v=2*u-1
                let edge=cos(v*1.571)
                let q=p+v*6.5
                let x=v*435*s.trail
                switch k{
                case 0:
                    let bend=sin(q+d*3.5)*0.7+sin(q*0.63-d*3.4)*0.54
                    return CGPoint(x:x,y:101*bend*edge)
                case 1:
                    let pinch=sin(v*3.14159)
                    let y=pinch*(81*sin(q*0.63+2*d)+37*d)
                    return CGPoint(x:x,y:y+7*cos(p/2))
                case 2:
                    let y=54*cos(1.5*q+2*d+sin(p*0.71))+46*sin(2*q+1.3*d)
                    return CGPoint(x:x+57*sin(q+d*2.2)*edge,y:y*edge)
                case 3:
                    let y=cos(v*22-p+d*1.47)
                    let center=exp(-10*pow(v-0.34*sin(p),2))
                    return CGPoint(x:x+center*103*sin(v*22-p+d*2.18),y:y*center*86+19*edge*sin(q))
                case 4:
                    let k=1.07+0.4*d
                    let y=42*sin(k*q+lag(d))+36*cos(q*0.76+3*d)
                    return CGPoint(x:x,y:y+17*sin(0.84*p-5*v+d))
                default:
                    let a=exp(-6*pow(v+0.38*cos(0.68*p+d),2))
                    let b=sin(3.4*q+2*d)
                    return CGPoint(x:x,y:a*(82*b+35*d))
                }
            }
        }
    }
    private func lag(_ d:Double)->Double{d*4+0.47*sin(7*d)}
}
