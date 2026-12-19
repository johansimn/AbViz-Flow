'use strict';
// The Mac app alone can read the selected player. Only the tab that initiates
// a confirmed session receives these snapshots. No player audio is requested.
let liveAttempt=null,liveSession=null,parked=null,newSession,visualShift=0;
const localAddress='http://127.0.0.1:52741/clock';
const providerName=key=>({apple:'Apple Music',spotify:'Spotify',output:'All Mac audio'}[key]);
function followURL(service,url){
  const params=new URLSearchParams({service,session:newSession});
  if(url&&service!=='output')params.set('url',url);
  return 'abviz-flow://follow?'+params;
}
function cancelPoll(job){
  if(!job)return;
  job.cancelled=true;clearTimeout(job.timer);job.abort?.abort();
}
function chooseAgain(){
  cancelPoll(liveAttempt);liveAttempt=null;
  newSession=crypto.randomUUID();
  $('pairing').hidden=true;$('syncChoice').hidden=false;
  $('liveOutput').href=followURL('output');
  $('liveApple').href=followURL('apple');$('liveSpotify').href=followURL('spotify');
  $('music').oninput();
}
$('music').oninput=()=>{
  const url=catalog($('music').value.trim()),link=$('handoff');
  link.setAttribute('aria-disabled',String(!url));
  if(!url)link.removeAttribute('href');
  else link.href=followURL(url.includes('music.apple.com/')?'apple':'spotify',url);
  $('linkInfo').textContent=url===null?'Use a full open.spotify.com or music.apple.com link.':url?'Confirm the selection in the Mac app.':'Song, album or playlist';
};
function openLinks(text=''){
  if(busy)return;
  $('music').value=text;chooseAgain();$('links').showModal();
}
$('linkBtn').onclick=()=>openLinks();
$('links').onclose=()=>{cancelPoll(liveAttempt);liveAttempt=null};
$('retryLink').onclick=chooseAgain;
for(const id of ['liveSpotify','liveApple','liveOutput','handoff']){
  $(id).onclick=e=>{
    if(!$(id).hasAttribute('href')){e.preventDefault();return}
    const key=new URL($(id).href).searchParams.get('service');
    // Preserve the user gesture for the external protocol prompt.
    beginFollow(key,newSession);
  }
}
function beginFollow(key,session){
  cancelPoll(liveAttempt);
  const job={session,expected:providerName(key),began:performance.now(),cancelled:false};
  liveAttempt=job;
  media.pause();clearTimeout(pending);dragging=null;
  $('syncChoice').hidden=true;$('pairing').hidden=false;
  $('which').textContent=key==='output'?'Match this code in AbViz Flow 1.9 or later on this Mac.':'Follow '+job.expected+' from this Mac. Confirm this code in AbViz Flow.';
  $('pairCode').textContent=session.slice(-6).toUpperCase();
  $('pairNote').textContent=key==='output'?'Choose “Connect this tab to all Mac audio” in the app. All apps can move the lines, including calls and notifications.':'Match the code in the Mac app. Keep audio reaction checked and choose Connect this tab.';
  job.timer=setTimeout(()=>pollLive(job),450);
}
function parkLocal(){
  ++fileSerial;
  media.pause();clearTimeout(pending);dragging=null;
  const {video,bpm,anchor,meter,ruler}=artState;
  parked={playhead:$('pin').value,scrollOrigin:artState.scrollOrigin,video,bpm,anchor,meter,ruler,gridEdited,tempoText:$('tempoBtn').textContent,title:$('name').textContent,format:$('format').textContent,help:$('timingStatus').textContent};
  document.body.classList.add('following');
  $('seek').disabled=true;$('endLive').hidden=false;$('localKeys').hidden=true;
  $('shift').value=visualShift;$('shift').oninput();
  $('art').setAttribute('aria-label','Live playhead. Double-click for full screen.');
  artState.video=false;
}
function leaveLive(){
  cancelPoll(liveSession);liveSession=null;observerClock=null;
  if(!parked)return;
  const {title,format,help,video,bpm,anchor:origin,meter,ruler,gridEdited:edited,tempoText}=parked;
  if($('pin').querySelector('option[value="move"]').disabled){
    $('pin').querySelector('option[value="move"]').disabled=false;
    $('pin').value=parked.playhead;
    artState.scroll=parked.playhead==='scroll';
    artState.pinned=parked.playhead!=='move';
  }
  artState.scrollOrigin=parked.scrollOrigin;
  parked=null;
  document.body.classList.remove('following');
  $('seek').disabled=false;$('endLive').hidden=true;$('localKeys').hidden=false;
  $('shift').value=artState.fileOffset;$('shift').oninput();$('linkStatus').hidden=true;
  $('art').setAttribute('aria-label','Animated ink trails. Drag to seek. Double-click for full screen.');
  $('track').hidden=false;$('duration').hidden=false;
  $('name').textContent=title;$('name').title=title;$('format').textContent=format;
  $('format').title='';$('linkBtn').querySelector('span').textContent='Link music';
  artState.video=video;artState.ruler=ruler;artState.meter=meter;
  $('meter').value=String(meter);$('ruler').checked=ruler;
  taps=[];tempo(bpm);anchor(origin);$('timingStatus').textContent=help;
  gridEdited=edited;$('tempoBtn').textContent=tempoText;
  if(!edited&&!demo&&estimatedGrid)resetGrid();
  Listen.status();controls();transport();resize();
}
$('endLive').onclick=leaveLive;
function livePosition(t=performance.now()){
  const c=observerClock;
  const travel=c.advancing?cap((t-c.at)/1000,0,c.limit):0;
  return cap(c.position+travel,0,c.duration||Infinity);
}
function drawLive(){
  const t=performance.now(),c=observerClock,len=c.duration,at=livePosition(t);
  const pictureTime=cap(at+visualShift/1000,0,len||Infinity);
  const drawing=(!len&&!artState.pinned)?{...artState,pinned:true}:artState;
  Ink.paint(ctx,drawing,pictureTime,{duration:len||Math.max(60,at+60)});
  $('elapsed').textContent=clock(at);
  if(len){
    $('duration').textContent=clock(len);$('seek').max=len;
    $('seek').value=at;$('seek').setAttribute('aria-valuetext',clock(at));fill($('seek'));
  }
  if(c.advancing && !document.hidden){
    if(t-c.at<c.limit*1000)refresh();
    else { $('badge').dataset.live='no';$('badge').textContent='Waiting' }
  }
}
function liveGrid(data){
  taps=[];
  tempo(data.tempo||120);anchor(data.origin||0);
  artState.meter=data.meter||4;$('meter').value=String(artState.meter);
  observerClock.custom=false;Listen.status();
  if(!data.tempo)$('tempoBtn').textContent='Tap BPM';
  $('timingStatus').textContent=data.tempo?'Using the Mac player’s grid. Tap or edit to adjust it in this tab.':'The cursor follows elapsed time. Tap on the beat to set tempo and phase, or enter a BPM and mark beat one.';
}
// A moving transport does not tell us if the player is audible.
function sourceState(data,react,custom){
  if(!data.title)return ['Waiting',data.status||'Play a track in '+data.service+'.',0];
  const control=data.service===providerName('output')?'Control playback in your apps':'Control playback in '+data.service;
  if(!data.advancing)return [data.status==='Live'?'Waiting':data.status,control,0];
  if(!react)return ['React off','Raise React under Lines to follow the sound.',0];
  const r=data.levels;
  if(r&&data.input==='Audio live'){
    const intensity=Math.min(1,.27*Math.min(1,.62*r.low+.56*r.mid+.24*r.high)+.34*r.kick+.23*r.snap+.58*Math.abs(r.punch||0));
    return ['Audio live',control,intensity];
  }
  if(data.service===providerName('output')){
    if(data.input==='Audio unavailable')return ['Audio unavailable','Check System Audio Recording access and retry in AbViz Flow.',0];
    return [data.input==='Listening…'?'Listening…':'No signal','Waiting for audio on this Mac.',0];
  }
  if(data.input==='Beat grid'||custom)return ['Beat grid','Following tapped beats.',0];
  if(data.input==='No signal')return ['No signal','Play on this Mac and check audio access in AbViz Flow.',0];
  if(data.input==='Listening…'||data.input==='Waiting for play')return [data.input,'Waiting for sound from '+data.service+'.',0];
  return ['Clock only','Choose Lines → React to audio in the Mac app.',0];
}
function showSource(data){
  const [label,hint,level]=sourceState(data,artState.react,observerClock?.custom);
  const badge=$('badge'),text=$('controlHint');
  if(badge.textContent!==label)badge.textContent=label;
  if(text.textContent!==hint)text.textContent=hint;
  badge.dataset.live=label==='Audio live'?'yes':'no';
  badge.style.setProperty('--level',String(1+level*.6));
}
function updateClock(data,at,latency){
  const c=observerClock;
  const changed=c.track!==data.track||!c.last;
  // A new Mac title can arrive mid-session. Keep the same audio history and ruler.
  if(changed||data.title!==c.last.title||data.artist!==c.last.artist){
    $('name').title=$('name').textContent=data.title||data.service;
    $('format').title=$('format').textContent=data.artist||data.service;
  }
  const timed=changed||c.last.tempo!==data.tempo||c.last.origin!==data.origin||c.last.meter!==data.meter;
  const snap=changed||c.advancing!==data.advancing;
  const predicted=changed?0:livePosition(at);
  const advance=data.advancing?Math.min(latency,data.remaining):0;
  const raw=data.position+advance;
  const error=raw-predicted;
  if(snap||Math.abs(error)>.1)taps=[];
  c.position=!snap&&data.advancing&&Math.abs(error)<.016?raw-error*.25:raw;
  c.step=(at-c.at)/1000;
  c.at=at;c.duration=data.duration;c.track=data.track;
  const soundChange=changed||c.last?.input!==data.input;
  const discontinuity=changed||Math.abs(error)>.4||soundChange||!data.advancing||
    (data.levels?.travel??0)<(c.last?.levels?.travel??0);
  if(discontinuity){c.lastStroke=0;c.lastPosition=0;c.history=[]}
  if(data.levels){
    c.history.push({time:at,levels:data.levels});
    while(c.history.length>1&&c.history[1].time<at-560)c.history.shift();
  }
  c.prior=discontinuity?null:c.last?.levels;
  c.limit=cap(data.remaining-advance,0,.32);c.advancing=data.advancing;c.last=data;
  if(soundChange)Listen.status();
  if(changed){
    artState.scrollOrigin=0;
    const output=data.service===providerName('output');
    const pin=$('pin'),moving=pin.querySelector('option[value="move"]');
    if(output||moving.disabled){
      moving.disabled=output;
      pin.value=output?'scroll':parked.playhead;
      artState.scroll=pin.value==='scroll';
      artState.pinned=pin.value!=='move';
    }
    $('linkBtn').querySelector('span').textContent=data.service;
    $('track').hidden=$('duration').hidden=!data.duration;
    controls();
  }
  if(timed&&(changed||!c.custom))liveGrid(data);
  showSource(data);
  refresh();
}
async function pollLive(job){
  if(job.cancelled)return;
  const start=performance.now();
  let delay=84;
  const abort=job.abort=new AbortController();
  const timeout=setTimeout(()=>abort.abort(),1300);
  try {
    const response=await fetch(localAddress,{
      mode:'cors',credentials:'omit',redirect:'error',referrerPolicy:'no-referrer',
      headers:{'X-AbViz-Session':job.session},signal:abort.signal
    });
    if(!response.ok)throw Error('Waiting for confirmation');
    const data=await response.json();
    const at=performance.now();
    if(job.cancelled)return;
    if(data.service!==job.expected||!Number.isFinite(data.duration)||data.duration<0||
        !Number.isFinite(data.position)||data.position<0||typeof data.title!=='string'||
        typeof data.artist!=='string'||!Number.isFinite(data.remaining)||typeof data.advancing!=='boolean')throw Error('Invalid state');
    if(data.levels){
      const r=data.levels;
      if(!Array.isArray(r.trail)||r.trail.length!==65||!r.trail.every(Number.isFinite)||
        ![r.low,r.mid,r.high,r.kick,r.snap,r.travel??0,r.velocity??0].every(Number.isFinite))throw Error('Invalid levels');
    }
    if(data.levels?.scrollTrace!=null){
      const h=data.levels.scrollTrace;
      if(!Array.isArray(h)||h.length!==450||!h.every(Number.isFinite))throw Error('Invalid ink history');
    }
    if(data.levels?.position!=null){
      const r=data.levels;
      if(!Number.isFinite(r.position)||!Number.isFinite(r.punch)||!Array.isArray(r.ridges)||
        r.ridges.length!==65||!r.ridges.every(Number.isFinite))throw Error('Invalid beat data');
    }
    if(liveAttempt===job){
      cancelPoll(liveSession);
      liveAttempt=null;liveSession=job;
      if(!parked)parkLocal();
      observerClock={};
      $('links').close();$('linkStatus').hidden=false;
      resize();
    }
    if(liveSession!==job)return;
    job.contact=at;
    // RTT is local and in milliseconds. Never project a clock farther than
    // the remaining freshness window reported by the Mac.
    updateClock(data,at,Math.min(.025,(at-start)/2000));
    delay=document.hidden?850:Math.max(7,(data.playing?(data.levels?.ridges?12:61):125)-(at-start));
  }catch(error){
    if(job.cancelled)return;
    const age=performance.now()-(job.contact||job.began);
    if(liveAttempt===job){
      delay=age<7000?350:950;
      if(age>6500)$('pairNote').textContent=job.expected===providerName('output')?'Use AbViz Flow 1.9 or later and confirm all Mac audio there. Allow this tab to connect locally.':'Open AbViz Flow on this Mac. Confirm the code and allow this site to connect locally. If your browser blocks local access, use Link music inside the Mac app.';
      if(age>90000){
        $('pairNote').textContent='No connection. Check the Mac app and choose a source to try again.';
        cancelPoll(job);liveAttempt=null;
      }
    }else if(liveSession===job){
      delay=310;
      if(age>320){$('badge').textContent='Reconnecting';$('badge').dataset.live='no'}
      if(age>5500){leaveLive();toast('Mac connection lost. Use Link music to reconnect.')}
    }
  }finally{
    clearTimeout(timeout);
    if(!job.cancelled)job.timer=setTimeout(()=>pollLive(job),delay)
  }
}
$('shift').oninput=()=>{
  const adjustment=Number($('shift').value);
  if(observerClock)visualShift=adjustment;
  else artState.fileOffset=adjustment;
  $('shiftText').textContent=(adjustment>0?'+':'')+adjustment+' ms';
  fill($('shift'));refresh();
};
$('zero').onclick=()=>{$('shift').value='0';$('shift').oninput()};
$('shift').oninput();
