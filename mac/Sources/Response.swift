import Foundation
import CoreGraphics

// Three band envelopes and two transient followers, sampled at 5 ms.
// These are level measurements only. No live PCM leaves the audio callback.
struct Bands: Equatable {
    var low:Float=0,mid:Float=0,high:Float=0,kick:Float=0,snap:Float=0
    var travel:Double=0,velocity:Double=0
    var position=0.0,punch=0.0
    static func mix(_ a:Bands,_ b:Bands,_ t:Float)->Bands {
        Bands(low:a.low+t*(b.low-a.low),mid:a.mid+t*(b.mid-a.mid),
              high:a.high+t*(b.high-a.high),kick:a.kick+t*(b.kick-a.kick),snap:a.snap+t*(b.snap-a.snap),
              travel:a.travel+Double(t)*(b.travel-a.travel),velocity:a.velocity+Double(t)*(b.velocity-a.velocity),
              position:a.position+Double(t)*(b.position-a.position),punch:a.punch+Double(t)*(b.punch-a.punch))
    }
    var wave:Double{Double(kick)*0.77+Double(snap)*0.36+Double(low)*0.19}
}
private struct Filter {
    var dc:Float=0,low:Float=0,sub:Float=0,top:Float=0,air:Float=0
}
private struct Follower {
    var value:Float=0,baseline:Float=0,peak:Float=0.045
    mutating func follow(_ rms:Float,_ floor:Float,_ attack:Float,_ decay:Float)->Float {
        // A long rolling peak keeps the verse and drop different in level.
        peak=max(floor,rms,peak*0.9991)
        let target=min(1,max(0,(rms-0.0007)/(peak+0.0001)))
        value+=(target-value)*(target>value ? attack:decay)
        let jump=max(0,value-1.17*baseline-0.032)
        baseline+=(value-baseline)*(value>baseline ? 0.12:0.055)
        return jump
    }
}
// Work at the meter rate, never at the drawing refresh rate. Recent
// inter-onset intervals vote for a pulse. Short subdivisions drive the
// instantaneous motion without forcing the base tempo into double time.
struct Cadence {
    private var votes=[Double](repeating:0,count:177)
    private var ticks=0,previous = -2000
    private var was=0.0,accent=0.0,period=100.0
    private(set) var travel=0.0,velocity=0.0
    var bpm:Double{12000/period}
    mutating func reset(){
        for i in votes.indices {votes[i]=0}
        ticks=0;previous = -2000;was=0;accent=0;period=100;travel=0;velocity=0
    }
    mutating func step(_ frame:inout Bands){
        let k=Double(frame.kick),s=Double(frame.snap)
        let hit=max(k,s*0.62),dt=ticks-previous
        if dt>=19 && hit>0.15 && hit-was>0.052 {
            if dt>540 {period=100;for i in votes.indices {votes[i]=0}}
            if dt<=350 {
                var best=0.0,next=period
                let decay=exp(-Double(dt)/485)
                for i in 60...176 {
                    let p=Double(i),d=Double(dt),pad=2.6+0.029*p
                    func match(_ n:Double)->Double{max(0,1-abs(n-d)/pad)}
                    let score=match(p)+0.56*match(p*0.5)+0.23*match(p/3)+0.31*match(p*2)+0.20*match(p*0.75)
                    votes[i]=votes[i]*decay+score*(0.40+hit)
                    let affinity=1+0.12*max(0,1-abs(period-p)/14)
                    if votes[i]*affinity>best{best=votes[i]*affinity;next=p}
                }
                if best>0.34 {period+=(next-period)*min(0.56,0.30+0.1*best)}
            }
            previous=ticks
        }
        was=hit;ticks+=1
        let body=min(1,0.72*Double(frame.low)+0.66*Double(frame.mid)+0.32*Double(frame.high))
        let gate=min(1,max(0,(body-0.005)*8))
        let lift=min(1.55,1.32*k+0.69*s)
        accent+=(lift-accent)*(lift>accent ? 0.47:0.119)
        let target=min(5.9,(200/period)*(0.19*gate+0.77*body+accent))
        velocity+=(target-velocity)*(target>velocity ? 0.28:0.092)
        if velocity<0.001 {velocity=0}
        travel+=velocity/200
        frame.travel=travel;frame.velocity=velocity
    }
}

// One stroke starts at an observed attack. A sustained note can keep
// shaping the line, but it cannot push the stroke counter forward.
struct HitTracker {
    private var age=1000,number=0
    private var lastK=0.0,lastS=0.0,background=0.0
    private var start=0.0,duration=38.0
    private(set) var position=0.0,punch=0.0,trigger=false
    mutating func step(_ k:Double,_ s:Double){
        let rise=max(k-lastK,(s-lastS)*0.83)
        let level=max(k,s*0.83)
        // Allow tight rolls only when there is a fresh, pronounced attack.
        // A busy mix lifts the threshold, a quiet passage lowers it.
        let tight=age<16
        let threshold=tight ? max(0.18,background*6.4):max(0.055,background*3.8)
        trigger=age>=10 && rise>threshold && level>(tight ? 0.27:0.115)
        background+=0.043*(max(0,rise)-background)
        lastK=k;lastS=s
        if trigger {
            start=position
            duration=min(58,max(14,Double(age)*0.68))
            number+=1;age=0
            punch=(number%2==0 ? -1:1)*min(1,0.19+0.88*level)
        }else if age<3 {
            punch=(punch<0 ? -1:1)*max(abs(punch),min(1,0.19+0.88*level))
        }else{
            punch*=0.912
            if abs(punch)<0.001 {punch=0}
        }
        let u=min(1,Double(age)/duration)
        position=start+(Double(number)-start)*(1-pow(1-u,2.35))
        age+=1
    }
}

final class SongMeter {
    private var hits=HitTracker()
    var triggered:Bool {hits.trigger}
    private var pace=Cadence()
    func reset(){
        for i in filters.indices{filters[i]=Filter()}
        low=Follower();mid=Follower();high=Follower()
        bass=0;body=0;air=0;kick=0;snap=0;count=0;pace.reset();hits=HitTracker()
    }
    private var filters=[Filter](repeating:Filter(),count:64)
    private var low=Follower(),mid=Follower(),high=Follower()
    private var bass:Float=0,body:Float=0,air:Float=0,kick:Float=0,snap:Float=0
    private let leak:Float,bottom:Float,top:Float
    private var count=0
    init(rate:Double){
        func pole(_ hz:Double)->Float{Float(1-exp(-2*Double.pi*hz/rate))}
        leak=pole(22);bottom=pole(205);top=pole(3100)
    }
    @inline(__always) func sample(_ v:Float,_ channel:Int) {
        var f=filters[channel]
        f.dc+=leak*(v-f.dc)
        let clean=v-f.dc
        f.low+=bottom*(clean-f.low)
        f.sub+=bottom*(f.low-f.sub)
        f.top+=top*(clean-f.top)
        f.air+=top*((clean-f.top)-f.air)
        let h=clean-f.top-f.air,m=f.top-f.low
        bass+=f.sub*f.sub;body+=m*m;air+=h*h;count+=1
        filters[channel]=f
    }
    func frame()->Bands{
        let n=Float(max(1,count))
        let l=low.follow(sqrt(bass/n),0.055,0.56,0.077)
        let m=mid.follow(sqrt(body/n),0.065,0.42,0.074)
        let h=high.follow(sqrt(air/n),0.018,0.70,0.115)
        kick=max(kick*0.946,min(1,l*2.35+m*0.62))
        snap=max(snap*0.908,min(1,h*1.7+m*1.05))
        bass=0;body=0;air=0;count=0
        var output=Bands(low:low.value,mid:mid.value,high:high.value,kick:kick,snap:snap)
        pace.step(&output)
        hits.step(Double(kick),Double(snap))
        output.position=hits.position;output.punch=hits.punch
        return output
    }
}

// A moving section of the recent audio envelope spreads outward. Both
// stills and film frames ask for the same window at the same song position.
struct Response:Codable {
    let low:Double,mid:Double,high:Double,kick:Double,snap:Double
    let trail:[Double]
    var travel:Double?=nil
    var velocity:Double=0
    var position:Double?=nil
    var punch=0.0
    var positionRate=0.0
    var ridges:[Double]?=nil
    // 2.8 seconds at 80 Hz. Interleave signed attacks and pressure. Only
    // these measurements cross the optional local browser connection.
    var scrollTrace:[Int16]?=nil
    func mode(_ lock:Bool)->Self {
        guard lock && position != nil else{
            var soft=self;soft.punch=0;soft.ridges=nil;return soft
        }
        var locked=self;locked.travel=position;return locked
    }
    func resting()->Self {
        var held=Self.quiet;held.travel=travel;held.position=position
        return held
    }
    static func read(_ sample:(Double)->Bands)->Self {
        let n=sample(0)
        var values=[Double]();values.reserveCapacity(65)
        // Vary propagation with the distance already drawn. Resampling a
        // monotone path lets an old ripple continue smoothly through a hit.
        var lag=0.0,prev=0.0,edge=0.0,prior=n.wave,peak=n.wave
        for i in 0...64 {
            let target=Double(i)*0.0125
            while edge<target {
                prev=edge;prior=peak;lag+=0.0125
                let point=sample(lag)
                edge=0.72*lag+0.14*max(0,n.travel-point.travel)
                peak=point.wave
            }
            values.append(prior+(peak-prior)*(target-prev)/max(0.00001,edge-prev))
        }
        var before=values[0]
        for i in 0..<64 {
            let now=values[i]
            values[i]=(before+2*now+values[i+1])*0.25;before=now
        }
        // Fixed source-time history. The distance from the hairline
        // directly encodes the age of the hit, even if the tempo changes.
        var ridge=[Double]();ridge.reserveCapacity(65)
        for i in 0...64 {ridge.append(sample(Double(i)*0.0125).punch)}
        var last=ridge[0]
        for i in 0..<64 {
            let here=ridge[i];ridge[i]=last*0.25+here*0.5+ridge[i+1]*0.25;last=here
        }
        var trace=[Int16]();trace.reserveCapacity(450)
        for i in 0...224 {
            let b=sample(Double(i)/80)
            let pressure=0.46*Double(b.low)+0.23*Double(b.mid)+0.14*Double(b.high)+0.47*b.wave
            trace.append(Int16(clamping:Int((b.punch*4096).rounded())))
            trace.append(Int16(clamping:Int((pressure*4096).rounded())))
        }
        return Self(low:Double(n.low),mid:Double(n.mid),high:Double(n.high),kick:Double(n.kick),snap:Double(n.snap),trail:values,travel:n.travel,velocity:n.velocity,position:n.position,punch:n.punch,positionRate:min(32,max(0,(n.position-sample(0.005).position)*200)),ridges:ridge,scrollTrace:trace)
    }
    static func beat(_ time:Double,_ period:Double)->Self {
        var beat=read { lag in
            let phase=(time-lag)/period
            let age=(phase-floor(phase))*period
            let attack=Float(exp(-age/0.092))
            return Bands(low:0.29+0.44*attack,mid:0.34,high:0.12,kick:attack,snap:0.33*attack)
        }
        beat.travel=nil;beat.position=nil;beat.ridges=nil
        return beat
    }
    static let quiet=Response.read{ _ in Bands() }
    var energy:Double {min(1,low*0.62+mid*0.56+high*0.24)}
    func dye(_ amount:Double)->Double { max(0.25,1+amount*(-0.35+0.43*energy+0.35*kick+0.18*snap+0.39*abs(punch))) }
    func pressure(_ amount:Double)->Double { max(0.5,1+amount*(-0.14+0.2*energy+0.26*kick+0.10*snap+0.58*abs(punch))) }
}

// A single spatial distortion field is shared by every strand in a pen.
// Samples stay coherent, including the loops drawn backwards and the wet ink.
struct InkBend {
    struct Field {var scale:Double,shift:Double,part:Double,curl:Double}
    let field:[Field]
    init(_ r:Response,_ amount:Double,_ phase:Double,_ family:Int,_ scrollRate:Double=0){
        let push=r.kick,shimmer=r.high+0.58*r.snap
        var tiles=[Field]();tiles.reserveCapacity(513)
        let width = [1.0,0.84,0.75,0.78,0.97][family]
        let level=0.64*r.low+0.34*r.mid+0.17*r.high
        let power=amount*width
        // Continuous delayed samples prevent stepped ledges moving along
        // the wake. Bound the cubic to the adjacent measured values.
        @inline(__always) func sample(_ a:[Double],_ d:Double)->Double {
            let t=max(0,d),i=Int(t),f=t-Double(i)
            let y=a[i],z=a[i+1],l=(z-a[max(0,i-1)])*0.5,h=(a[min(64,i+2)]-y)*0.5
            let v=y+f*(l+f*(3*(z-y)-2*l-h+f*(l+h-2*(z-y))))
            return max(min(y,z),min(max(y,z),v))
        }
        if scrollRate>0,let trace=r.scrollTrace,trace.count==450 {
            // x = -age * speed. No mirroring of old beats onto the future
            // side. The short flex ahead of the nib uses only current audio.
            let locked=r.ridges != nil
            @inline(__always) func past(_ age:Double,_ key:Int)->Double {
                let z=max(0,min(223.999,age)),i=Int(z),f=z-Double(i)
                func at(_ i:Int)->Double {Double(trace[2*max(0,min(224,i))+key])/4096}
                let a=at(i-1),b=at(i),c=at(i+1),d=at(i+2)
                return ((a+2*b+c)*(1-f)+(b+2*c+d)*f)*0.25
            }
            for i in -256...256 {
                let x=Double(i)*2
                let age=max(0,-x*80/scrollRate)
                let fade=max(0,min(1,(493+x)/134))
                let w=power*fade*fade*(3-2*fade)
                let front=x>0 ? exp(-x*x/1550):1
                let swell=past(age,1)*front
                let arc=locked ? past(age,0)*front:0
                let behind=locked ? past(age+4,0)*front:0
                let q=phase+x/78
                let flick=r.punch*exp(-x*x/1260)
                let deflect=(arc*60-behind*19+flick*35)
                let lift=(20*sin(1.82*q)+10*cos(3.41*q))*swell
                let spread=15*swell+22*abs(arc)+19*abs(flick)
                let curl=(4.6*swell+4.5*abs(arc))*sin(11*q)
                let scale=1+w*(-0.27+0.56*swell+0.14*abs(arc))
                tiles.append(Field(scale:scale,shift:w*(deflect+lift),part:w*spread,curl:w*curl))
            }
            field=tiles
            return
        }
        for i in -256...256{
            let x=Double(i)*2, distance=abs(x),lag=min(63.999,distance/7.25)
            let wave=sample(r.trail,lag)
            let crest=wave-sample(r.trail,lag-5)
            let os=sin(x*0.025+phase*1.12)
            let w=max(0,1-distance/493)
            let swell=power*(-0.41+0.65*level+0.35*push+0.21*wave)
            let shift=power*w*(os*(28*r.low+20*push)+23*crest+12*r.mid*cos(x*0.051-phase*1.8))
            let part=power*w*(10*r.low+13*wave+15*push)
            let curl=power*w*(6*shimmer+3*r.snap)*sin(x*0.158+phase*3.1)
            if let ridge=r.ridges {
                let arc=sample(ridge,lag)
                let rear=sample(ridge,lag-5)
                let drive=power*(1-distance/590)
                // A broad immediate flick at the nib, then the same
                // transient travels outward through the measured history.
                let flick=r.punch*power*exp(-x*x/8100)
                let mark=(arc*53-rear*17)*drive+flick*40
                let bloom=drive*abs(arc)
                tiles.append(Field(scale:1+swell*0.73+0.16*bloom+0.12*abs(flick),shift:shift*0.56+mark,part:part*0.64+bloom*24+abs(flick)*26,curl:curl*0.86))
            }else{tiles.append(Field(scale:1+swell,shift:shift,part:part,curl:curl))}
        }
        field=tiles
    }
    @inline(__always) func warp(_ pt:CGPoint,_ lane:Double,_ edge:Double)->CGPoint{
        let t=min(511.999,max(0,256+pt.x*0.5))
        let i=Int(t),f=t-Double(i)
        let a=field[i],b=field[i+1]
        let y=pt.y*(a.scale+f*(b.scale-a.scale))+(a.shift+f*(b.shift-a.shift))
        let spread=lane*(a.part+f*(b.part-a.part))+edge*(a.curl+f*(b.curl-a.curl))
        let v=y+spread,u=abs(v)
        let bounded=u>108 ? (108+36*(u-108)/(u-72))*(v<0 ? -1:1):v
        return CGPoint(x:pt.x,y:bounded)
    }
}
