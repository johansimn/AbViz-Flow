const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs');
const tags=vm.runInNewContext(fs.readFileSync(__dirname+'/../web/titles.js','utf8')+'\nTrackTags',{TextDecoder,Uint8Array});
const length=n=>{const b=Buffer.alloc(4);b.writeUInt32BE(n);return b};
const frame=(key,value)=>Buffer.concat([Buffer.from(key),length(Buffer.byteLength(value)+1),Buffer.from([0,0,3]),Buffer.from(value)]);
const atom=(key,...items)=>{const data=Buffer.concat(items);return Buffer.concat([length(data.length+8),Buffer.from(key,'latin1'),data])};
(async()=>{
  const data=Buffer.concat([frame('TIT2','Night Drive'),frame('TPE1','Stüdio')]);
  const file=new Blob([Buffer.from('ID3'),Buffer.from([4,0,0]),length(data.length),data]);
  const tags1=await tags.read(file);
  assert.equal(tags1.title,'Night Drive');
  assert.equal(tags1.artist,'Stüdio');
  const tag=(name,s)=>atom(name,atom('data',Buffer.alloc(8),Buffer.from(s)));
  const mov=new Blob([atom('ftyp'),atom('mdat',Buffer.alloc(10000)),atom('moov',atom('udta',atom('meta',Buffer.alloc(4),atom('ilst',tag('©nam','Side A'),tag('©ART','Studio')))))]);
  const tags2=await tags.read(mov);
  assert.equal(tags2.title,'Side A');assert.equal(tags2.artist,'Studio');
  assert.equal((await tags.read(new Blob([Buffer.from('ID3')]))).title,undefined);
  assert.equal((await tags.read(new Blob([atom('ftyp'),length(0),Buffer.from('moov')]))).title,undefined);
  console.log('PASS local MP3, MP4 tags, Unicode and truncated files');
})().catch(error=>{console.error(error);process.exitCode=1});
