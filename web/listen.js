'use strict';
const Listen=(()=>{
  let events=null,current=null,job=null,generation=0,controller,context,runtime,mode='loading';
  const writers=new WeakMap();
  let gain=null;
  const lim=v=>Math.max(0,Math.min(1,v));
  function status(){
    if(!document.getElementById('audioNote'))return;
    const note=$('audioNote');
    const input=observerClock?.last?.input;
    let label=mode==='loading'?'Reading audio…':mode==='live'?'Live analysis':mode==='failed'?'Clock only':'Track audio';
    if(observerClock)label=input==='Audio live'&&!observerClock.last?.levels?'Clock only':input||'Clock only';
    if(observerClock?.last?.service!=='All Mac audio'&&observerClock?.custom&&(!observerClock.last?.levels||input==='No signal'))label='Beat grid';
    if(artState.react===0)label='Off';
    if(label===note.textContent&&note.dataset.active!=null)return;
    note.dataset.active=String(['Audio live','Track audio','Live analysis'].includes(label));
    note.textContent=label;
    $('audioHelp').hidden=!observerClock||artState.react===0||label==='Audio live'||label==='Paused';
    $('audioHelp').textContent=observerClock?.last?.service==='All Mac audio'?'Play audio on this Mac. If the line stays quiet, check System Audio Recording access for AbViz Flow.':label==='No signal'?'No sound received. Check audio access or use Tap tempo for a beat pulse.':label==='Beat grid'?'Using tapped beats. Choose React to audio in the Mac app for the actual sound.':'Select React to audio under Lines in the Mac app for this track.';
  }
  function ready({result,strikes,estimate}){
    events=strikes;
    current=result;acceptGrid(estimate);mode='map';status();refresh();
  }
  async function load(file,duration,video=false){
    const key=++generation;
    controller?.abort();job?.terminate();job=null;current=null;events=null;runtime?.clear();
    controller=new AbortController();
    mode='loading';status();
    if(duration>720||file?.size>100*1024*1024||video&&file?.size>50*1024*1024){
      mode='live';status();return;
    }
    try{
      const bytes=file?await file.arrayBuffer():await (await fetch('side-a.mp3',{signal:controller.signal})).arrayBuffer();
      if(key!==generation)return;
      const decoder=new OfflineAudioContext(2,1,24000);
      const audio=await decoder.decodeAudioData(bytes);
      if(key!==generation)return;
      if(video&&Math.abs(audio.duration-duration)>.08)throw Error('Offset media');
      const tracks=Array.from({length:Math.min(6,audio.numberOfChannels)},(_,i)=>audio.getChannelData(i).slice());
      const task=job=new Worker('listen-worker.js');
      task.onmessage=e=>{if(key===generation)ready(e.data);task.terminate()};
      task.onerror=()=>{if(key===generation){mode='live';status()}task.terminate()};
      task.postMessage({tracks,rate:audio.sampleRate},tracks.map(t=>t.buffer));
    }catch(_){if(key===generation){mode='live';status()}}
  }
  function at(t){
    const a=current;
    function value(lag,band){
      const z=200*(t-lag);
      if(z<0)return 0;
      if(z>=a.length/6)return band===5?a[a.length-1]:0;
      const i=Math.floor(z),j=i*6+band;
      return a[j]+(z-i)*((a[j+6]??a[j])-a[j]);
    }
    const wave=lag=>.77*value(lag,3)+.36*value(lag,4)+.19*value(lag,0);
    const travel=value(0,5),trail=new Float32Array(65);
    let lag=0,prev=0,edge=0,prior=wave(0),peak=prior;
    for(let i=0;i<65;i++){
      const target=i*.0125;
      while(edge<target){
        prev=edge;prior=peak;lag+=.0125;
        edge=.72*lag+.14*Math.max(0,travel-value(lag,5));
        peak=wave(lag);
      }
      trail[i]=prior+(peak-prior)*(target-prev)/Math.max(.00001,edge-prev);
    }
    let before=trail[0];
    for(let i=0;i<64;i++){
      const now=trail[i];trail[i]=(before+2*now+trail[i+1])*.25;before=now;
    }
    function readStrike(lag,index){
      const z=200*(t-lag);
      if(z<0)return 0;
      if(z>=events.length/2)return events[events.length-2+index];
      const i=Math.floor(z),j=i*2+index;
      return events[j]+(z-i)*((events[j+2]??events[j])-events[j]);
    }
    const ridges=new Float32Array(65);
    for(let i=0;i<65;i++)ridges[i]=readStrike(.0125*i,1);
    before=ridges[0];
    for(let i=0;i<64;i++){
      const now=ridges[i];ridges[i]=(before+2*now+ridges[i+1])*.25;before=now;
    }
    // Use the song position to rebuild the last 2.8 seconds, so a seek or
    // an out-of-order export frame needs no previous paint calls.
    const scrollTrace=new Int16Array(450);
    for(let i=0;i<=224;i++){
      const age=i/80;
      scrollTrace[2*i]=Math.round(4096*readStrike(age,1));
      scrollTrace[2*i+1]=Math.round(4096*(.46*value(age,0)+.23*value(age,1)+.14*value(age,2)+.47*wave(age)));
    }
    return {scrollTrace,low:value(0,0),mid:value(0,1),high:value(0,2),kick:value(0,3),snap:value(0,4),trail,travel,
      position:readStrike(0,0),punch:readStrike(0,1),ridges};
  }
  // Very long files and video containers the offline decoder cannot open
  // use the local playback graph. There is no microphone or network input.
  function streaming(ctx,node,dest){
    const analyser=ctx.createAnalyser();
    analyser.fftSize=2048;analyser.smoothingTimeConstant=.2;
    node.connect(analyser);analyser.connect(dest);
    const bins=new Float32Array(analyser.frequencyBinCount);
    const hz=ctx.sampleRate/analyser.fftSize;
    const band=(lo,hi)=>{
      let sum=0;
      for(let j=Math.max(1,Math.round(lo/hz));j<Math.min(bins.length,Math.round(hi/hz));j++)sum+=Math.pow(10,bins[j]/10);
      return lim(Math.sqrt(sum)*6);
    };
    let marks=[],previous,last=-1,pace=cadence(),hits=hitTracker(),fraction=0;
    const clear=()=>{marks=[];pace=cadence();hits=hitTracker();fraction=0;previous=null;last=-1};
    function read(time,paused){
      if(time<last||time-last>.35)clear();
      if(paused||time===last)return previous;
      analyser.getFloatFrequencyData(bins);
      const dt=Math.max(0,time-last);
      const low=band(22,185),mid=band(185,3000),high=lim(2*band(3000,15000));
      const kick=Math.max((previous?.kick||0)*Math.exp(-dt*10),lim((low-(previous?.low||0))*2.9));
      const snap=Math.max((previous?.snap||0)*Math.exp(-dt*18),lim((high-(previous?.high||0))*2.2));
      fraction+=last<0?1:dt*200;
      for(;fraction>=1;fraction--){pace.step(low,mid,high,kick,snap);hits.step(kick,snap)}
      const travel=pace.travel+pace.velocity*fraction/200;
      marks.push({at:time,punch:hits.punch,pressure:.46*low+.23*mid+.14*high+.47*(.77*kick+.36*snap+.19*low),time:time*.72+.14*travel,v:.77*kick+.36*snap+.19*low});last=time;
      while(marks.length>1&&marks[1].at<time-2.85)marks.shift();
      const trail=new Float32Array(65);
      for(let i=0,j=marks.length-1;i<65;i++){
        const target=marks.at(-1).time-i*.0125;
        while(j>0&&marks[j].time>target)j--;
        const a=marks[j],b=marks[j+1]||a;
        trail[i]=target<a.time?0:a.v+(b.v-a.v)*lim((target-a.time)/(b.time-a.time||1));
      }
      const ridges=new Float32Array(65);
      for(let i=0,j=marks.length-1;i<65;i++){
        const x=time-i*.0125;
        while(j>0&&marks[j].at>x)j--;
        const a=marks[j],b=marks[j+1]||a;
        ridges[i]=x<a.at?0:a.punch+(b.punch-a.punch)*lim((x-a.at)/(b.at-a.at||1));
      }
      const scrollTrace=new Int16Array(450);
      for(let i=0,j=marks.length-1;i<=224;i++){
        const x=time-i/80;
        while(j>0&&marks[j].at>x)j--;
        const a=marks[j],b=marks[j+1]||a,f=lim((x-a.at)/(b.at-a.at||1));
        if(x<a.at)break;
        scrollTrace[2*i]=Math.round(4096*(a.punch+(b.punch-a.punch)*f));
        scrollTrace[2*i+1]=Math.round(4096*(a.pressure+(b.pressure-a.pressure)*f));
      }
      return previous={scrollTrace,low,mid,high,kick,snap,trail,travel,ridges,punch:hits.punch,position:hits.position};
    }
    return {clear,read};
  }
  function play(){
    if(mode!=='map'&&!context){
      try{
        context=new AudioContext();
        const node=context.createMediaElementSource(media);
        gain=context.createGain();gain.connect(context.destination);
        gain.gain.value=media.volume;media.volume=1;
        runtime=streaming(context,node,gain);
      }catch(_){mode='failed';status()}
    }
    if(context?.state==='suspended')context.resume().catch(()=>{mode='failed';status()});
  }
  function exportGraph(source,sound,output){
    const node=sound.createMediaElementSource(source);
    if(current)node.connect(output);
    else writers.set(source,streaming(sound,node,output));
  }
  function levels(t,source){
    if(observerClock){
      const c=observerClock,d=c.last;
      if(!d)return null;
      if(d.service==='All Mac audio'||!c.custom||d.levels&&!['Beat grid','No signal'].includes(d.input)){
        const delay=Math.max(0,-visualShift);
        let r=d.levels;
        if(delay&&c.advancing&&c.history?.length){
          const target=performance.now()-delay;
          for(let i=c.history.length-1;i>=0;i--){
            const a=c.history[i],b=c.history[i+1];
            r=a.levels;
            if(a.time>target)continue;
            if(!b)return r;
            const f=lim((target-a.time)/Math.max(1,b.time-a.time)),other=b.levels;
            const shape={...r};
            for(const key of ['low','mid','high','kick','snap','travel','position','punch']){
              if(Number.isFinite(r[key])&&Number.isFinite(other[key]))shape[key]+=f*(other[key]-r[key]);
            }
            for(const key of ['ridges','trail','scrollTrace']){
              if(r[key]&&other[key])shape[key]=r[key].map((v,j)=>v+f*(other[key][j]-v));
            }
            return shape;
          }
          return r;
        }
        if(!r||!c.advancing||!Number.isFinite(r.travel))return r||null;
        // Coast between desktop snapshots. Bound the prediction to one poll.
        const elapsed=Math.min(.066,Math.max(0,(performance.now()-c.at)/1000));
        const travel=Math.max(c.lastStroke||0,r.travel+elapsed*(r.velocity||0)*Math.exp(-elapsed*2.8));
        c.lastStroke=travel;
        const old=c.prior,blend=Math.max(0,1-elapsed/.026);
        const shape={...r,travel,traceAge:Math.min(.032,elapsed)};
        // Continue only the observed stroke. Never cross into a new one
        // until the desktop actually detects a transient.
        if(Number.isFinite(r.position)){
          const step=Math.min(.024,elapsed);
          const rate=Number.isFinite(r.positionRate)?r.positionRate:
            old&&c.step>0?Math.max(0,(r.position-old.position)/c.step):0;
          const pos=r.position+step*Math.min(32,rate||0)*Math.exp(-step*4);
          shape.position=c.lastPosition=Math.min(Math.ceil(r.position),Math.max(c.lastPosition||0,pos));
        }
        if(!old||!blend)return shape;
        for(const key of ['low','mid','high','kick','snap']){
          const weight=blend*(r[key]>old[key]?.32:.8);
          shape[key]+=weight*(old[key]-r[key]);
        }
        if(old.ridges&&r.ridges){
          shape.ridges=r.ridges.map((v,i)=>v+(old.ridges[i]-v)*blend*.4);
        }
        shape.trail=r.trail.map((v,i)=>v+(old.trail[i]-v)*blend*.72);
        return shape;
      }
      const period=60/artState.bpm;
      const rise=lag=>Math.exp(-(((t-lag-artState.anchor)%period+period)%period)/.092);
      const kick=rise(0),trail=Array.from({length:65},(_,i)=>.055+rise(.0125*i)*.97);
      return {low:.29+.44*kick,mid:.34,high:.12,kick,snap:.33*kick,trail};
    }
    if(current)return at(Math.max(0,t+(artState.fileOffset||0)/1000));
    return (writers.get(source)||runtime)?.read(t,source.paused);
  }
  function volume(value){
    if(gain)gain.gain.value=Number(value);
    else media.volume=Number(value);
  }
  return {load,play,levels,status,exportGraph,volume};
})();

function responseBend(r,amount,phase,pen,locked=false,rate=0){
  const field=new Float32Array(513*4),p=phase*Math.PI/4;
  const power=amount*[1,.84,.75,.78,.97][Math.floor(pen/6)];
  const m=.64*r.low+.34*r.mid+.17*r.high;
  function sample(a,d){
    const t=Math.max(0,d),i=Math.floor(t),f=t-i;
    const y=a[i],z=a[i+1],l=(z-a[Math.max(0,i-1)])*.5,h=(a[Math.min(64,i+2)]-y)*.5;
    const v=y+f*(l+f*(3*(z-y)-2*l-h+f*(l+h-2*(z-y))));
    return Math.max(Math.min(y,z),Math.min(Math.max(y,z),v));
  }
  const trace=r.scrollTrace;
  const moving=rate>0&&trace?.length===450;
  function past(age,key){
    const z=Math.max(0,Math.min(223.999,age)),i=Math.floor(z),f=z-i;
    const at=i=>trace[2*Math.max(0,Math.min(224,i))+key]/4096;
    const a=at(i-1),b=at(i),c=at(i+1),d=at(i+2);
    return ((a+2*b+c)*(1-f)+(b+2*c+d)*f)*.25;
  }
  for(let n=-256;n<=256;n++){
    if(moving){
      const x=n*2,k=(n+256)*4,age=Math.max(0,(-x/rate-(r.traceAge||0))*80);
      const fade=Math.max(0,Math.min(1,(493+x)/134)),w=power*fade*fade*(3-2*fade);
      const front=x>0?Math.exp(-x*x/1550):1;
      const swell=past(age,1)*front,arc=locked?past(age,0)*front:0;
      const behind=locked?past(age+4,0)*front:0;
      const q=p+x/78,flick=locked?r.punch*Math.exp(-x*x/1260):0;
      field[k]=1+w*(-.27+.56*swell+.14*Math.abs(arc));
      field[k+1]=w*(arc*60-behind*19+flick*35+(20*Math.sin(1.82*q)+10*Math.cos(3.41*q))*swell);
      field[k+2]=w*(15*swell+22*Math.abs(arc)+19*Math.abs(flick));
      field[k+3]=w*(4.6*swell+4.5*Math.abs(arc))*Math.sin(11*q);
      continue;
    }
    const x=n*2,d=Math.abs(x),lag=Math.min(63.999,d/7.25);
    const wave=sample(r.trail,lag);
    const crest=wave-sample(r.trail,lag-5),w=power*Math.max(0,1-d/493),k=(n+256)*4;
    field[k]=1+power*(-.41+.65*m+.35*r.kick+.21*wave);
    field[k+1]=w*(Math.sin(x*.025+p*1.12)*(28*r.low+20*r.kick)+23*crest+12*r.mid*Math.cos(x*.051-p*1.8));
    field[k+2]=w*(10*r.low+13*wave+15*r.kick);
    field[k+3]=w*(6*(r.high+.58*r.snap)+3*r.snap)*Math.sin(x*.158+p*3.1);
    if(locked&&r.ridges){
      const arc=sample(r.ridges,lag);
      const drive=power*(1-d/590),bloom=drive*Math.abs(arc),flick=r.punch*power*Math.exp(-x*x/8100);
      field[k]=1+(field[k]-1)*.73+.16*bloom+.12*Math.abs(flick);
      field[k+1]=field[k+1]*.56+(arc*53-sample(r.ridges,lag-5)*17)*drive+flick*40;
      field[k+2]=field[k+2]*.64+bloom*24+Math.abs(flick)*26;
      field[k+3]*=.86;
    }
  }
  return lane=>{
    const part=Math.sin(lane*.38-1.85),edge=Math.sin(lane*.81+1.32);
    return (x,y)=>{
      const t=Math.max(0,Math.min(511.999,256+x*.5)),i=Math.floor(t),f=t-i,k=i*4;
      const a=y*field[k]+field[k+1]+part*field[k+2]+edge*field[k+3];
      const b=y*field[k+4]+field[k+5]+part*field[k+6]+edge*field[k+7];
      const v=a+f*(b-a),u=Math.abs(v);
      return u>108?(108+36*(u-108)/(u-72))*Math.sign(v):v;
    };
  };
}
