'use strict';
// Only skip paint calls. The media time and live transport always own position.
class PreviewPacer {
  constructor(rate){this.reset(rate)}
  reset(rate=this.rate){
    this.rate=[120,60,30].includes(Number(rate))?Number(rate):0;
    this.next=null;
    this.start=null;
    this.frames=0;
  }
  take(now){
    if(!this.rate)return true;
    const step=1000/this.rate;
    if(this.next===null || now-this.next>=step || this.next-now>step+1){
      this.next=now+step;
      return true;
    }
    // Preserve the fractional remainder across uneven refresh intervals.
    if(now+.2<this.next)return false;
    this.next+=step;
    return true;
  }
  sample(now){
    const elapsed=now-this.start;
    if(this.start===null || elapsed<0 || elapsed>2000){
      this.start=now;
      this.frames=0;
      return null;
    }
    this.frames++;
    if(elapsed<1000)return null;
    const fps=Math.round(1000*this.frames/elapsed);
    this.start=now;
    this.frames=0;
    return fps;
  }
}
