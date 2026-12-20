'use strict';
const $=id=>document.getElementById(id), media=$('audio'), stage=$('art'),ctx=stage.getContext('2d');
const artState={beatLock:true,fileOffset:0,react:1,pen:0,stock:0,weight:1.05,tail:1,speed:1,bleed:1,wide:true,scroll:true,scrollOrigin:0,pinned:true,bpm:128,anchor:0,meter:4,ruler:false,video:false};
const icons={
  play:'<path fill="currentColor" stroke="none" d="M6.8 4.4c0-1.4.94-1.94 2.1-1.19l11.6 7.53c1.12.74 1.12 1.78 0 2.52L8.9 20.79c-1.16.75-2.1.21-2.1-1.19Z"/>',
  pause:'<path stroke-width="4.6" d="M7.4 5v14m9.2-14v14"/>',
  prev:'<path fill="currentColor" stroke-width="1.7" d="M19 5 8 12l11 7ZM5 5v14"/>',
  next:'<path fill="currentColor" stroke-width="1.7" d="m5 5 11 7-11 7ZM19 5v14"/>',
  repeat:'M19 8H6a3 3 0 0 0-3 3v2m14-8 3 3-3 3M5 16h13a3 3 0 0 0 3-3v-2M7 19l-3-3 3-3',
  volume:'M11 4 5.5 9H2v6h3.5l5.5 5ZM15 8.4a5 5 0 0 1 0 7.2M18 5a9 9 0 0 1 0 14',
  muted:'M11 4 5.5 9H2v6h3.5l5.5 5ZM16 9l6 6M22 9l-6 6',
  expand:'M4 9V4h5m6 0h5v5m0 6v5h-5m-6 0H4v-5',
  shrink:'M3 8h5V3m8 0v5h5m0 8h-5v5M8 21v-5H3',
  eye:'<path d="M2 12Q12-3 22 12 12 27 2 12Z"/><circle cx="12" cy="12" r="3"/>',
  folder:'M2.5 7V5.8A1.8 1.8 0 0 1 4.3 4H9l2.3 2.5h8.5a1.7 1.7 0 0 1 1.7 1.7v9.7a2 2 0 0 1-2 2h-15a2 2 0 0 1-2-2ZM3 10h18',
  link:'M9.8 13.9a4.6 4.6 0 0 0 6.4.1l3.5-3.5A4.5 4.5 0 1 0 13.4 4L11 6.4m3.2 3.7a4.6 4.6 0 0 0-6.4-.1l-3.5 3.5A4.5 4.5 0 1 0 10.6 20l2.4-2.4',
  export:'M12 15V3M7.5 7.5 12 3l4.5 4.5M4 11v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8',
  center:'M12 3v18M3 12h6m6 0h6M5 10v4m14-4v4',
  left:'m15 5-7 7 7 7',right:'m9 5 7 7-7 7',close:'M5 5l14 14M19 5 5 19',reset:'M4 11a8 8 0 1 1 2.34 6.66M4 5v6h6'
};
function icon(title){
  const d=icons[title];return '<svg viewBox="0 0 24 24" aria-hidden="true">'+(d.startsWith('<')?d:'<path d="'+d+'"/>')+'</svg>';
}
for(const item of document.querySelectorAll('b[data-i]'))item.innerHTML=icon(item.dataset.i);
const cap=(n,min,max)=>Math.min(max,Math.max(n,min));
const mm=n=>String(n).padStart(2,'0');
function clock(time){const n=Math.floor(time*100+.0001);return mm(Math.floor(n/6000))+':'+mm(Math.floor(n/100)%60)+'.'+mm(n%100)}
let observerClock=null;
let busy=false, group=0, localURL='', frame=0, pending, msg, sourceName='Side A';
let localArtist='';
let demo=true, lastVolume=.75, fileSerial=0, activeRecording;
const settings=[['react','React',0,1.75,1],['weight','Width',.65,2.2,1.05],['tail','Trail',0,1.7,1],['speed','Motion',.25,2,1],['bleed','Bleed',0,1.7,1]];
const reduce=matchMedia('(prefers-reduced-motion: reduce)');
function toast(text){
  clearTimeout(msg);$('toast').textContent=text;$('toast').hidden=false;
  msg=setTimeout(()=>$('toast').hidden=true,3800);
}
function fill(range){
  range.style.setProperty('--fill',(range.value-range.min)/(range.max-range.min)*100+'%')
}
function fit(canvas,ratio){
  const w=Math.max(1,Math.round(canvas.clientWidth*ratio)),h=Math.max(1,Math.round(canvas.clientHeight*ratio));
  if(canvas.width!==w||canvas.height!==h){canvas.width=w;canvas.height=h}
}
const previewPacer=new PreviewPacer();
const previewKey='abviz.previewFPS';
function resetPreview(rate){
  previewPacer.reset(rate);
  $('previewRate').value=String(previewPacer.rate);
  $('previewStat').textContent='';
}
try{resetPreview(localStorage.getItem(previewKey))}catch{resetPreview(0)}
$('previewRate').onchange=()=>{
  resetPreview($('previewRate').value);
  try{localStorage.setItem(previewKey,String(previewPacer.rate))}catch{}
  refresh();
};
function paint(time=performance.now()){
  frame=0;
  const running=!document.hidden && (observerClock
    ? observerClock.advancing && performance.now()-observerClock.at<observerClock.limit*1000
    : !media.paused && !media.ended);
  if(running){
    if(!previewPacer.take(time)){refresh();return}
    const fps=previewPacer.sample(time);
    if(fps!==null)$('previewStat').textContent=fps+' fps';
  }else if(previewPacer.start!==null)resetPreview();
  if(observerClock){drawLive();return}
  const at=media.currentTime||0,len=media.duration;
  Ink.paint(ctx,artState,at,media);
  $('elapsed').textContent=clock(at);
  if(Number.isFinite(len)){
    $('duration').textContent=clock(len);
    $('seek').max=len;$('seek').value=at;$('seek').setAttribute('aria-valuetext',clock(at));fill($('seek'));
  }
  if(!media.paused&&!media.ended&&!document.hidden)refresh();
}
function refresh(){if(!frame)frame=requestAnimationFrame(paint)}
function resize(){fit(stage,Math.min(2.25,devicePixelRatio||1));refresh()}
new ResizeObserver(resize).observe($('stage'));
document.addEventListener('visibilitychange',()=>{resetPreview();if(!document.hidden)refresh()});
media.volume=lastVolume;
for(const type of ['seeked','loadedmetadata','loadeddata','play','pause','ended','timeupdate'])media.addEventListener(type,refresh);
function transport(){
  $('play').innerHTML=icon(media.paused?'play':'pause');$('play').setAttribute('aria-label',media.paused?'Play':'Pause');
}
function publishLocalTitle(){
  if(observerClock||media.paused||!navigator.mediaSession||!window.MediaMetadata)return;
  try{navigator.mediaSession.metadata=new MediaMetadata({title:sourceName,artist:localArtist||'AbViz Flow'})}catch{}
}
media.onplay=()=>{transport();publishLocalTitle()};
media.onpause=transport;
async function toggle(){
  if(busy||observerClock)return;
  if(!media.paused){media.pause();return}
  Listen.play();
  try{await media.play()}catch(e){if(e.name!=='AbortError')toast('Choose a playable local track to begin.')}
}
function seek(t){if(!observerClock&&Number.isFinite(media.duration))media.currentTime=cap(t,0,media.duration);refresh()}
function step(dir){const beat=(media.currentTime-artState.anchor)*artState.bpm/60;
  seek(artState.anchor+(dir>0?Math.floor(beat+.01)+1:Math.ceil(beat-.01)-1)*60/artState.bpm)}
$('seek').oninput=e=>seek(+e.target.value);
$('play').onclick=toggle;$('back').onclick=()=>step(-1);$('next').onclick=()=>step(1);
$('repeat').onclick=()=>{$('repeat').setAttribute('aria-pressed',String(media.loop=!media.loop))};
function loud(value){
  Listen.volume(value); $('vol').value=value;fill($('vol'));
  $('mute').innerHTML=icon(value>0?'volume':'muted');$('mute').setAttribute('aria-label',value>0?'Mute':'Unmute');
  if(value>0)lastVolume=+value;
}
$('mute').onclick=()=>loud(+$('vol').value?0:lastVolume);
$('vol').oninput=e=>loud(e.target.value);loud(.75);
let dragging=null;
function position(e){const b=stage.getBoundingClientRect(),n=(e.clientX-b.left)/b.width;
  const span=artState.scroll?960/(160+80*artState.speed):240*artState.meter/(.89*artState.bpm);
  if(artState.scroll&&dragging.moved)return dragging.origin+(dragging.x-e.clientX)/b.width*span;
  return artState.pinned?dragging.origin+(n-(dragging.moved?(dragging.x-b.left)/b.width:.5))*span:(n-.055)/.89*media.duration}
stage.onpointerdown=e=>{
  if(e.button!==0||busy||observerClock)return;
  clearTimeout(pending);dragging={x:e.clientX,origin:media.currentTime,moved:false,playing:!media.paused};
  stage.setPointerCapture(e.pointerId);
};
stage.onpointermove=e=>{
  reveal();
  if(!dragging)return;
  if(!dragging.moved&&Math.abs(e.clientX-dragging.x)<4)return;
  if(!dragging.moved){dragging.moved=true;media.pause()}
  seek(position(e));
};
stage.onpointerup=e=>{
  if(!dragging)return;
  const to=position(e);
  if(dragging.moved){if(dragging.playing)media.play().catch(()=>{})}
  else {pending=setTimeout(()=>seek(to),270)}
  dragging=null;
};
stage.onpointercancel=()=>{if(dragging?.moved&&dragging.playing)media.play().catch(()=>{});dragging=null};
stage.ondblclick=()=>{clearTimeout(pending);full()};
let wake;
function reveal(){
  if(!document.body.classList.contains('focused'))return;
  clearTimeout(wake);$('stage').classList.add('active');wake=setTimeout(()=>$('stage').classList.remove('active'),1900);
}
function focusMode(on){
  document.body.classList.toggle('focused',on);
  if(!on&&document.fullscreenElement)document.exitFullscreen().catch(()=>{});
  if(on)reveal();resize()
}
function full(){
  focusMode(true);
  document.documentElement.requestFullscreen?.().catch(()=>reveal());
}
document.onfullscreenchange=()=>focusMode(!!document.fullscreenElement);
$('expand').onclick=full;$('restore').onclick=()=>focusMode(false);$('focus').onclick=()=>focusMode(true);
$('pin').onchange=()=>{artState.pinned=$('pin').value!=='move';artState.scroll=$('pin').value==='scroll';controls();refresh()};
function controls(){
  $('wideLabel').hidden=artState.pen!==0||!artState.pinned||artState.video;
  document.querySelector('.materials').hidden=artState.video;
  document.querySelectorAll('#grid button').forEach((el,i)=>el.setAttribute('aria-pressed',String(artState.pen===abSets[group][i])));
  const stock=stocks[artState.stock];
  $('palName').textContent=stock[0];$('deck').style.setProperty('--panel',artState.video?'var(--paper)':stock[1]);
  $('deck').style.setProperty('--text',artState.video?'var(--ink)':stock[2]);
  document.querySelectorAll('#palette button').forEach((b,i)=>b.setAttribute('aria-pressed',String(i===artState.stock)));
}
let miniatures=[];
function sample(phase){
  miniatures.forEach(({canvas,pen,c},i)=>{
    fit(canvas,Math.min(2,devicePixelRatio||1));
    c.clearRect(0,0,canvas.width,canvas.height);
    Ink.sample(c,pen,phase+pen*.71);
  });
}
function collection(num){
  group=(num+abGroups.length)%abGroups.length;
  $('groups').value=group;$('grid').replaceChildren();
  miniatures=abSets[group].map(pen=>{
    const button=document.createElement('button'),canvas=document.createElement('canvas');
    button.append(canvas,document.createTextNode(abPens[pen]));button.onclick=()=>{artState.pen=pen;controls();refresh()};
    $('grid').appendChild(button);
    return {pen,canvas,c:canvas.getContext('2d')};
  });
  sample(0);controls();
}
abGroups.forEach((name,i)=>$('groups').add(new Option(name,i)));
$('before').onclick=()=>collection(group-1);$('after').onclick=()=>collection(group+1);
$('groups').onchange=e=>collection(+e.target.value);
$('beatLock').onchange=e=>{artState.beatLock=e.target.checked;refresh()};
$('wide').onchange=e=>{artState.wide=e.target.checked;refresh()};
new ResizeObserver(()=>{if(!$('lines').hidden)sample(0)}).observe($('grid'));
let gridVisible=true;
new IntersectionObserver(items=>{gridVisible=items[0].isIntersecting}).observe($('grid'));
setInterval(()=>{if(gridVisible&&!document.hidden&&!busy&&media.paused&&!observerClock?.advancing&&!reduce.matches)sample(performance.now()*.00092)},100);
stocks.forEach(([name,paper,ink,accent],i)=>{
  const button=document.createElement('button');button.style.background=paper;button.style.setProperty('--dot',accent);
  button.title=name;button.setAttribute('aria-label',name);button.onclick=()=>{artState.stock=i;controls();refresh()};
  $('palette').appendChild(button)
});
for(const [key,name,low,high,value] of settings){
  const row=document.createElement('label');row.className='setting';row.append(name);
  const range=Object.assign(document.createElement('input'),{type:'range',id:key,min:low,max:high,step:'.01',value});
  range.setAttribute('aria-label',name);const readout=document.createElement('output');
  range.oninput=()=>{
    if(key==='speed'&&artState.scroll){
      const t=observerClock?Math.max(0,livePosition()+visualShift/1000):media.currentTime||0;
      artState.scrollOrigin+=80*(artState.speed-Number(range.value))*t;
    }
    fill(range);artState[key]=+range.value;if(key==='react'){$('beatLock').disabled=artState.react===0;Listen.status();if(observerClock?.last)showSource(observerClock.last)}readout.textContent=Number(range.value).toFixed(2)+'×';refresh()};
  if(key==='react')range.title='The song shapes the lines and their speed. Set to zero for steady motion.';
  if(key==='speed')range.title='Scale the pen speed without changing playback.';
  row.append(range,readout);$('settings').append(row);range.oninput();
}
$('reset').onclick=()=>{
  for(const [key,,,,value] of settings){$(key).value=value;$(key).oninput()}
  artState.beatLock=true;$('beatLock').checked=true;artState.stock=0;artState.wide=true;$('wide').checked=true;controls();refresh();
};
function tab(lines){
  $('lineTab').setAttribute('aria-selected',String(lines));$('timingTab').setAttribute('aria-selected',String(!lines));
  $('lines').hidden=!lines;$('timing').hidden=lines;document.querySelector('aside').scrollTop=0;
}
$('lineTab').onclick=()=>tab(true);$('tempoBtn').onclick=$('timingTab').onclick=()=>{tab(false);if(innerWidth<=900)document.querySelector('aside').scrollIntoView({behavior:reduce.matches?'instant':'smooth'})};
let taps=[],estimatedGrid=null,gridEdited=false;
function tempo(bpm){
  if(!observerClock)gridEdited=true;
  if(observerClock){observerClock.custom=true;Listen.status()}
  artState.bpm=cap(Math.round(bpm*10)/10,20,400);$('tempoBtn').textContent=artState.bpm+' BPM';$('bpm').value=artState.bpm;refresh()
}
$('bpm').onchange=e=>tempo(+e.target.value||artState.bpm);
$('half').onclick=()=>tempo(artState.bpm/2);$('double').onclick=()=>tempo(artState.bpm*2);
$('tap').onclick=()=>{
  const locked=observerClock?.advancing;
  const t=locked?livePosition()*1000:performance.now();
  if(t-taps.at(-1)>3100||t<taps.at(-1))taps=[];
  if(t-taps.at(-1)<120)return;
  taps.push(t);if(taps.length>9)taps.shift();
  if(taps.length>1){
    tempo((taps.length-1)*60000/(t-taps[0]));
    if(locked){
      const period=60/artState.bpm;
      const beat=t/1000;
      anchor(taps.length===2?taps[0]/1000:beat-Math.round((beat-artState.anchor)/period)*period);
    }
  }
  $('timingStatus').textContent=taps.length<2?'Tap again on the next beat.':'Using the last '+taps.length+' taps. Pause for three seconds to start over.';
};
$('meter').onchange=e=>{artState.meter=+e.target.value;refresh()};
$('ruler').onchange=e=>{artState.ruler=e.target.checked;refresh()};
function anchor(pos){if(!observerClock)gridEdited=true;if(observerClock){observerClock.custom=true;Listen.status()}artState.anchor=cap(pos,0,observerClock?(observerClock.duration||observerClock.position):(media.duration||0));$('offset').textContent=artState.anchor.toFixed(3)+' s';refresh()}
$('minus').onclick=()=>anchor(artState.anchor-.01);$('plus').onclick=()=>anchor(artState.anchor+.01);
$('align').onclick=()=>anchor(observerClock?livePosition():media.currentTime);
function acceptGrid(value){
  if(demo)return;
  estimatedGrid=value;
  if(!observerClock&&!gridEdited)resetGrid();
}
function resetGrid(){
  if(observerClock){liveGrid(observerClock.last);return}
  taps=[];tempo(demo?128:estimatedGrid?.bpm||120);anchor(estimatedGrid?.origin||0);
  gridEdited=false;artState.meter=4;$('meter').value='4';
  if(!demo&&!estimatedGrid)$('tempoBtn').textContent='Tap BPM';
  $('timingStatus').textContent=demo?'The demo plays at 128 BPM. Tap along to change the grid.':
    estimatedGrid?'Estimated from this track. Tap along to adjust the ruler. The pen follows the sound.':
    'Tap to set the ruler or enter a tempo. The pen follows the sound independently.';
}
$('gridReset').onclick=resetGrid;
function loadFile(file){
  if(busy)return;
  const serial=++fileSerial;
  clearTimeout(pending);
  const candidate=document.createElement('video'),url=file?URL.createObjectURL(file):'side-a.mp3';
  candidate.preload='metadata';candidate.playsInline=true;
  candidate.onerror=()=>{if(file)URL.revokeObjectURL(url);if(serial===fileSerial)toast('This browser can’t play that file. Try an MP3, WAV or MP4.')};
  candidate.onloadedmetadata=()=>{
    if(serial!==fileSerial||!Number.isFinite(candidate.duration)||candidate.duration<=0){candidate.onerror();return}
    if(observerClock)leaveLive();media.pause();if(localURL)URL.revokeObjectURL(localURL);
    localURL=file?url:'';demo=!file;artState.scrollOrigin=0;artState.video=!!candidate.videoWidth;
    localArtist='';
    sourceName=file?(file.name.replace(/\.[^.]+$/,'')||file.name):'Side A';
    $('name').textContent=sourceName;$('name').title=sourceName;
    $('format').textContent=file?(file.name.split('.').pop().toUpperCase().slice(0,7)||'Local'):'Demo track';
    $('format').title='';
    $('demo').hidden=demo;media.src=url;media.load();
    if(file)TrackTags.read(file).then(tags=>{
      if(serial!==fileSerial||observerClock||localURL!==url)return;
      if(tags.title){
        sourceName=tags.title;
        $('name').title=$('name').textContent=sourceName;
      }
      if(tags.artist){
        localArtist=tags.artist;
        $('format').title=$('format').textContent=localArtist;
      }
      publishLocalTitle();
    });
    estimatedGrid=null;
    Listen.load(file,candidate.duration,artState.video);
    resetGrid();controls();resize();
  };
  candidate.src=url;
}
$('load').onclick=()=>$('files').click();$('files').onchange=e=>{if(e.target.files.length)loadFile(e.target.files[0]);e.target.value=''};
$('demo').onclick=()=>loadFile(null);
function catalog(raw){
  if(!raw)return '';
  const uri=raw.match(/^spotify:(track|playlist|album):([A-Za-z0-9]{22})$/);
  if(uri)return 'https://open.spotify.com/'+uri[1]+'/'+uri[2];
  try{
    const u=new URL(raw.startsWith('https://')?raw:'https://'+raw);
    if(u.username||u.password||u.port||u.protocol!=='https:')return null;
    if(u.host==='open.spotify.com'&&/^\/(?:intl-[a-zA-Z-]{2,9}\/)?(?:embed\/)?(track|album|playlist)\/[\da-zA-Z]{22}\/?$/.test(u.pathname))return u.origin+u.pathname;
    if(u.host==='music.apple.com'&&/^\/(?:[a-zA-Z]{2}\/)?(?:(?:song|album)\/(?:[^/]+\/)?\d{1,20}|playlist\/(?:[^/]+\/)?pl\.[\w.-]{2,120})\/?$/.test(u.pathname)){
      const id=u.searchParams.get('i');if(id&&(!/^\d{1,20}$/.test(id)||!u.pathname.includes('/album/')))return null;
      return u.origin+u.pathname+(id?'?i='+id:'')
    }
  }catch(_){}
  return null;
}
document.ondragover=e=>{e.preventDefault();if(!busy&&!document.querySelector('dialog[open]'))$('drop').hidden=false};
document.ondragleave=e=>{if(e.relatedTarget===null)$('drop').hidden=true};
document.ondrop=e=>{
  e.preventDefault();$('drop').hidden=true;if(busy||document.querySelector('dialog[open]'))return;
  if(e.dataTransfer.files.length)loadFile(e.dataTransfer.files[0]);else openLinks(e.dataTransfer.getData('text/plain'));
};
document.onkeydown=e=>{
  if(e.ctrlKey||e.altKey||e.metaKey||busy||document.querySelector('dialog[open]')||e.target.matches('input,select,textarea'))return;
  const key=e.key.toLowerCase();if(observerClock&&!['f','escape'].includes(key))return;
  if(key===' '&&(!e.target.matches('button')||!e.target.matches(':focus-visible'))){e.preventDefault();toggle()}
  if(key==='arrowleft'||key==='arrowright'){e.preventDefault();step(key==='arrowright'?1:-1)}
  if(key==='r')seek(0);if(key==='l')$('repeat').click();if(key==='m')$('mute').click();
  if(key==='f'||key==='escape')focusMode(key==='f'&&!document.body.classList.contains('focused'));
};
collection(0);resize();
function outputFrame(){
  const canvas=document.createElement('canvas');
  const [w,h]={'16:9':[1920,1080],'9:16':[1080,1920],'1:1':[1080,1080],'4:5':[1080,1350]}[$('ratio').value];
  canvas.width=w;canvas.height=h;return canvas.getContext('2d');
}
function saveFile(blob,suffix){
  const link=document.createElement('a');
  link.href=URL.createObjectURL(blob);link.download=sourceName.slice(0,70).replace(/[/\\:*?"<>|]/g,'_')+' - '+abPens[artState.pen]+'.'+suffix;
  document.body.appendChild(link);link.click();link.remove();
  setTimeout(()=>URL.revokeObjectURL(link.href),90000);
}
const mime=window.MediaRecorder&&HTMLCanvasElement.prototype.captureStream&&(window.AudioContext||window.webkitAudioContext)
  ?['video/mp4;codecs=avc1.42E028,mp4a.40.2','video/mp4','video/webm;codecs=vp9,opus','video/webm;codecs=vp8,opus'].find(t=>MediaRecorder.isTypeSupported(t)):null;
const promptText=$('saveDescription').textContent;
$('exportBtn').onclick=()=>{
  if(observerClock)return;
  if(!isFinite(media.duration)||media.readyState<2){toast('Wait for a playable file before exporting.');return}
  media.pause();
  $('saveDescription').textContent=mime?promptText:'This browser supports still frames. For video, open the file in AbViz Flow on Mac.';
  $('movie').disabled=!mime;$('fps').disabled=!mime;
  if(mime)$('movie').textContent=mime.includes('mp4')?'Save MP4':'Save WebM';
  $('saving').showModal();
};
$('still').onclick=()=>{
  const c=outputFrame();Ink.paint(c,artState,media.currentTime,media,true);
  c.canvas.toBlob(blob=>{if(blob)saveFile(blob,'png');else toast('Couldn’t save this frame.')},'image/png');$('saving').close()
};
$('saving').oncancel=e=>{if(busy){e.preventDefault();activeRecording?.()}};
$('stop').onclick=()=>activeRecording?.();
$('movie').onclick=async()=>{
  if(busy||!mime)return;
  busy=true;
  const source=document.createElement('video'),c=outputFrame(),chunks=[],fps=+$('fps').value;
  const progress=$('rendering').querySelector('progress');
  let sound,stream,recorder,request,stopped=false,timeout;
  $('closeSave').disabled=true;$('exportSetup').hidden=true;$('rendering').hidden=false;progress.value=0;
  $('saveDescription').textContent='Rendering in real time. Keep this tab visible.';
  const done=(message,keep=false)=>{
    if(stopped)return;
    stopped=true;clearTimeout(timeout);cancelAnimationFrame(request);
    if(recorder?.state==='recording')recorder.stop();
    source.pause();source.removeAttribute('src');source.load();
    stream?.getTracks().forEach(t=>t.stop());sound?.close().catch(()=>{});
    busy=false;activeRecording=null;
    $('closeSave').disabled=false;$('exportSetup').hidden=false;$('rendering').hidden=true;
    if(keep&&chunks.length){
      saveFile(new Blob(chunks,{type:mime}),mime.includes('mp4')?'mp4':'webm');$('saving').close();toast('Video rendered.');
    }else $('saveDescription').textContent=message;
  };
  activeRecording=()=>done('Export canceled. You can change the settings and try again.');
  const fail=()=>done('This browser couldn’t render the file. Try a still frame or export from the Mac app.');
  try{
    source.preload='auto';source.playsInline=true;
    sound=new (window.AudioContext||window.webkitAudioContext)();
    const ready=sound.resume();
    const output=sound.createMediaStreamDestination();
    Listen.exportGraph(source,sound,output);
    // No argument captures every canvas update. An explicit zero would stop automatic capture.
    stream=fps ? c.canvas.captureStream(fps) : c.canvas.captureStream();
    stream.addTrack(output.stream.getAudioTracks()[0]);
    recorder=new MediaRecorder(stream,{mimeType:mime,videoBitsPerSecond:fps ? Math.round(cap(c.canvas.width*c.canvas.height*fps*.28,14000000,90000000)) : 90000000,audioBitsPerSecond:256000});
    recorder.ondataavailable=e=>{if(e.data.size)chunks.push(e.data)};
    recorder.onstop=()=>done('No video was captured. Try a different browser.',true);
    recorder.onerror=fail;source.onerror=fail;
    const draw=()=>{
      if(stopped)return;
      Ink.paint(c,artState,source.currentTime,source,true);
      progress.value=source.currentTime/(source.duration||1);request=requestAnimationFrame(draw);
    };
    source.onended=()=>{if(recorder.state==='recording')recorder.stop()};
    source.onloadeddata=async()=>{
      try{
        await ready;
        if(stopped)return;
        clearTimeout(timeout);
        draw();recorder.start(500);await source.play();
      }catch(e){fail()}
    };
    timeout=setTimeout(fail,16000);source.src=media.currentSrc||media.src;source.load();
  }catch(e){fail()}
};

Listen.load(null,30);
