const fs=require('fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const load=f=>fs.readFileSync(__dirname+'/../web/'+f,'utf8');
let post;
const box=vm.createContext({self:{postMessage:v=>post=v},importScripts:()=>{},console,performance,document:{getElementById(){return null}},refresh(){},acceptGrid(){},observerClock:null,artState:{fileOffset:0},visualShift:0,Path2D:class{constructor(){this.pts=[]}moveTo(x,y){this.lineTo(x,y)}lineTo(x,y){assert.ok(Number.isFinite(x)&&Number.isFinite(y));this.pts.push(Math.round(y*100))}}});
for(const f of ['cadence.js','listen-worker.js','listen.js','strokes.js'])vm.runInContext(load(f).replace('return {load,play,levels,status,exportGraph,volume}', 'return {load,play,levels,status,exportGraph,volume,ready}'),box);
const L=vm.runInContext('Listen',box);
function analyze(samples){
 box.self.onmessage({data:{tracks:[samples,samples.map(v=>-v)],rate:24000}});
 L.ready(post);
 return post.estimate;
}
for(const bpm of [80,103,128,160,174]){
 const r=24000,a=new Float32Array(12*r);
 for(let i=0;i<a.length;i++){let sec=(i/r)%(60/bpm);a[i]=.37*Math.sin(sec*2*Math.PI*62)*Math.exp(-sec*32)}
 const result=analyze(a);
 console.log('clicks',bpm,result);assert.ok(result&&Math.abs(result.bpm-bpm)<.15)
}
assert.equal(analyze(new Float32Array(48000)),null);assert.equal(L.levels(1,{}).travel,0);
// Read the bundled stereo PCM fixture and downmix to the worker rate.
const wav=fs.readFileSync(__dirname+'/../mac/Assets/Side A.wav');
assert.equal(wav.readUInt32LE(24),48000);
assert.equal(wav.readUInt16LE(22),2);
assert.equal(wav.readUInt16LE(34),16);
const data=wav.indexOf('data',36);
assert.ok(data>=36);
const samples=new Float32Array(wav.readUInt32LE(data+4)/8);
for(let i=0;i<samples.length;i++){
 const start=data+8+i*8;
 for(let k=0;k<8;k+=2)samples[i]+=wav.readInt16LE(start+k)/131072;
}
console.log('demo',analyze(samples));
let last=-1,min=100,max=0;
for(let i=0;i<=6000;i++){
 const r=L.levels(i/200,{});assert.ok(r.travel>=last&&r.trail.every(Number.isFinite));if(last>0){min=Math.min(min,(r.travel-last)*200);max=Math.max(max,(r.travel-last)*200)}last=r.travel;
}
console.log('speed range',min,max);
const snap=L.levels(3.02,{});L.levels(20,{});assert.deepEqual(L.levels(3.02,{}),snap);
for(let i=0;i<30;i++){
 const image=(r)=>JSON.stringify(box.abStrokes(i,r.travel,1,false,box.responseBend(r,1,r.travel,i)));
 assert.notEqual(image(snap),image({...snap,low:0,mid:0,high:0,kick:0,snap:0,trail:new Float32Array(65)}));
}
box.observerClock={last:{levels:{...snap,velocity:2.1},input:'Audio live'},advancing:true,at:performance.now()-16};
const phase=L.levels(1,{}).travel;
assert.ok(phase>snap.travel&&phase<snap.travel+.15);
box.observerClock.advancing=false;assert.equal(L.levels(1,{}).travel,snap.travel);
console.log('PASS 30 web pens, demo, silence, seeks, linked projection, pause and inverted stereo');
box.observerClock=null;
function attacks(){
 const marks=[];
 for(let i=1,last=0;i<post.strikes.length;i+=2){
 const p=post.strikes[i];
 if(last*p<=0&&Math.abs(p)>.18)marks.push((i-1)/400);
 last=p;
 }
 return marks;
}
const demoHits=attacks();
const beats=Array.from({length:64},(_,i)=>i*60/128);
console.log('Demo events',demoHits.length,'first seconds',demoHits.filter(v=>v<3));
console.log('demo beats with matching hits',beats.filter(t=>demoHits.some(v=>Math.abs(v-t)<.025)).length);
const r=24000,att=[.153,.49,.811,.916,1.0217,1.498,1.712,2.104,2.538,3.867,4.26,4.482,4.785,5.461,5.589];
const a=new Float32Array(7*r);
for(let j=0;j<att.length;j++)for(let i=0;i<.26*r;i++)a[Math.round(att[j]*r)+i]+=.3*Math.sin(2*Math.PI*[65,890,8400][j%3]*i/r)*Math.exp(-40*i/r)
analyze(a);
const marks=attacks();
console.log('irregular detected',marks);
assert.equal(marks.length,att.length);
const error=Math.max(...att.map((v,i)=>Math.abs(v-marks[i])));
console.log('Worst analysis error',error*1000,'ms');
assert.ok(error<.006);
let held=L.levels(6.25,{});
assert.equal(held.position,att.length);
assert.equal(held.punch,0);
for(let j=0;j<att.length;j++){
 const hit=L.levels(att[j]+.008,{});
 assert.ok(Math.abs(hit.punch)>.3)
 assert.ok(hit.ridges.every(Number.isFinite))
}
for(let j=0;j<30;j++){
 const image=(r,b)=>JSON.stringify(box.abStrokes(j,r.position,1,false,box.responseBend(r,1,r.position,j,b)));
 const h=L.levels(.51,{});
 assert.notEqual(image(h,false),image(h,true));
}
box.artState.fileOffset=-150;
let late=L.levels(.65,{});
box.artState.fileOffset=0;
assert.deepEqual(late,L.levels(.5,{}));
console.log('PASS 30 locked styles, offset, silence, double hits and off-grid beats');
analyze(samples);
const simulated={...snap,position:7.15,positionRate:5.5};
const now=performance.now();
box.observerClock={last:{levels:simulated,input:'Audio live'},advancing:true,at:now-12};
const moving=L.levels(1,{});
assert.ok(moving.position>7.15&&moving.position<7.3);
box.observerClock.advancing=false;assert.equal(L.levels(1,{}).position,7.15);
box.observerClock.advancing=true;
box.visualShift=-100;
box.observerClock.history=[{time:now-120,levels:{...simulated,position:6.9}},{time:now-80,levels:simulated}];
const adjusted=L.levels(1,{});
assert.ok(adjusted.position>6.9&&adjusted.position<7.15);
console.log('PASS linked stroke interpolation with and without delay, and pause');
box.observerClock=null;box.visualShift=0;
const tr=L.levels(3.144,{});
assert.equal(tr.scrollTrace.length,450);
for(const speed of [180,240,320]){
 for(const t of [.25,.5,1]){
  const h=new Int16Array(450);
  for(let j=0;j<=2;j++)h[Math.round(80*t+j)*2]=4096;
  const sample=box.responseBend({...tr,scrollTrace:h,punch:0},1,0,0,true,speed)(0);
  const xs=Array.from({length:481},(_,i)=>i-480);
  const peak=xs.reduce((a,x)=>sample(x,0)>sample(a,0)?x:a);
  assert.ok(Math.abs(peak+speed*(t+.0125))<5);
  for(let x=0;x<480;x++)assert.ok(Math.abs(sample(x,0))<.001);
 }
}
console.log('PASS leftward web history at three speeds, no future echo');
