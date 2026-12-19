'use strict';
// Local, bounded reads only. Never decode artwork or upload a file for lookup.
const TrackTags=(()=>{
  const clean=s=>s.split('\0')[0].replace(/[\u0000-\u001f\u007f]/g,' ').trim().slice(0,512);
  const text=(b,encoding='utf-8')=>clean(new TextDecoder(encoding).decode(b.subarray(0,4096)));
  const bytes=async(file,offset,size)=>new Uint8Array(await file.slice(offset,offset+size).arrayBuffer());
  const word=(b,i)=>String.fromCharCode(...b.subarray(i,i+4));
  const n=(b,i,base=256)=>((b[i]*base+b[i+1])*base+b[i+2])*base+b[i+3];
  async function id3(file,head){
    const version=head[3],result={};
    if(![3,4].includes(version)||head[5]&128)return result;
    const b=await bytes(file,10,Math.min(n(head,6,128),2*1024*1024));
    const size=i=>n(b,i,version===4?128:256);
    let p=head[5]&64?size(0)+(version===3?4:0):0;
    for(let count=0;count<512&&p+10<=b.length;count++){
      const key=word(b,p),length=size(p+4),start=p+10;
      if(!length||start+length>b.length)break;
      if((key==='TIT2'||key==='TPE1')&&b[p+9]===0){
        const enc=['windows-1252','utf-16le','utf-16be','utf-8'][b[start]];
        if(enc)result[key==='TIT2'?'title':'artist']=text(b.subarray(start+1,start+length),
          b[start]===1&&b[start+1]===254&&b[start+2]===255?'utf-16be':enc);
      }
      if(result.artist&&result.title)break;
      p=start+length;
    }
    return result;
  }
  // Skip media payloads by size, including movies with the index at the end.
  async function mp4(file){
    const result={};
    let budget=256;
    async function atoms(start,end,depth,parent){
      if(depth>7)return;
      while(start+8<=end&&budget-->0){
        const b=await bytes(file,start,16);
        let length=n(b,0),body=start+8;
        const key=word(b,4);
        if(length===1){length=n(b,8)*4294967296+n(b,12);body+=8}
        const next=start+length;
        if(!Number.isSafeInteger(next)||next>end||next<body)return;
        if(key==='data'&&parent&&body+8<next){
          result[parent]=text(await bytes(file,body+8,Math.min(4096,next-body-8)));
        }else if(['moov','udta','meta','ilst','©nam','©ART','aART'].includes(key)){
          const field=key==='©nam'?'title':key==='©ART'||key==='aART'?'artist':null;
          await atoms(body+(key==='meta'?4:0),next,depth+1,field);
        }
        if(result.title&&result.artist)return;
        start=next;
      }
    }
    await atoms(0,file.size,0,null);
    return result;
  }
  async function read(file){
    try{
      const header=await bytes(file,0,16);
      if(header.length>=10&&word(header,0).startsWith('ID3'))return await id3(file,header);
      if(word(header,4)==='ftyp')return await mp4(file);
    }catch{} // A missing or damaged tag must never block playback.
    return {};
  }
  return {read};
})();
