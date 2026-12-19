'use strict';
// The same 5 ms pulse tracker runs on live analyser samples and in the
// offline worker. Its integral is a distance, separate from the playhead.
function cadence(){
  const votes=new Float64Array(177);
  let ticks=0,previous=-2000,was=0,accent=0,period=100,travel=0,velocity=0;
  return {
    get travel(){return travel},
    get velocity(){return velocity},
    get bpm(){return 12000/period},
    step(low,mid,high,k,s){
      const hit=Math.max(k,s*.62),dt=ticks-previous;
      if(dt>=19&&hit>.15&&hit-was>.052){
        if(dt>540){period=100;votes.fill(0)}
        if(dt<=350){
          let best=0,next=period;
          const decay=Math.exp(-dt/485);
          for(let p=60;p<=176;p++){
            const pad=2.6+.029*p,match=n=>Math.max(0,1-Math.abs(n-dt)/pad);
            const score=match(p)+.56*match(p*.5)+.23*match(p/3)+.31*match(p*2)+.20*match(p*.75);
            votes[p]=votes[p]*decay+score*(.40+hit);
            const affinity=1+.12*Math.max(0,1-Math.abs(period-p)/14);
            if(votes[p]*affinity>best){best=votes[p]*affinity;next=p}
          }
          if(best>.34)period+=(next-period)*Math.min(.56,.30+.1*best);
        }
        previous=ticks;
      }
      was=hit;ticks++;
      const body=Math.min(1,.72*low+.66*mid+.32*high);
      const gate=Math.min(1,Math.max(0,(body-.005)*8));
      const lift=Math.min(1.55,1.32*k+.69*s);
      accent+=(lift-accent)*(lift>accent?.47:.119);
      const target=Math.min(5.9,(200/period)*(.19*gate+.77*body+accent));
      velocity+=(target-velocity)*(target>velocity?.28:.092);
      if(velocity<.001)velocity=0;
      travel+=velocity/200;
      return travel;
    }
  };
}

// One gesture per detected attack. Separate low and bright rises allow
// backbeats over a ringing bass. A sustained tone never clocks a new hit.
function hitTracker(){
  let age=1000,number=0,lastK=0,lastS=0,background=0,start=0,duration=38,position=0,punch=0;
  return {
    get position(){return position},
    get punch(){return punch},
    step(k,s){
      const rise=Math.max(k-lastK,(s-lastS)*.83),level=Math.max(k,s*.83);
      const tight=age<16,threshold=tight?Math.max(.18,background*6.4):Math.max(.055,background*3.8);
      const attack=age>=10&&rise>threshold&&level>(tight?.27:.115);
      background+=.043*(Math.max(0,rise)-background);lastK=k;lastS=s;
      if(attack){
        start=position;duration=Math.min(58,Math.max(14,age*.68));
        number++;age=0;punch=(number%2?1:-1)*Math.min(1,.19+.88*level);
      }else if(age<3)punch=Math.sign(punch)*Math.max(Math.abs(punch),Math.min(1,.19+.88*level));
      else{punch*=.912;if(Math.abs(punch)<.001)punch=0}
      const u=Math.min(1,age/duration);
      position=start+(number-start)*(1-Math.pow(1-u,2.35));age++;
      return attack;
    }
  };
}
