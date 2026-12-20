'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
const read=name=>fs.readFileSync(__dirname+'/../web/'+name,'utf8');
const PreviewPacer=vm.runInNewContext(read('frames.js')+'\nPreviewPacer');
for(const hz of [30,59.94,60,90,120,144,165,240,360,540,1000]){
  for(const rate of [0,30,60,120]){
    const p=new PreviewPacer(String(rate)), expected=Math.min(rate||hz,hz);
    let draws=0,measurement;
    for(let n=0;n<Math.round(hz*10);n++){
      const time=1000*n/hz;
      if(p.take(time)){
        draws++;
        measurement=p.sample(time)??measurement;
      }
    }
    assert.ok(Math.abs(draws-expected*10)<=1,rate+' at '+hz+' Hz drew '+draws);
    assert.ok(Math.abs(measurement-expected)<=1,measurement+' vs '+expected);
    if(!rate)assert.equal(draws,Math.round(hz*10));
  }
}
const p=new PreviewPacer('30');
assert.ok(p.take(0));
assert.ok(!p.take(5));
assert.ok(p.take(8000));
assert.ok(!p.take(8002));
p.reset();
assert.ok(p.take(8003));
assert.ok(!p.take(8004));
p.reset('bad');
assert.ok(p.take(8005)&&p.take(8006));
// Run the actual browser loop with a fake display and independent media clock.
const js=read('flow.js'), frames=read('frames.js');
const elements={previewRate:{},previewStat:{},elapsed:{}};
const media={paused:false,ended:false,currentTime:0},draws=[];
let now=0,stored='30',pending;
const env=vm.createContext({media,document:{hidden:false},$:k=>elements[k],performance:{now:()=>now},
  localStorage:{getItem:()=>stored,setItem:(_,v)=>{stored=v}},
  requestAnimationFrame:callback=>{assert.ok(!pending);pending=callback;return 1},
  Ink:{paint:(_ctx,_state,t)=>draws.push(t)},clock:t=>t,ctx:{},artState:{},
  drawLive(){draws.push(now/1000);env.refresh()}});
vm.runInContext(frames+'\nlet frame=0,observerClock=null;\n'+js.slice(js.indexOf('const previewPacer='),js.indexOf('function resize()')),env);
const tick=ms=>{now=ms;media.currentTime=ms/1000;const fn=pending;pending=null;fn(now)};
env.refresh();
for(let i=0;i<240;i++)tick(i*1000/240);
assert.equal(draws.length,30);
assert.equal(draws.at(-1),mediaTime(232));
function mediaTime(i){return (i*1000/240)/1000}
elements.previewRate.value='0';elements.previewRate.onchange();
assert.equal(stored,'0');
for(let i=240;i<=480;i++)tick(i*1000/240);
assert.equal(draws.length,271);
assert.equal(elements.previewStat.textContent,'240 fps');
media.paused=true;tick(2001);
assert.equal(elements.previewStat.textContent,'');
assert.equal(pending,null);
vm.runInContext('observerClock={advancing:true,at:2000,limit:1}',env);
env.refresh();
for(let i=1;i<=240;i++)tick(2000+i*1000/360);
assert.equal(draws.length,512);
console.log('PASS uncapped preview, capped pacing, FPS readout, independent local and live playback clocks');
