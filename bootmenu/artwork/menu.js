/* SPDX-License-Identifier: Apache-2.0
   Pure 1280 x 800 logical coordinates. Compiled into data for the native renderer.
   Only the preview exposes touch targets. */
const BOOT = { x: 310, w: 660, y: 286, h: 112, pitch: 136 };
function hex(g,x,y,r,ink,edge,width=1) {
  g.beginPath();
  for(let i=0;i<6;i++) {
    const a=i*Math.PI/3;
    g.lineTo(x+Math.sin(a)*r,y-Math.cos(a)*r);
  }
  g.closePath();
  g.fillStyle=ink; g.fill();
  if(edge){g.lineWidth=width;g.strokeStyle=edge;g.stroke();}
}
function wordmark(g,x,y,scale) {
  // Geometric letterforms drawn for this boot screen. No font needed for BasaltOS.
  g.save();g.translate(x,y);g.scale(scale,scale);
  const a="M0 13H24Q35 13 35 24V48H10Q0 48 0 37Q0 26 10 26H26V25Q26 21 22 21H0ZM12 34Q8 34 8 37Q8 40 12 40H26V34Z";
  const s="M34 13V21H12Q8 21 8 24Q8 27 12 27H24Q35 27 35 37Q35 48 24 48H0V40H23Q27 40 27 37Q27 34 23 34H11Q0 34 0 24Q0 13 11 13Z";
  const paths=[
    [0,"M0 0H29Q44 0 44 14Q44 21 38 24Q45 26 45 34Q45 48 30 48H0ZM10 9V20H28Q34 20 34 14.5Q34 9 28 9ZM10 28V39H29Q35 39 35 33.5Q35 28 29 28Z"],
    [49,a],[89,s],[128,a],[168,"M0 0H9V48H0Z"],
    [183,"M0 0H9V13H28V21H9V35Q9 40 14 40H28V48H12Q0 48 0 36Z"],
    [216,"M16 0H32Q48 0 48 16V32Q48 48 32 48H16Q0 48 0 32V16Q0 0 16 0ZM17 9Q10 9 10 16V32Q10 39 17 39H31Q38 39 38 32V16Q38 9 31 9Z"],
    [269,"M42 0V9H15Q10 9 10 14.5Q10 20 16 20H29Q44 20 44 34Q44 48 29 48H1V39H28Q34 39 34 33.5Q34 28 28 28H15Q0 28 0 14Q0 0 15 0Z"]
  ];
  g.fillStyle='#f8fbff';
  for(const [dx,d] of paths){g.save();g.translate(dx,0);g.fill(new Path2D(d),'evenodd');g.restore();}
  g.restore();
}
function bootMark(g,x,y,r,background=false) {
  g.save();g.translate(x,y);g.scale(r/24,r/24);
  const color=(top,bot)=>{let l=g.createLinearGradient(0,-46,0,45);l.addColorStop(0,top);l.addColorStop(1,bot);return l;};
  let ed=background?'#0c212a':'#137999';
  hex(g,0,-23,24,background?color('#031720','#000405'):color('#29e3f7','#00a0d4'),background?'#132c38':'#71ecff',background?.14:.6);
  hex(g,-22.4,15.8,24,color(background?'#02101a':'#0a6e84',background?'#000305':'#052f43'),ed,background?.14:.65);
  hex(g,22.4,15.8,24,background?'#000205':'#010f18',ed,background?.14:.65);
  g.restore();
}
function windowsMark(g,x,y,w,mono=false) {
  const bg=g.createLinearGradient(0,y,0,y+w);
  bg.addColorStop(0,'#1ad8fa');bg.addColorStop(1,'#00a7ed');
  g.fillStyle=mono?'#dadbdd':bg;
  for(let i=0;i<4;i++)g.fillRect(x+(i%2)*w*.525,y+(i>>1)*w*.525,w*.475,w*.475);
}
function bootFrame(g,chosen=0,remaining=0) {
  g.save();g.fillStyle='#000';g.fillRect(0,0,1280,800);
  bootMark(g,640,386,122,true);
  const {x,w,h,pitch}=BOOT,y=BOOT.y+chosen*pitch;
  g.save();
  let v=g.createLinearGradient(0,y,0,y+h);
  for(let [k,c] of [[0,'#1acde9'],[.04,'#0084a8'],[.16,'#005d79'],[.48,'#02344a'],[.65,'#02364a'],[.9,'#005973'],[.98,'#059ebc'],[1,'#20daf9']])v.addColorStop(k,c);
  g.shadowColor='#0199cb';g.shadowBlur=34;g.fillStyle=v;g.fillRect(x,y,w,h);
  g.shadowBlur=0;
  let u=g.createLinearGradient(x,0,x+w,0);
  for(let k of [0,.013,.055,.945,.987,1])u.addColorStop(k,k===0||k===1?'#48eaffaa':k<.04||k>.96?'#00c7f640':'#00c7f600');
  g.fillStyle=u;g.fillRect(x,y,w,h);g.lineWidth=1.35;g.strokeStyle='#30e0fc';g.strokeRect(x+.7,y+.7,w-1.4,h-1.4);g.restore();
  bootMark(g,425,BOOT.y+59,24);
  wordmark(g,523,BOOT.y+32,1);
  windowsMark(g,384,BOOT.y+pitch+15,82);
  g.font='400 64px BasaltUI, sans-serif';g.fillStyle='#fbfcfe';g.textAlign='left';g.textBaseline='alphabetic';
  g.fillText('Windows 11',523,BOOT.y+pitch+79,355);
  // Visible in both states. The countdown and selection remain independent.
  g.textAlign='center';g.fillStyle='#a5b3bc';g.font='400 20px BasaltUI, sans-serif';
  g.fillText('Lautstärke zum Auswählen    ·    Ein/Aus zum Starten',640,665,615);
  if(remaining>0) {
    g.fillStyle='#09516a';g.fillRect(x,y+h-4,w,4);
    g.fillStyle='#b8faff';g.fillRect(x,y+h-4,Math.round(w*Math.min(remaining,1)),4);
  }
  g.restore();
}
