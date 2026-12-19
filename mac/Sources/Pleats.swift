import CoreGraphics
import Foundation

/// A field of cross-sections of a moving sheet. The fold phase is continuous in
/// both score time and distance behind the head, including on reverse seeks.
enum Pleats {
    static func draw(_ s: Threads, _ kind: Int) {
        let length = max(0, s.trail)
        guard length > 0 else { return }
        let opacity = min(1, length * 5)
        let p = s.p
        let pi = Double.pi
        let n = [50, 31, 25, 62, 22, 31][kind]
        for i in 1...n {
            let u = Double(i) / Double(n)
            let arc = sin(pi * u)
            let pressure = (1 - 0.63 * u * u) * opacity
            let drift = 6.2 * u - p
            switch kind {
            case 0:
                // Voile. Shear and compress a thin curtain, pinning the two hems.
                let height = 103 - 49*u + 12*arc*cos(drift)
                let bias = 31*u*sin(drift - 0.4)
                let fold = drift * 1.57 + 0.6*sin(drift)
                s.trace(56, 0.70, 0.89*pressure) { t in
                    let v = 2*t - 1
                    let wave = sin(fold + 2.3*v) + 0.28*sin(2*fold - 1.4*v)
                    let x = -338*u + (18*arc + 22*u)*wave + 21*v*arc
                    let y = bias + v*height + 7*arc*sin(fold + v)
                    return CGPoint(x:x*length, y:y)
                }
            case 1:
                // Flute. Short nested ribs roughly follow a swept quill.
                let rise = sin(2.8*u - 0.71*p)
                let root = (1-u)*(57 + 24*sin(drift))
                let tip = 24+57*(1-u) + 18*arc
                let bend = (48 + 16*cos(drift))*arc
                s.trace(62, 0.87, 0.92*pressure) { t in
                    let v = 2*t - 1
                    let h = (1-t)*(-root) + t*tip
                    let x = -297*u - bend*(1-v*v) - 70*arc*t
                    let y = h + 31*u*rise + 10*arc*v*v
                    return CGPoint(x:x*length, y:y)
                }
            case 2:
                // Selvedge. The two edges peel away with different inertia.
                let d = u*u
                let offset = 1.35*cos(drift*0.68) + d*0.65
                s.trace(130, i%6 == 0 ? 1.05:0.63, 0.83*pressure) { t in
                    let ramp = 1-t
                    let fold = sin(5.3*t - 0.78*p + 1.9*u)
                    let curl = sin(9.8*t - p + offset)
                    let x = -331*t - sin(pi*t)*(61*fold + 26*u) - d*t*47
                    let y = (u-0.5)*180*ramp*ramp + t*25*curl + sin(pi*t)*(55*fold + 19*curl)
                    return CGPoint(x:x*length, y:y)
                }
            case 3:
                // Ruffle. Project a strip turning over itself along its long axis.
                let twist = 10*u - p + 0.74*sin(0.61*p + 5*u)
                let span = 94 - u*44
                let radius = 33*min(1,6*u)
                let rise = 32*min(1,4*u)*sin(drift*0.76)
                s.trace(45, 0.73, 0.87*pressure) { t in
                    let v = 2*t - 1
                    let angle = twist + 0.38*v
                    let x = -351*u + radius*v*sin(angle)
                    let y = rise + span*v*cos(angle)
                    return CGPoint(x:x*length, y:y)
                }
            case 4:
                // Skein. Sigmoid bundles cross, with just a few loose filaments.
                let lean = 35*sin(0.65*p + u*1.8)
                let offset = 24*cos(p - 2.2*u)
                let fall = u*61
                s.trace(140, 0.69, 0.90*pressure) { t in
                    let v = 2*t - 1
                    let turn = sin(2*pi*t)
                    let sway = sin(pi*t)
                    let x = -(330 - fall)*t + 72*turn*sway + 40*arc*turn + (lean - 55)*sway
                    let y = v*(84 - 83*u) + sway*(offset + 32*turn) + t*lean
                    return CGPoint(x:x*length, y:y)
                }
            default:
                // Folio. A fan held by its top corner, each leaf curling in depth.
                let spread = pow(u, 1.35)
                let curl = 39*sin(drift*1.14) + 16*sin(1.5*drift) - 32
                let reach = 325 + 34*sin(0.84*p)
                let base = 99 - spread*(76 + 45*cos(p*0.62))
                s.trace(70, 0.83, 0.82*pressure) { t in
                    let opening = 1 - cos(0.5*pi*t)
                    let pressure = sin(pi*t)
                    let x = -spread*reach*opening + u*pressure*(curl - 72*pressure)
                    let y = (1-t)*99 - t*base - 30*arc*pressure + 12*u*pressure*sin(drift)
                    return CGPoint(x:x*length, y:y)
                }
            }
        }
    }
}
