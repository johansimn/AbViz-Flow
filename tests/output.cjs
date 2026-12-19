'use strict';
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const load=name=>fs.readFileSync(__dirname+'/../web/'+name,'utf8');
const elements=new Map();
function $(key){
  if(!elements.has(key)) elements.set(key,{
    value:'',style:{setProperty(){}},dataset:{},hidden:false,
    querySelector:selector=>$(key+selector),setAttribute(){},removeAttribute(){},hasAttribute(){return true}
  });
  return elements.get(key);
}
const env=vm.createContext({$,URL,URLSearchParams,performance,crypto:require('node:crypto').webcrypto,
  document:{getElementById:()=>null,body:{classList:{remove(){}}}},artState:{react:1},observerClock:{},
  catalog:()=>null,fill(){},refresh(){},controls(){},resize(){},anchor(){},tempo(){},taps:[],transport(){},
  cap:(x,a,b)=>Math.max(a,Math.min(x,b)),clearTimeout,gridEdited:false,demo:true,estimatedGrid:null});
const run=code=>vm.runInContext(code,env);
run(load('listen.js'));
run(load('live.js'));
run('chooseAgain()');
const href=new URL($('liveOutput').href);
assert.equal(href.protocol,'abviz-flow:');
assert.equal(href.hostname,'follow');
assert.equal(href.searchParams.get('service'),'output');
assert.ok(href.searchParams.get('session'));
assert.equal(href.searchParams.has('url'),false);
for(const [id,key] of [['liveSpotify','spotify'],['liveApple','apple']]){
  assert.equal(new URL($(id).href).searchParams.get('service'),key);
}
assert.equal(run('liveAttempt'),null);
assert.equal(run('liveSession'),null);
env.data={title:'Mac audio',artist:'All apps',service:'All Mac audio',position:60.02,remaining:.32,
  duration:0,track:1,advancing:true,playing:true,status:'Live',input:'No signal'};
run("parked={playhead:'move'};updateClock(data,performance.now(),0)");
assert.equal($('pin').value,'scroll');
assert.equal($('track').hidden,true);
assert.equal($('duration').hidden,true);
assert.equal($('badge').textContent,'No signal');
assert.equal(run("observerClock.custom=true;Listen.levels(60.02,{})"),null);
env.data={...env.data,position:60.12,input:'Audio live',levels:{low:.9,mid:.6,high:.4,kick:.9,snap:.2,punch:.75}};
run('updateClock(data,performance.now(),0)');
assert.equal($('badge').textContent,'Audio live');
assert.equal(run('Listen.levels(60.12,{}).punch'),.75);
const previousHistory=env.observerClock.history;
env.data={...env.data,title:'New song',artist:'New artist',position:60.21};
run("updateClock(data,performance.now(),0)");
assert.equal($('name').textContent,'New song');
assert.equal($('format').textContent,'New artist');
assert.equal(env.observerClock.history,previousHistory);
assert.equal(env.observerClock.custom,true);
console.log('PASS paired Mac title and artist refresh without a clock or history reset');
assert.equal(run("sourceState({...data,input:'Audio unavailable',levels:null},1,true)[0]"),'Audio unavailable');
assert.equal(run("sourceState(data,0,false)[0]"),'React off');
assert.equal(run("sourceState({...data,service:'Spotify',input:'Clock only',levels:null},1,false)[0]"),'Clock only');
run('leaveLive()');
assert.equal($('pin').value,'move');
assert.equal(env.observerClock,null);
console.log('PASS separate pairing links, live output, silent input, level changes and return to local playback');
