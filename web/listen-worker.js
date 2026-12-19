'use strict';
importScripts('cadence.js');
// Same envelopes as the Mac renderer. Measure channels separately so
// stereo cancellation cannot hide the rhythm.
function meter(tracks,rate){
  const count=tracks.length, length=tracks[0].length, hop=rate/200;
  const out=new Float32Array(6*Math.ceil(length/hop)),pace=cadence();
  const pole=hz=>1-Math.exp(-2*Math.PI*hz/rate);
  const leak=pole(22),bottom=pole(205),top=pole(3100);
  const state=tracks.map(()=>({dc:0,low:0,sub:0,top:0,air:0}));
  const band=()=>({v:0,base:0,peak:.045});
  const low=band(),mid=band(),high=band();
  let kick=0,snap=0;
  function follow(f,v,floor,attack,decay){
    f.peak=Math.max(floor,v,f.peak*.9991);
    const target=Math.min(1,Math.max(0,(v-.0007)/(f.peak+.0001)));
    f.v+=(target-f.v)*(target>f.v?attack:decay);
    const rise=Math.max(0,f.v-1.17*f.base-.032);
    f.base+=(f.v-f.base)*(f.v>f.base?.12:.055);
    return rise;
  }
  for(let k=0,i=0;k<out.length;k+=6){
    const limit=Math.min(length,Math.round((k/6+1)*hop));
    const samples=Math.max(1,(limit-i)*count);
    let a=0,b=0,c=0;
    for(;i<limit;i++){
      for(let ch=0;ch<count;ch++){
        const v=Math.min(1,Math.max(-1,tracks[ch][i]||0)),f=state[ch];
        f.dc+=leak*(v-f.dc);
        const clean=v-f.dc;
        f.low+=bottom*(clean-f.low);f.sub+=bottom*(f.low-f.sub);
        f.top+=top*(clean-f.top);f.air+=top*(clean-f.top-f.air);
        const bright=clean-f.top-f.air,body=f.top-f.low;
        a+=f.sub*f.sub;b+=body*body;c+=bright*bright;
      }
    }
    const l=follow(low,Math.sqrt(a/samples),.055,.56,.077);
    const m=follow(mid,Math.sqrt(b/samples),.065,.42,.074);
    const h=follow(high,Math.sqrt(c/samples),.018,.70,.115);
    kick=Math.max(kick*.946,Math.min(1,l*2.35+m*.62));
    snap=Math.max(snap*.908,Math.min(1,h*1.7+m*1.05));
    out[k]=low.v;out[k+1]=mid.v;out[k+2]=high.v;out[k+3]=kick;out[k+4]=snap;
    out[k+5]=pace.step(low.v,mid.v,high.v,kick,snap);
  }
  return out;
}
// The ruler needs a single reference tempo, even while the drawing
// accelerates and decelerates. Fold the strongest attacks into a beat
// period. With too little evidence, leave the ruler for manual tapping.
function grid(a){
  const peaks=[];
  for(let i=0,last=0;i<a.length;i+=6){
    const strength=a[i+3]+.65*a[i+4],flux=strength-last*.94;
    last=strength;
    if(flux<.13)continue;
    const hit={t:i/1200,w:flux};
    if(!peaks.length||hit.t-peaks.at(-1).t>.08)peaks.push(hit);
    else if(flux>peaks.at(-1).w)peaks[peaks.length-1]=hit;
  }
  if(peaks.length<5||peaks.at(-1).t-peaks[0].t<1.45)return null;
  let start=0,sum=0,weight=0,from=0,to=0;
  for(let j=0;j<peaks.length;j++){
    sum+=peaks[j].w;
    while(peaks[j].t-peaks[start].t>55)sum-=peaks[start++].w;
    if(sum>weight){weight=sum;from=start;to=j}
  }
  const anchor=peaks[from].t;
  let best=0,rate=120,origin=0,support=0;
  function tryTempo(bpm){
    const period=60/bpm,n=Math.round(period*200),votes=new Float64Array(n);
    for(let i=from;i<=to;i++){
      const pt=peaks[i];
      votes[Math.round((pt.t-anchor)/period*n)%n]+=pt.w;
    }
    for(let j=0;j<n;j++){
      let score=votes[j];
      for(let k=1;k<7;k++)score+=(votes[(j+n-k)%n]+votes[(j+k)%n])*(1-k*k/49);
      const relative=(score/weight-7/n)/Math.sqrt(bpm);
      if(relative>best){best=relative;rate=bpm;origin=anchor+period*j/n;support=score/weight}
    }
  }
  for(let i=220;i<=840;i++)tryTempo(i/4);
  const center=rate;
  for(let i=-14;i<=14;i++)tryTempo(center+i*.02);
  if(support<.28||best<.016)return null;
  let period=60/rate;
  for(const size of [58,160,730]){
    let w=0,x=0,xx=0,y=0,xy=0;
    for(const hit of peaks){
      if(Math.abs(hit.t-anchor)>size)continue;
      const index=Math.round((hit.t-origin)/period),e=hit.t-origin-index*period;
      if(Math.abs(e)>.035)continue;
      const mass=hit.w*(1-Math.abs(e)/.035);
      w+=mass;x+=mass*index;xx+=mass*index*index;y+=mass*e;xy+=mass*e*index;
    }
    if(w*xx-x*x<=1e-6)continue;
    const slope=(w*xy-x*y)/(w*xx-x*x);
    origin+=(y-slope*x)/w;period+=slope;
  }
  const bpm=Math.round(600/period)/10;
  if(!(bpm>=54&&bpm<=211))return null;
  origin=((origin%period)+period)%period;
  return {bpm,origin:origin<.009||origin>period-.009?0:origin};
}
self.onmessage=({data:{tracks,rate}})=>{
  const result=meter(tracks,rate);
  const strikes=new Float32Array(result.length/3),hits=hitTracker();
  for(let j=0,k=0;j<result.length;j+=6,k+=2){
    hits.step(result[j+3],result[j+4]);
    strikes[k]=hits.position;strikes[k+1]=hits.punch;
  }
  self.postMessage({result,strikes,estimate:grid(result)},[result.buffer,strikes.buffer]);
};
