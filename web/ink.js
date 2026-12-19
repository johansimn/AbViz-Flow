'use strict';
const stocks=[
  ['Paper','#f7f6f2','#191819','#191819'],['Negative','#121312','#f4f1eb','#f7f4ee'],
  ['Blueprint','#172bad','#f5f4ee','#dee7ff'],['Oxide','#48111a','#f8d8c5','#f5b394'],
  ['Pencil','#e3e2dd','#363634','#ed4010'],['Carbon','#1b1b1a','#dddacf','#ff613b'],
  ['Linen','#f1e8d2','#253698','#192689'],['Film','#132623','#d0ecdb','#9ce1b3']
];
const Ink=(()=>{
  const {min,max,pow,sin,cos,PI,abs}=Math;
  const make=(w,h)=>Object.assign(document.createElement('canvas'),{width:w,height:h});
  const grain=make(240,240),g=grain.getContext('2d'),pixels=g.createImageData(240,240);
  let seed=390135;
  for(let i=0;i<pixels.data.length;i+=4){
    seed=(Math.imul(1664525,seed)+1013904223)>>>0;
    pixels.data[i]=pixels.data[i+1]=pixels.data[i+2]=seed>>>24;
    pixels.data[i+3]=255;
  }
  g.putImageData(pixels,0,0);
  document.documentElement.style.setProperty('--grain','url('+grain.toDataURL()+')');
  const dyes=[['#13a15f','#95ce22','#ff891d','#ff491c','#ca51bf','#3936cf','#068ff8','#059987'],
    ['#71de8e','#dbde48','#e86613','#f34827','#cb579b','#8166f3','#1c8bcc','#06ac7d']];
  const plate=make(500,180),wet=plate.getContext('2d');
  const cloud=make(500,180),wash=cloud.getContext('2d');
  const resized=make(100,36),soft=resized.getContext('2d');
  function wide(phase,trail,mini,bend,scroll){
    const p=phase*PI/4*.78,curves=[];
    if(!trail)return curves;
    for(let i=0;i<23;i++){
      const d=i/11-1,k=1.2*d+.17*sin(p*.47+5*d),r=427+21*sin(4*d+p*.36)+7*cos(13*d-p);
      const warp=bend?.(i),path=new Path2D(),n=mini?92:scroll?448:292;
      const radius=trail*(427+16*sin(4*d)+6*cos(13*d));
      for(let j=0;j<=n;j++){
        const x=2*j/n-1,e=pow(max(0,1-x*x),.65);
        if(scroll){
          const u=x*radius,q=phase*PI/4+u/78,z=1.2*d+.17*sin(q*.47+5*d);
          const a=56*sin(q+.81*z)+25*cos(1.5*q-z*.92+.9);
          const f=17*sin(2*q+1.6*z+.7*sin(.73*q));
          const px=u+19*cos(1.6*q+1.9*d)*e*min(1,trail),py=(a+f+11*d)*e+9*sin(1.09*q);
          path.lineTo(px,warp?warp(px,py):py);
          continue;
        }
        const b=x*5.5+p;
        const a=56*sin(b+.81*k)+25*cos(1.5*b-k*.92+.9);
        const f=17*sin(2*b+1.6*k+.7*sin(4*x+p*.47));
        const px=trail*(x*r+21*cos(1.6*b+1.9*d)*e),py=(a+f+11*d)*e+9*sin(6*x+p*.76);
        path.lineTo(px,warp?warp(px,py):py);
      }
      curves.push({path,width:mini?2.6:i%6===0?1.18:.60,alpha:.82-abs(d)*.19,dye:1+Math.floor(i/4)});
    }
    return curves;
  }
  function rule(c,x,y,X,Y,color,width,alpha=1){
    c.globalAlpha=alpha;c.strokeStyle=color;c.lineWidth=width;c.beginPath();c.moveTo(x,y);c.lineTo(X,Y);c.stroke();
  }
  function diffuse(c,light,strength){
    c.save();
    c.globalCompositeOperation=light?'multiply':'screen';
    const native='filter' in wash;
    for(const [radius,amt] of [[2.8,.52],[7.5,.87]]){
      wash.clearRect(0,0,500,180);
      if(native){
        wash.filter='blur('+radius+'px)';wash.drawImage(plate,0,0);wash.filter='none';
      }else{
        // A smooth area reduction keeps diffusion available in mobile WebKit.
        const w=radius<4?83:35,h=radius<4?30:13;
        soft.clearRect(0,0,100,36);soft.imageSmoothingQuality='high';
        soft.drawImage(plate,0,0,w,h);wash.drawImage(resized,0,0,w,h,0,0,500,180);
      }
      c.globalAlpha=min(1,amt*strength);c.drawImage(cloud,-500,-180,1000,360);
    }
    c.restore();
  }
  function write(c,s,x,y,sx,sy,phase,mini,opacity=1){
    const spread=s.pen===0&&s.wide&&s.pinned&&!s.video;
    const lines=spread?wide(phase,s.tail,mini,s.bend,s.scroll):abStrokes(s.pen,phase,s.tail,mini,s.bend);
    const color=s.pen<6||(s.pen>=18&&s.pen<24),tints=s.stock<2&&color&&!s.video;
    const light=[0,4,6].includes(s.stock)&&!s.video, p=phase*PI/4;
    const ink=s.video?'#fff':stocks[s.stock][2],head=s.video?'#fff':stocks[s.stock][3];
    c.save();c.translate(x,y);c.scale(sx,-sy);c.lineJoin=c.lineCap='round';
    if(s.bleed>0&&lines.length&&(!mini||color)){
      wet.setTransform(1,0,0,1,0,0);wet.clearRect(0,0,500,180);
      wet.setTransform(.5,0,0,.5,250,90);wet.lineJoin=wet.lineCap='round';
      for(const line of lines){
        wet.strokeStyle=tints&&line.dye!=null?dyes[+!light][line.dye]:ink;
        wet.globalAlpha=min(.84,line.alpha*.87);wet.lineWidth=(4.5+4.8*line.width)*Math.sqrt(s.weight);wet.stroke(line.path);
      }
      if(color&&!mini){
        rule(wet,0,-94,0,94,ink,4.4,.74);
        for(let j=0;j<11;j++){
          const q=p+j*2.01,h=85*sin(q*.84)+10*cos(q+j),r=9+39*pow(cos(j+p*1.3),4);
          rule(wet,-r,h,.36*r,h,ink,4+2*cos(q),.54);
          rule(wet,-1,h-4,1,h+4,ink,10+4*sin(q),.52);
        }
      }
      diffuse(c,light,opacity*s.bleed*(color?1:.2));
    }
    c.strokeStyle=ink;
    for(const line of lines){
      c.lineWidth=mini?Math.max(3,line.width):line.width*s.weight;
      c.globalAlpha=line.alpha*opacity*(mini?.84:1);c.stroke(line.path);
    }
    const stroke=mini?5:s.weight*1.08;
    rule(c,0,-130,0,130,head,stroke,opacity);
    const hit=s.hit||0,accent=Math.abs(hit),extent=17+12*accent;
    const v=(54*sin(p*1.3+.2)+18*sin(p*2.13))*(1-.72*accent)+66*hit;
    rule(c,0,v-extent,0,v+extent,head,stroke*(1.95+1.4*accent),opacity);
    c.restore();
  }
  function paint(c,s,at,media,output=false){
    const w=c.canvas.width,h=c.canvas.height,progress=min(1,max(0,at/(media.duration||30)));
    const u=w/960,unit=min(u,h/420),x=s.pinned?w/2:w*(.055+.89*progress);
    const y=s.video?h-97*unit:h/2, half=s.video?52*unit:min(.63*w, h*(output?.31:.406));
    const r=s.react>0?Listen.levels(at,media):null;
    const locked=s.beatLock&&Number.isFinite(r?.position);
    const rate=s.pinned&&s.scroll?160+80*s.speed:0;
    const phase=rate?(at*rate+(s.scrollOrigin||0))/(78*PI/4):(locked?r.position:(r?.travel??((at-s.anchor)*s.bpm/60)))*s.speed;
    if(r){
      const energy=Math.min(1,r.low*.62+r.mid*.56+r.high*.24),amount=s.react;
      const punch=locked?r.punch:0,accent=Math.abs(punch);
      s={...s,hit:punch*min(1.15,amount),weight:s.weight*Math.max(.5,1+amount*(-.14+.2*energy+.26*r.kick+.10*r.snap+.58*accent)),
        bleed:s.bleed*Math.max(.25,1+amount*(-.35+.43*energy+.35*r.kick+.18*r.snap+.39*accent)),
        bend:responseBend(r,amount,phase,s.pen,locked,rate)};
    }
    c.clearRect(0,0,w,h);c.save();
    if(s.video){
      c.fillStyle='#111';c.fillRect(0,0,w,h);
      if(media.videoWidth&&media.readyState>=2){
        const m=min(w/media.videoWidth,h/media.videoHeight);
        const a=m*media.videoWidth,b=m*media.videoHeight;
        c.drawImage(media,(w-a)/2,(h-b)/2,a,b);
      }
      const fade=c.createLinearGradient(0,h,0,h-245*unit);
      fade.addColorStop(0,'#000a');fade.addColorStop(1,'#0000');c.fillStyle=fade;c.fillRect(0,0,w,h);
    }else if(output){c.fillStyle=stocks[s.stock][1];c.fillRect(0,0,w,h)}
    if(!s.pinned&&s.pen<24&&progress<.334)write(c,s,x,y,-u,half/130,phase,false,max(0,1-3*progress));
    write(c,s,x,y,u,half/130,phase,false);
    if(s.ruler){
      const count=rate?Math.ceil(960*s.bpm/(60*rate)):4*s.meter,beat=(at-s.anchor)*s.bpm/60;
      const dx=rate?u*rate*60/s.bpm:w*.89/count,cy=y+half+12*unit;
      for(let i=Math.ceil(beat-count);i<=beat+count;i++){
        const z=x+(i-beat)*dx,seconds=s.anchor+i*60/s.bpm;
        if(z<.055*w||z>w*.945||seconds<0||seconds>(media.duration||30))continue;
        rule(c,z,cy,z,cy+unit*(i%s.meter?5:12),s.video?'#fff':stocks[s.stock][2],1.3*unit,i%s.meter?.42:.83);
      }
    }
    if(output&&!s.video){c.fillStyle=c.createPattern(grain,'repeat');c.globalAlpha=.045;c.fillRect(0,0,w,h)}
    c.restore();
  }
  function sample(c,pen,phase){
    const w=c.canvas.width,h=c.canvas.height,open=pen>=24||pen===0;
    write(c,{pen,stock:0,weight:1,tail:.96,bleed:.84,wide:true,pinned:true},open?w/2:w*.874,h/2,w/(open?976:550),h/320,phase,true);
  }
  return {paint,sample};
})();
