import Foundation
import CoreGraphics

/// The stylus stays put in this space. A delayed phase along each stroke
/// carries the bends away from the nib, independently of the audio signal.
enum Hand {
    static func draw(_ s:Threads, _ kind:Int) {
        let reach = min(1.7, max(0,s.trail))
        guard reach>0 else{return}
        let length = reach<1 ? pow(reach,0.76) : 1+(reach-1)*0.23
        let height = min(1,sqrt(reach))
        let p = s.p
        func pt(_ x:Double, _ y:Double)->CGPoint {
            CGPoint(x:-x*length,y:y*height)
        }
        switch kind {
        case 0: // Flourish. One continuous gesture, with split nib on the turns.
            for j in 0...2 {
                let k = Double(j)
                s.trace(336,j==0 ? 1.44:0.65,[0.98,0.54,0.27][j]) { t in
                    let q = t*5
                    let index = min(4,Int(q))
                    let f = q-Double(index)
                    let a = 1-f
                    let i = index*3
                    func at(_ v:[Double])->Double {
                        let start = a*a*(a*v[i]+3*f*v[i+1])
                        let end = f*f*(3*a*v[i+2]+f*v[i+3])
                        return start+end
                    }
                    let x = at(sweepX), y = at(sweepY)
                    let b = p*0.89-x*0.018-k*0.12
                    let rise = sin(t*Double.pi)
                    let dx = (19*sin(b)+4*k)*rise+0.21*y*cos(p*0.63)
                    let flex = sin(1.62*b+1.5*t)
                    let dy = 20*flex*rise+11*t*cos(b*0.74)+k*t*4
                    return pt(x+dx,y*(0.94+0.22*cos(b))+dy)
                }
            }
        case 1: // Coil. The pitch and slant travel at different speeds.
            s.trace(620,1.16,0.94) { t in
                let b = p*1.2-7*t
                let bell = sin(Double.pi*t)
                let phase = 74*t+2.2*sin(8*t-p*0.9)-p*1.43
                let r = bell*(0.65+0.31*sin(b))
                let rise = r*sin(phase)
                let x = 352*t+15*bell*sin(b)+18*r*cos(phase)
                let slant = (40+19*sin(b*0.8))*rise
                let shape = 82*rise+19*bell*sin(6*t+p*0.67)
                return pt(x+slant,shape)
            }
        case 2: // Skitter. Rapid changes of pen direction against a slow wrist.
            for j in 0...1 {
                let d = Double(j)
                s.trace(1080,j==0 ? 1.07:0.62,j==0 ? 0.95:0.46) { t in
                    let b = 11*t-1.28*p
                    let z = 158*t+4*sin(16*t)-1.78*p+0.28*d
                    let n = sin(1.61*z)+0.35*sin(2.32*z+0.8)+0.24*cos(3.23*z)
                    let pinch = 0.5+0.5*cos(b+0.67*sin(1.43*b))
                    let r = min(1,t*12)*(1-t*t)*(0.13+0.7*pinch*pinch)
                    let y = (36*n+18*sin(z*0.24)+d*7)*r
                    let lift = sin(t*Double.pi)*(42*sin(b*0.71)+8*sin(0.19*z))
                    let x = 356*t+y*0.47+r*6*cos(z)
                    return pt(x,lift+y)
                }
            }
        case 3: // Bow. A set of freehand strokes snaps back through the same eye.
            for j in 0..<13 {
                let u = Double(j)/12
                let k = u-0.5
                s.trace(164,j==0 ? 1.42:0.73,0.88-0.47*u) { t in
                    let a = sin(Double.pi*t)
                    let b = 4.6*t-p*0.84+1.7*k
                    let flex = 0.76+0.22*cos(0.59*p+3*t)
                    let dx = 50*a*sin(b+0.47*k)+k*86*t*t
                    let x = 307*t+dx+16*a*cos(b*1.54)
                    let loop = sin(6.4*t+k*1.36+0.64*cos(b))
                    let y = a*(94*loop*flex+14*cos(b))+k*t*43
                    return pt(x,y)
                }
            }
        case 4: // Spool. A loose tangle slipping back and forth on a single thread.
            s.trace(2580,0.94,0.96) { t in
                let b = 0.86*p-1.6*t
                let center = 0.48+0.18*cos(b)
                let a = (t-center)*4.7
                let r = sin(Double.pi*t)*exp(-a*a)
                let angle = 82*t+3*sin(23*t-0.83*p)-1.16*p
                let x = 356*t+r*(63*cos(angle)+26*sin(2.16*angle))
                let drift = 24*sin(6.8*t-p*0.68)*sin(Double.pi*t)
                let y = r*(67*sin(angle)+23*cos(1.37*angle))+drift
                return pt(x,y)
            }
        default: // Carbon. Misregistered impressions from the same restless hand.
            for j in 0..<4 {
                let k = Double(j)
                s.trace(452,j==0 ? 1.48:0.75,[0.97,0.59,0.38,0.24][j]) { t in
                    let b = 7*t-0.91*p+0.12*k
                    let a = sin(Double.pi*t)
                    let q = 36*t-1.36*p+1.4*sin(2.76*b)
                    let push = a*(0.63+0.32*sin(b*1.4))
                    let lift = 67*sin(q)+18*cos(1.93*q)
                    let x = 349*t+push*(41*sin(q)+9*cos(q))+5*k*t
                    let y = lift*push+a*(16*cos(1.22*b)+4*k)
                    return pt(x,y)
                }
            }
        }
    }

    // Cubic control points. Each segment reuses the previous end point.
    private static let sweepX:[Double] = [0, 45, 28, 51, 85, 172, 116, 52, 147, 185, 246, 219, 206, 182, 251, 353]
    private static let sweepY:[Double] = [0, 41, -52, -53, -58, 85, 68, 49, -36, -27, -13, 52, 35, 3, -66, -9]
}
