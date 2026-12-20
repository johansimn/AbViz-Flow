import CoreMedia
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Metal
import MetalPerformanceShaders
import QuartzCore
import simd
import os

// Expand a polyline once per plate. Adjacent segments share a miter so
// translucent ink doesn't darken at every sample. The extra pixel on each
// edge is integrated analytically in the fragment shader.
struct StrokeVertex {
    var point:SIMD2<Float>
    var edge:SIMD2<Float>
    var rgba:SIMD4<Float>
}
struct RibbonMesh {
    typealias V=SIMD2<Float>
    var vertices=[StrokeVertex]()
    mutating func build(_ lines:[InkFrame.Line],_ scale:V) {
        vertices.removeAll(keepingCapacity:true)
        if vertices.capacity<16384 {vertices.reserveCapacity(16384)}
        for line in lines {
            let pts=line.points
            guard pts.count>1,let col=line.color.components else{continue}
            let tint=SIMD4<Float>(Float(col[0]),Float(col[1]),Float(col[2]),Float(line.alpha))
            let h=Float(line.width*0.5)
            func unpack(_ p:CGPoint)->V {V(Float(p.x),Float(p.y))}
            func normal(_ v:V)->V {
                V(-v.y,v.x)/sqrt(max(0.00000001,simd_dot(v,v)))
            }
            var last=normal(unpack(pts[1])-unpack(pts[0]))
            for i in pts.indices {
                let p=unpack(pts[i])
                var next=i+1<pts.count ? normal(unpack(pts[i+1])-p):last
                if simd_dot(next,next)<0.01 {next=last}
                let bisector=(last+next)/max(0.60,1+simd_dot(last,next))
                let px=1/max(0.0001,simd_length(next/scale))
                let d=bisector*(h+0.8/px)
                var v=StrokeVertex(point:p+d,edge:V(h*px+0.8,h*px),rgba:tint)
                if i==0,let end=vertices.last {vertices.append(end);vertices.append(v)}
                vertices.append(v)
                v.point=p-d;v.edge.x *= -1
                vertices.append(v)
                last=next
            }
        }
    }
}

private let inkShaders="""
#include <metal_stdlib>
using namespace metal;
struct Sample { float2 point; float2 edge; float4 rgba; };
struct Strip { float4 pos [[position]]; float2 edge; float4 rgba; };
vertex Strip vertexInk(uint id [[vertex_id]], device const Sample *data [[buffer(0)]],
                       constant float2 &scale [[buffer(1)]]) {
    Sample v=data[id];
    return {float4(v.point*scale,0.0,1.0),v.edge,v.rgba};
}
fragment half4 fragmentInk(Strip v [[stage_in]]) {
    float x=abs(v.edge.x), h=v.edge.y;
    float a=v.rgba.w*saturate(min(0.5,x+h)-max(-0.5,x-h));
    return half4(float4(v.rgba.rgb*a,a));
}
vertex float4 paperVertex(uint i [[vertex_id]]) {
    return float4(i==1 ? 3.0:-1.0,i==2 ? 3.0:-1.0,0.0,1.0);
}
struct Paper { float4 base; float4 transform; float4 params; };
fragment half4 paperFragment(float4 p [[position]], constant Paper &arg [[buffer(0)]],
                            texture2d<float> fine [[texture(0)]], texture2d<float> soft [[texture(1)]]) {
    constexpr sampler s(coord::normalized, address::clamp_to_zero,filter::linear);
    float2 uv=(p.xy-arg.transform.xy)*arg.transform.zw+0.5;
    float3 col=arg.base.xyz;
    if(arg.params.x>0.0) {
        float4 a=fine.sample(s,uv), b=soft.sample(s,uv);
        if(arg.params.y>0.5) {
            col*=1.0-saturate(arg.params.x*0.57)*(a.a-a.rgb);
            col*=1.0-saturate(arg.params.x*0.89)*(b.a-b.rgb);
        } else {
            col+=saturate(arg.params.x*0.57)*(1.0-col)*a.rgb;
            col+=saturate(arg.params.x*0.89)*(1.0-col)*b.rgb;
        }
    }
    // Fixed paper grain, anchored in canvas space even on a Retina screen.
    uint2 q=uint2(p.xy*arg.params.w)&511u;
    uint n=q.x+q.y*512u;
    n^=n>>16; n*=0x7feb352du; n^=n>>15; n*=0x846ca68bu; n^=n>>16;
    return half4(half3(mix(col,float3(float(n&255u)/255.0),arg.params.z)),1.0h);
}
"""

final class FastInk {
    let surface=CAMetalLayer()
    private let device:MTLDevice,queue:MTLCommandQueue
    private let ink:MTLRenderPipelineState,paper:MTLRenderPipelineState
    private let src:MTLTexture,tmp:MTLTexture,fine:MTLTexture,soft:MTLTexture
    private let small:MPSImageBox,large:MPSImageBox
    private let frame=InkFrame()
    private var dryMesh=RibbonMesh(),wetMesh=RibbonMesh()
    // Each command owns one buffer until the GPU is done. If both are
    // occupied, drop the stale frame instead of growing a playback queue.
    private let slots=DispatchSemaphore(value:2)
    private var buffers=[MTLBuffer]()
    private var next=0
    var didPresent:((Double,Double)->Void)?
    private(set) var failed=false
    init?(){
        guard let d=MTLCreateSystemDefaultDevice(),let q=d.makeCommandQueue(),MPSSupportsMTLDevice(d) else{return nil}
        device=d;queue=q
        do {
            let lib=try d.makeLibrary(source:inkShaders,options:nil)
            func pipeline(_ vertex:String,_ fragment:String,_ blend:Bool)throws->MTLRenderPipelineState {
                let p=MTLRenderPipelineDescriptor()
                p.vertexFunction=lib.makeFunction(name:vertex)
                p.fragmentFunction=lib.makeFunction(name:fragment)
                let a=p.colorAttachments[0]!
                a.pixelFormat = .bgra8Unorm;a.isBlendingEnabled=blend
                a.sourceRGBBlendFactor = .one;a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                a.sourceAlphaBlendFactor = .one;a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                return try d.makeRenderPipelineState(descriptor:p)
            }
            ink=try pipeline("vertexInk","fragmentInk",true)
            paper=try pipeline("paperVertex","paperFragment",false)
        }catch{NSLog("AbViz Metal: %@",String(describing:error));return nil}
        func plate()->MTLTexture? {
            let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:480,height:164,mipmapped:false)
            desc.storageMode = .private;desc.usage=[.renderTarget,.shaderRead,.shaderWrite]
            return d.makeTexture(descriptor:desc)
        }
        guard let a=plate(),let b=plate(),let c=plate(),let e=plate() else{return nil}
        src=a;tmp=b;fine=c;soft=e
        small=MPSImageBox(device:d,kernelWidth:5,kernelHeight:5)
        large=MPSImageBox(device:d,kernelWidth:15,kernelHeight:15)
        small.edgeMode = .clamp;large.edgeMode = .clamp
        for _ in 0..<2 {
            guard let b=d.makeBuffer(length:4*1024*1024,options:.storageModeShared) else{return nil}
            buffers.append(b)
        }
        surface.device=d;surface.pixelFormat = .bgra8Unorm
        surface.isOpaque=true;surface.framebufferOnly=true
        surface.maximumDrawableCount=3
        #if os(macOS)
        surface.displaySyncEnabled=true // iOS always presents on vsync
        #endif
        surface.colorspace=CGColorSpace(name:CGColorSpace.sRGB)
    }
    func resize(_ bounds:CGRect,_ scale:Double){
        let size=CGSize(width:max(1,round(bounds.width*scale)),height:max(1,round(bounds.height*scale)))
        guard size != surface.drawableSize || surface.frame != bounds else{return}
        CATransaction.begin();CATransaction.setDisableActions(true)
        surface.frame=bounds;surface.contentsScale=scale;surface.drawableSize=size
        CATransaction.commit()
    }
    func draw(_ look:Look,_ data:Timeline,_ time:Double,_ signal:Response?,_ output:CAMetalDrawable,_ attackAt:Double){
        let size=CGSize(width:output.texture.width,height:output.texture.height)
        guard size.width>=2,size.height>=2,slots.wait(timeout:.now()) == .success else{return}
        var submitted=false
        defer{if !submitted{slots.signal()}}
        let (u,_,_,_,half)=look.geometry(CGRect(origin:.zero,size:size))
        let (bg,base,accent)=look.palette.colors
        let t=min(data.duration,max(0,time))
        let input=look.response>0 ? (signal ?? data.response(min(data.duration,max(0,t+look.fileOffset/1000))))?.mode(look.beatLock):nil
        look.pen.draw(nil,x:0,y:0,half:half,unit:u,color:accent,back:bg,phase:look.phase(t,input),weight:look.weight,tail:look.tail,ink:base,bleed:look.bleed,mono:!look.palette.colored,wide:look.wide,response:input,amount:look.response,scrollRate:look.scrollRate,recording:frame)
        let scale=SIMD2<Float>(Float(u),Float(half/130))
        dryMesh.build(frame.dry,scale);wetMesh.build(frame.wet,SIMD2<Float>(repeating:0.5))
        let stride=MemoryLayout<StrokeVertex>.stride
        let offset=dryMesh.vertices.count*stride,buffer=buffers[next]
        guard offset+wetMesh.vertices.count*stride<=buffer.length else{DispatchQueue.main.async{self.failed=true};return}
        dryMesh.vertices.withUnsafeBytes { raw in if let p=raw.baseAddress {memcpy(buffer.contents(),p,raw.count)} }
        wetMesh.vertices.withUnsafeBytes { raw in if let p=raw.baseAddress {memcpy(buffer.contents()+offset,p,raw.count)} }
        guard let cmd=queue.makeCommandBuffer() else{return}
        func pass(_ target:MTLTexture)->MTLRenderCommandEncoder? {
            let desc=MTLRenderPassDescriptor()
            let a=desc.colorAttachments[0]!
            a.texture=target;a.loadAction = .clear;a.storeAction = .store
            a.clearColor=MTLClearColorMake(0,0,0,0)
            return cmd.makeRenderCommandEncoder(descriptor:desc)
        }
        func lines(_ enc:MTLRenderCommandEncoder,_ count:Int,_ start:Int,_ ratio:SIMD2<Float>){
            var ratio=ratio
            enc.setRenderPipelineState(ink)
            enc.setVertexBuffer(buffer,offset:start,index:0)
            enc.setVertexBytes(&ratio,length:8,index:1)
            enc.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:count)
        }
        if frame.exposure>0 {
            guard let enc=pass(src) else{return}
            lines(enc,wetMesh.vertices.count,offset,SIMD2(1/480.0,1/164.0))
            enc.endEncoding()
            small.encode(commandBuffer:cmd,sourceTexture:src,destinationTexture:tmp)
            small.encode(commandBuffer:cmd,sourceTexture:tmp,destinationTexture:fine)
            large.encode(commandBuffer:cmd,sourceTexture:fine,destinationTexture:tmp)
            large.encode(commandBuffer:cmd,sourceTexture:tmp,destinationTexture:soft)
        }
        guard let out=pass(output.texture),let c=bg.components else{return}
        let light=c[0]>0.58
        let center=SIMD2<Float>(Float(size.width/2),Float(size.height/2))
        let uniforms=[SIMD4<Float>(Float(c[0]),Float(c[1]),Float(c[2]),1),
            SIMD4(center.x,center.y,1/(960*scale.x),1/(328*scale.y)),
            SIMD4(Float(frame.exposure),light ? 1:0,light ? 0.037:0.028,512/(288*scale.x))]
        out.setRenderPipelineState(paper)
        uniforms.withUnsafeBytes{out.setFragmentBytes($0.baseAddress!,length:$0.count,index:0)}
        out.setFragmentTexture(fine,index:0);out.setFragmentTexture(soft,index:1)
        out.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        lines(out,dryMesh.vertices.count,0,scale/center)
        out.endEncoding()
        #if !targetEnvironment(simulator)
        output.addPresentedHandler{ [weak self] d in
            let t=d.presentedTime
            if t>0{DispatchQueue.main.async { self?.didPresent?(t,attackAt) }}
        }
        #else
        _=attackAt // the simulator reports no presentation times
        #endif
        cmd.addCompletedHandler{ [weak self,slots] c in
            slots.signal()
            if c.status == .error{DispatchQueue.main.async {self?.failed=true}}
        }
        next=(next+1)%buffers.count
        submitted=true;cmd.present(output);cmd.commit()
    }
}

// The UI publishes a small snapshot when a control or transport changes.
// Each display deadline samples the audio bank directly, so layout,
// dragging sliders and accessibility queries cannot delay the next hit.
struct InkPlayback {
    let look:Look,data:Timeline,time:Double,playing:Bool
    let clock:CMTimebase?,bank:LiveBank?,signal:Response?,delay:Double
    let sampledAt:Double
}
final class InkDriver: NSObject,CAMetalDisplayLinkDelegate {
    let engine:FastInk
    private let state=OSAllocatedUnfairLock<InkPlayback?>(initialState:nil)
    private let link:CAMetalDisplayLink
    private var worker:Thread?
    init(_ engine:FastInk,rate:Int){
        self.engine=engine
        let timer=CAMetalDisplayLink(metalLayer:engine.surface)
        link=timer
        super.init()
        timer.delegate=self
        timer.preferredFrameLatency=1
        setDisplayRate(rate)
        timer.isPaused=true
        let thread=Thread {
            let loop=RunLoop.current
            timer.add(to:loop,forMode:.default)
            while !Thread.current.isCancelled {
                autoreleasepool{_ = loop.run(mode:.default,before:Date(timeIntervalSinceNow:0.12))}
            }
            timer.invalidate()
        }
        thread.name="AbViz display"
        thread.qualityOfService = .userInteractive
        worker=thread;thread.start()
    }
    private var target=0
    func setDisplayRate(_ rate:Int){
        let hz=max(1,rate)
        guard hz != target else{return}
        target=hz
        link.preferredFrameRateRange=CAFrameRateRange(minimum:Float(hz),maximum:Float(hz),preferred:Float(hz))
    }
    func submit(_ input:InkPlayback?){
        state.withLock{$0=input}
        link.isPaused=input==nil
    }
    deinit {worker?.cancel()}
    func metalDisplayLink(_ link:CAMetalDisplayLink,needsUpdate update:CAMetalDisplayLink.Update){
        guard let snap=state.withLock({ current -> InkPlayback? in
            if current?.playing==false {link.isPaused=true}
            return current
        }) else{return}
        var t=snap.time
        var signal=snap.signal,attackAt=0.0
        if snap.playing {
            let now=CACurrentMediaTime()
            if let clock=snap.clock {
                let pos=CMTimebaseGetTime(clock).seconds
                let rate=CMTimebaseGetRate(clock)
                if pos.isFinite && rate>0 {t=pos+min(1.0/30,max(0,update.targetPresentationTimestamp-now))*rate}
            }else if snap.bank != nil || snap.look.sourceName != "" {
                t+=max(0,min(0.32,update.targetPresentationTimestamp-snap.sampledAt))
                if let bank=snap.bank {signal=bank.signal(delay:snap.delay,attack:{attackAt=$0}) ?? snap.signal?.resting()}
            }
        }
        engine.draw(snap.look,snap.data,t,signal,update.drawable,snap.look.response>0 && snap.look.beatLock ? attackAt:0)
    }
}
