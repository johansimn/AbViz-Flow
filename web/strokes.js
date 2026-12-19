// AbViz Flow · local coordinates use the Mac player's up-positive y axis.
// All motion is a function of track time, independent of frame rate or seek history.
(() => {
  'use strict';
  const {PI, sin, cos, exp, sqrt, pow, tanh, min, max, abs, floor} = Math;
  globalThis.abPens = [
    'Wash', 'Delta', 'Slip', 'Hem', 'Current', 'Eddy',
    'Flourish', 'Coil', 'Skitter', 'Bow', 'Spool', 'Carbon',
    'Voile', 'Flute', 'Selvedge', 'Ruffle', 'Skein', 'Folio',
    'Gliss', 'Score', 'Reeds', 'Glide', 'Ligature', 'Cascade',
    'Veil', 'Parting', 'Gauze', 'Knot', 'Drift', 'Swell'
  ];
  globalThis.abGroups = ['Wet ink', 'Freehand', 'Pleats', 'Notation', 'Air'];
  globalThis.abSets = [
    [0, 19, 2, 1, 5, 3],
    [6, 7, 8, 9, 10, 11],
    [12, 13, 14, 15, 16, 17],
    [18, 4, 20, 21, 22, 23],
    [24, 25, 26, 27, 28, 29]
  ];

  const sweepX = [0, 45, 28, 51, 85, 172, 116, 52, 147, 185, 246, 219, 206, 182, 251, 353];
  const sweepY = [0, 41, -52, -53, -58, 85, 68, 49, -36, -27, -13, 52, 35, 3, -66, -9];

  globalThis.abStrokes = function abStrokes(id, phase, tail, mini = false, bend) {
    const paths = [];
    if (!(tail > 0)) return paths;
    const p = phase * PI / 4;

    // Both the wet and dry impressions reuse the exact same geometry.
    function trace(count, width, alpha, sample, dye = null) {
      if (alpha <= 0) return;
      const steps = mini ? max(6, floor(count / 3)) : count;
      const path = new Path2D(), warp = bend?.(paths.length);
      const start = sample(0);
      path.moveTo(start[0], warp?warp(start[0],start[1]):start[1]);
      for (let i = 1; i <= steps; i++) {
        const point = sample(i / steps);
        path.lineTo(point[0], warp?warp(point[0],point[1]):point[1]);
      }
      paths.push({
        path,
        width: mini ? max(2.6, width) : width,
        alpha: min(1, alpha + (mini ? 0.1 : 0)),
        dye: dye === null ? null : dye % 8
      });
    }

    if (id < 6) wet(id, p, tail, trace);
    else if (id < 12) hand(id - 6, p, tail, trace);
    else if (id < 18) pleats(id - 12, p, tail, trace);
    else if (id < 24) notation(id - 18, p, tail, trace);
    else if (id < 30) air(id - 24, p, tail, trace);
    return paths;
  };

  function wet(k, p, t, trace) {
    switch (k) {
      case 0: // Wash
        for (let i = 0; i < 17; i++) {
          const d = i / 8 - 1;
          const lag = 0.78*d + 0.26*sin(d*5.1 + p*0.43);
          const length = t*(381 + 51*cos(d*4.7 + p*0.77) + 31*sin(d*9.2 - p));
          const drift = 6*d + 10*d*sin(0.5*p);
          trace(200, i%5 === 0 ? 1.28 : 0.64, 0.83 - 0.19*abs(d), u => {
            const x = u*length, r = p - x/68;
            const a = 43*sin(1.14*r + lag) + 24*sin(1.87*r - 0.4 + 1.4*d);
            const b = 16*cos(0.59*r - d*2.6) + 12*sin(r*2.2 + d*4.9);
            return [-x + u*18*sin(3*r + lag), a + b + drift];
          }, 1 + floor(i/3));
        }
        break;
      case 1: // Delta
        for (let i = 0; i < 24; i++) {
          const d = i/23 - 0.5, l = 405*t*(1 - 0.27*d*d);
          trace(130, 0.63, 0.6, u => {
            const q = p - u*6.4, v = sin(u*PI);
            const bend = 34*cos(q*0.82 + 1.8*d) + 57*sin(1.3*q - d);
            const x = -l*u + 85*t*v*sin(q + 2.91*d + 0.5);
            return [x, bend*v + 45*d + u*27*sin(p*0.43)];
          }, floor(i/4) + 2);
        }
        break;
      case 2: // Slip
        for (let i = 0; i < 9; i++) {
          const d = i/8;
          trace(240, i === 4 ? 1.45 : 0.82, 0.87, u => {
            const q = p - 10*u, a = 1.73*q + d*1.1;
            const curl = (1 - exp(-14*u))*(1 - u*0.7);
            return [t*(-420*u + 87*curl*sin(a)), 41*cos(q*0.54) + 76*curl*sin(a*1.03 + d*0.2 + 1.7)];
          }, i);
        }
        break;
      case 3: // Hem
        for (let i = 0; i < 13; i++) {
          const d = i/12;
          trace(240, 0.88, 0.77, u => {
            const q = p - 7*u, stitch = sin(7*q + d*2.51);
            const y = 48*cos(q) + 33*sin(q*1.31 + d*4.1);
            return [t*(-422*u + 16*(1-u)*stitch*min(1, u*10)), y + 18*stitch*sin(q)];
          }, floor(i/2));
        }
        break;
      case 4: // Current
        for (let i = 0; i < 15; i++) {
          const d = i/14;
          trace(168, 0.71, 0.7, u => {
            const q = p - 7*u;
            const deflect = 0.5 + 0.49*sin(1.41*q + 2.5*d);
            const a = (1 - exp(-u*13))*(80*sin(q + d*3.8) + 25*cos(p + u*3));
            return [t*(-428*u - 58*(1-u)*deflect*(1-exp(-20*u))), a*deflect + 22*sin(q)];
          }, floor(i/2));
        }
        break;
      case 5: // Eddy
        for (let i = 0; i < 12; i++) {
          const d = i/11;
          trace(284, 0.84, 0.8, u => {
            const q = 7.4*u - p*0.71;
            const a = sin(q*2.7 + d*1.2), v = sin(u*PI);
            const x = t*(-u*378 + v*(102*a - 58*cos(q + d*2.15)));
            const y = 46*cos(q*2.7 + d*1.21) + 52*sin(q + sin(2.4*d));
            return [x, y];
          }, floor(i/2));
        }
        break;
    }
  }

  function hand(k, p, tail, trace) {
    const reach = min(1.7, max(0, tail));
    const length = reach < 1 ? pow(reach, 0.76) : 1 + (reach - 1)*0.23;
    const height = min(1, sqrt(reach));
    const pt = (x, y) => [-x*length, y*height];
    switch (k) {
      case 0: // Flourish
        for (let j = 0; j < 3; j++) {
          trace(336, j === 0 ? 1.44 : 0.65, [0.98, 0.54, 0.27][j], t => {
            const q = t*5, index = min(4, floor(q)), f = q - index, a = 1 - f, i = index*3;
            const at = v => a*a*(a*v[i] + 3*f*v[i+1]) + f*f*(3*a*v[i+2] + f*v[i+3]);
            const x = at(sweepX), y = at(sweepY), b = p*0.89 - x*0.018 - j*0.12;
            const rise = sin(t*PI), dx = (19*sin(b) + 4*j)*rise + 0.21*y*cos(p*0.63);
            const flex = sin(1.62*b + 1.5*t), dy = 20*flex*rise + 11*t*cos(b*0.74) + j*t*4;
            return pt(x + dx, y*(0.94 + 0.22*cos(b)) + dy);
          });
        }
        break;
      case 1: // Coil
        trace(620, 1.16, 0.94, t => {
          const b = p*1.2 - 7*t, bell = sin(PI*t);
          const phase = 74*t + 2.2*sin(8*t - p*0.9) - p*1.43;
          const r = bell*(0.65 + 0.31*sin(b)), rise = r*sin(phase);
          const x = 352*t + 15*bell*sin(b) + 18*r*cos(phase);
          const slant = (40 + 19*sin(b*0.8))*rise;
          return pt(x + slant, 82*rise + 19*bell*sin(6*t + p*0.67));
        });
        break;
      case 2: // Skitter
        for (let j = 0; j < 2; j++) {
          trace(1080, j === 0 ? 1.07 : 0.62, j === 0 ? 0.95 : 0.46, t => {
            const b = 11*t - 1.28*p, z = 158*t + 4*sin(16*t) - 1.78*p + 0.28*j;
            const n = sin(1.61*z) + 0.35*sin(2.32*z + 0.8) + 0.24*cos(3.23*z);
            const pinch = 0.5 + 0.5*cos(b + 0.67*sin(1.43*b));
            const r = min(1, t*12)*(1 - t*t)*(0.13 + 0.7*pinch*pinch);
            const y = (36*n + 18*sin(z*0.24) + j*7)*r;
            const lift = sin(t*PI)*(42*sin(b*0.71) + 8*sin(0.19*z));
            return pt(356*t + y*0.47 + r*6*cos(z), lift + y);
          });
        }
        break;
      case 3: // Bow
        for (let j = 0; j < 13; j++) {
          const u = j/12, d = u - 0.5;
          trace(164, j === 0 ? 1.42 : 0.73, 0.88 - 0.47*u, t => {
            const a = sin(PI*t), b = 4.6*t - p*0.84 + 1.7*d;
            const flex = 0.76 + 0.22*cos(0.59*p + 3*t);
            const dx = 50*a*sin(b + 0.47*d) + d*86*t*t;
            const x = 307*t + dx + 16*a*cos(b*1.54);
            const loop = sin(6.4*t + d*1.36 + 0.64*cos(b));
            return pt(x, a*(94*loop*flex + 14*cos(b)) + d*t*43);
          });
        }
        break;
      case 4: // Spool
        trace(2580, 0.94, 0.96, t => {
          const b = 0.86*p - 1.6*t, center = 0.48 + 0.18*cos(b);
          const a = (t - center)*4.7, r = sin(PI*t)*exp(-a*a);
          const angle = 82*t + 3*sin(23*t - 0.83*p) - 1.16*p;
          const x = 356*t + r*(63*cos(angle) + 26*sin(2.16*angle));
          const drift = 24*sin(6.8*t - p*0.68)*sin(PI*t);
          return pt(x, r*(67*sin(angle) + 23*cos(1.37*angle)) + drift);
        });
        break;
      case 5: // Carbon
        for (let j = 0; j < 4; j++) {
          trace(452, j === 0 ? 1.48 : 0.75, [0.97, 0.59, 0.38, 0.24][j], t => {
            const b = 7*t - 0.91*p + 0.12*j, a = sin(PI*t);
            const q = 36*t - 1.36*p + 1.4*sin(2.76*b);
            const push = a*(0.63 + 0.32*sin(b*1.4));
            const lift = 67*sin(q) + 18*cos(1.93*q);
            const x = 349*t + push*(41*sin(q) + 9*cos(q)) + 5*j*t;
            return pt(x, lift*push + a*(16*cos(1.22*b) + 4*j));
          });
        }
        break;
    }
  }

  function pleats(k, p, length, trace) {
    const opacity = min(1, length*5), n = [50, 31, 25, 62, 22, 31][k];
    for (let i = 1; i <= n; i++) {
      const u = i/n, arc = sin(PI*u), pressure = (1 - 0.63*u*u)*opacity, drift = 6.2*u - p;
      switch (k) {
        case 0: { // Voile
          const height = 103 - 49*u + 12*arc*cos(drift);
          const bias = 31*u*sin(drift - 0.4), fold = drift*1.57 + 0.6*sin(drift);
          trace(56, 0.70, 0.89*pressure, t => {
            const v = 2*t - 1;
            const wave = sin(fold + 2.3*v) + 0.28*sin(2*fold - 1.4*v);
            const x = -338*u + (18*arc + 22*u)*wave + 21*v*arc;
            return [x*length, bias + v*height + 7*arc*sin(fold + v)];
          });
          break;
        }
        case 1: { // Flute
          const rise = sin(2.8*u - 0.71*p), root = (1-u)*(57 + 24*sin(drift));
          const tip = 24 + 57*(1-u) + 18*arc, bend = (48 + 16*cos(drift))*arc;
          trace(62, 0.87, 0.92*pressure, t => {
            const v = 2*t - 1, h = (1-t)*(-root) + t*tip;
            const x = -297*u - bend*(1 - v*v) - 70*arc*t;
            return [x*length, h + 31*u*rise + 10*arc*v*v];
          });
          break;
        }
        case 2: { // Selvedge
          const d = u*u, offset = 1.35*cos(drift*0.68) + d*0.65;
          trace(130, i%6 === 0 ? 1.05 : 0.63, 0.83*pressure, t => {
            const ramp = 1-t;
            const fold = sin(5.3*t - 0.78*p + 1.9*u), curl = sin(9.8*t - p + offset);
            const x = -331*t - sin(PI*t)*(61*fold + 26*u) - d*t*47;
            const y = (u - 0.5)*180*ramp*ramp + t*25*curl + sin(PI*t)*(55*fold + 19*curl);
            return [x*length, y];
          });
          break;
        }
        case 3: { // Ruffle
          const twist = 10*u - p + 0.74*sin(0.61*p + 5*u), span = 94 - u*44;
          const radius = 33*min(1, 6*u), rise = 32*min(1, 4*u)*sin(drift*0.76);
          trace(45, 0.73, 0.87*pressure, t => {
            const v = 2*t - 1, angle = twist + 0.38*v;
            return [(-351*u + radius*v*sin(angle))*length, rise + span*v*cos(angle)];
          });
          break;
        }
        case 4: { // Skein
          const lean = 35*sin(0.65*p + u*1.8), offset = 24*cos(p - 2.2*u), fall = u*61;
          trace(140, 0.69, 0.90*pressure, t => {
            const v = 2*t - 1, turn = sin(2*PI*t), sway = sin(PI*t);
            const x = -(330 - fall)*t + 72*turn*sway + 40*arc*turn + (lean - 55)*sway;
            return [x*length, v*(84 - 83*u) + sway*(offset + 32*turn) + t*lean];
          });
          break;
        }
        case 5: { // Folio
          const spread = pow(u, 1.35);
          const curl = 39*sin(drift*1.14) + 16*sin(1.5*drift) - 32;
          const reach = 325 + 34*sin(0.84*p), base = 99 - spread*(76 + 45*cos(p*0.62));
          trace(70, 0.83, 0.82*pressure, t => {
            const opening = 1 - cos(0.5*PI*t), force = sin(PI*t);
            const x = -spread*reach*opening + u*force*(curl - 72*force);
            const y = (1-t)*99 - t*base - 30*arc*force + 12*u*force*sin(drift);
            return [x*length, y];
          });
          break;
        }
      }
    }
  }

  function notation(k, p, tail, trace) {
    const n = [11, 14, 15, 5, 8, 11][k];
    for (let j = 0; j < n; j++) {
      const v = j/(n-1), a = 2*v - 1, lag = 0.38*j + 0.41*cos(j*3.07);
      const l = tail*(327 + 70*cos(0.74*p + lag) + 23*sin(p + 3.27*j));
      const r = sin(p + lag), y = 72*a + 9*cos(1.71*j);
      trace(190, j%4 === 0 ? 1.31 : 0.78, 0.88, u => {
        const q = p - u*7.4, x = -u*l;
        switch (k) {
          case 0: { // Gliss
            const bend = 35*tanh(4*sin(0.8*q + lag));
            return [x, y*0.77 + (1-exp(-5*u))*bend + 22*cos(p)*exp(-10*u)];
          }
          case 1: { // Score
            const z = sin(q*0.68 + 1.18*lag), dip = 26*exp(-31*z*z);
            return [x + sin(q*5 + lag)*dip*(1-exp(-5*u)), y - 3 + dip*(j%2 === 0 ? 1 : -1) + 4*r];
          }
          case 2: { // Reeds
            const bend = 47*a*exp(-u*6)*cos(p + 1.35*j), flex = 15*sin(u*PI)*cos(q + v);
            return [x*(0.88 + 0.12*a*r), y*0.8 + bend + flex];
          }
          case 3: { // Glide
            const t = 3.1*sin(q*0.54 + lag) + 2.9*sin(q*0.41 + lag + j);
            return [x, 29*a + 54*tanh(t) + 13*sin(q*0.72)];
          }
          case 4: { // Ligature
            const turn = q*1.2 + lag, radius = 20 + 10*cos(turn + lag), spin = turn*2;
            const loop = sin(u*PI);
            return [x + radius*loop*sin(spin), y + loop*radius*cos(spin) + 10*sin(p + 2*j)];
          }
          case 5: { // Cascade
            const slide = tanh(2*sin(q*0.84 + lag/3)), old = 21*sin(lag*4) + 41*slide;
            return [x, old + 32*sin(p*0.89 + lag) + 16*a*cos(u*12 + p + lag)];
          }
        }
      }, floor(7*v));
    }
  }

  function air(k, p, tail, trace) {
    const n = [21, 13, 18, 8, 6, 15][k];
    for (let j = 0; j < n; j++) {
      const d = j/(n-1) - 0.5;
      trace(256, j === 0 ? 1.27 : 0.74, 0.81 - abs(d)*0.34, u => {
        const v = 2*u - 1, edge = cos(v*1.571), q = p + v*6.5, x = v*435*tail;
        switch (k) {
          case 0: { // Veil
            const bend = sin(q + d*3.5)*0.7 + sin(q*0.63 - d*3.4)*0.54;
            return [x, 101*bend*edge];
          }
          case 1: { // Parting
            const pinch = sin(v*3.14159);
            return [x, pinch*(81*sin(q*0.63 + 2*d) + 37*d) + 7*cos(p/2)];
          }
          case 2: { // Gauze
            const y = 54*cos(1.5*q + 2*d + sin(p*0.71)) + 46*sin(2*q + 1.3*d);
            return [x + 57*sin(q + d*2.2)*edge, y*edge];
          }
          case 3: { // Knot
            const y = cos(v*22 - p + d*1.47);
            const center = exp(-10*pow(v - 0.34*sin(p), 2));
            return [x + center*103*sin(v*22 - p + d*2.18), y*center*86 + 19*edge*sin(q)];
          }
          case 4: { // Drift
            const lag = d*4 + 0.47*sin(7*d);
            const y = 42*sin((1.07 + 0.4*d)*q + lag) + 36*cos(q*0.76 + 3*d);
            return [x, y + 17*sin(0.84*p - 5*v + d)];
          }
          case 5: { // Swell
            const a = exp(-6*pow(v + 0.38*cos(0.68*p + d), 2));
            return [x, a*(82*sin(3.4*q + 2*d) + 35*d)];
          }
        }
      });
    }
  }
})();
