// Second Look trailer: one scene driven by a global time t (seconds).
// window.render(t) paints the frame for time t and resolves when images are decoded.
// Query: ?layout=h|v  &work=/abs/path/to/work (holds clips/<name>/0001.jpg ...)
(() => {
const q = new URLSearchParams(location.search);
const V = q.get('layout') === 'v';
const WORK = q.get('work') || '';
const W = V ? 1080 : 1920, H = V ? 1920 : 1080;
const SHOTS = '../../demo/shots/';
const FPS = 30;

// ---------- palette ----------
const C = { ink:'#12203F', bg:'#EEF3FF', use:'#16A36B', give:'#3B6BFF', toss:'#F59E0B',
  useD:'#0E7C52', giveD:'#2748C9', tossD:'#A85A00',
  useT:'#D6F2E4', giveT:'#DCE4FF', tossT:'#FDEBC2' };

// ---------- timeline (seconds) ----------
const T = { hook:[0,4.2], cap:[4.2,9.0], use:[9.0,14.5], give:[14.5,20.0], toss:[20.0,26.0],
  imp:[26.0,29.5], priv:[29.5,33.5], end:[33.5,40.0] };
const DUR = 40.0;

// ---------- layout ----------
const L = V ? {
  phone:{cx:670,cy:1228,s:1.32},
  trio:{cx:540,cy:1290,s:1.04, sideS:.86, lx:120, rx:960},
  hookHead:{x:90,y:140,w:900,fs:108}, hookCard:{x:90,y:500,w:900,h:1130},
  cap:{x:80,y:150,w:920,fs:104}, capSub:{x:80,y:420,w:900,fs:46},
  pills:{x:80,y:88},
  head:{x:80,y:166,w:920,fs:128}, sub:{x:80,y:326,w:900,fs:44},
  photo:{x:26,y:1390,w:318,h:420,rot:-5},
  end:{icon:260,iconY:420,titleY:760,titleFs:138,tagY:960,tagFs:88,tagW:900,builtY:1330,builtFs:38,builtW:900,credY:1700,credFs:22,credW:940}
} : {
  phone:{cx:1380,cy:540,s:1.03},
  trio:{cx:1380,cy:540,s:1.0, sideS:.8, lx:1075, rx:1700},
  hookHead:{x:120,y:250,w:680,fs:140}, hookCard:{x:800,y:140,w:1000,h:800},
  cap:{x:130,y:330,w:800,fs:104}, capSub:{x:130,y:560,w:760,fs:46},
  pills:{x:130,y:96},
  head:{x:130,y:176,w:980,fs:150}, sub:{x:130,y:372,w:700,fs:50},
  photo:{x:130,y:620,w:700,h:380,rot:0},
  end:{icon:230,iconY:165,titleY:445,titleFs:150,tagY:645,tagFs:68,tagW:1500,builtY:815,builtFs:40,builtW:1500,credY:965,credFs:21,credW:1700}
};

// ---------- easing ----------
const clamp = (x,a=0,b=1) => Math.min(b,Math.max(a,x));
const ramp = (t,a,b) => clamp((t-a)/(b-a));
const eio = x => x<.5 ? 4*x*x*x : 1-Math.pow(-2*x+2,3)/2;      // cubic in-out
const eout = x => 1-Math.pow(1-x,3);
const esine = x => -(Math.cos(Math.PI*x)-1)/2;                   // gentle, no overshoot
const lerp = (a,b,x) => a+(b-a)*x;

// ---------- dom helpers ----------
const stage = document.getElementById('stage');
stage.style.width = W+'px'; stage.style.height = H+'px';
function el(tag, cls, parent=stage, css={}) {
  const e = document.createElement(tag); if (cls) e.className = cls;
  Object.assign(e.style, css); parent.appendChild(e); return e;
}
const UNITLESS = new Set(['lineHeight','opacity','fontWeight','zIndex']);
const px = o => { const r={}; for (const k in o) r[k]=(typeof o[k]==='number'&&!UNITLESS.has(k))?o[k]+'px':o[k]; return r; };

// ---------- background washes ----------
const washes = [
  {t:T.use[0],  color:C.useT,  dur:1.1, ease:eio},
  {t:T.give[0], color:C.giveT, dur:1.1, ease:eio},
  {t:T.toss[0], color:C.tossT, dur:1.6, ease:esine},   // calmer
  {t:T.imp[0],  color:C.bg,    dur:1.1, ease:eio},
  {t:T.end[0]-0.2, color:'#F8FAFF', dur:1.0, ease:eio},
].map(w => { w.el = el('div','wash',stage,{background:w.color,clipPath:'circle(0px at 0 0)'}); return w; });

// ---------- hook ----------
const hookPhotos = [
  {src:'photos/strawberries.jpg', pos:[.5,.45]},
  {src:'photos/paint-can.jpg',    pos:[.55,.5]},
  {src:'photos/led-bulb.jpg',     pos:[.5,.40]},
  {src:'photos/old-phone.jpg',    pos:[.5,.55]},
  {src:'photos/chair-road.jpg',   pos:[.5,.62]},
  {src:'photos/batteries.jpg',    pos:[.5,.5]},
];
const hookHead = el('div','t',stage,px({left:L.hookHead.x,top:L.hookHead.y,width:L.hookHead.w,fontSize:L.hookHead.fs}));
hookHead.textContent = 'What do\nyou do\nwith it?'; if (V) hookHead.textContent = 'What do you do\nwith it?';
const hookCard = el('div','card',stage,px({left:L.hookCard.x,top:L.hookCard.y,width:L.hookCard.w,height:L.hookCard.h}));
const hookImgs = hookPhotos.map(p => { const i = el('img','',hookCard); i.src = p.src; return i; });
// camera brackets that snap onto each photo
const BR_INSET = 34, BR_LEG = 96;
const hookBr = el('div','brk',stage,px({left:L.hookCard.x,top:L.hookCard.y,width:L.hookCard.w,height:L.hookCard.h}));
hookBr.innerHTML = bracketsSVG(L.hookCard.w, L.hookCard.h, BR_INSET, BR_LEG, 11);
function bracketsSVG(w,h,ins,leg,sw){
  const a=ins,b=w-ins,c=ins,d=h-ins;
  const p=(x,y,dx,dy)=>`M${x+dx*leg} ${y} L${x} ${y} L${x} ${y+dy*leg}`;
  return `<svg width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" style="overflow:visible;filter:drop-shadow(0 2px 6px rgba(0,0,0,.35))">
  <g fill="none" stroke="#fff" stroke-width="${sw}" stroke-linecap="round" stroke-linejoin="round">
  <path d="${p(a,c,1,1)}"/><path d="${p(b,c,-1,1)}"/><path d="${p(a,d,1,-1)}"/><path d="${p(b,d,-1,-1)}"/></g></svg>`;
}
const HOOK_STEP = 0.62;

// ---------- phone ----------
function makePhone(z){
  const ph = el('div','phone',stage,{zIndex:z});
  const sc = el('div','screen',ph);
  const isl = el('div','island',sc);
  return {ph,sc};
}
const side1 = makePhone(5), side2 = makePhone(5), main = makePhone(6);
const sideL = {...side1}, sideR = {...side2};
const imgL = el('img','layer',sideL.sc); imgL.src = SHOTS+'12-settings-metric.png';
const imgR = el('img','layer',sideR.sc); imgR.src = SHOTS+'14-confirm-sheet.png';

// camera layer (HTML mock of the viewfinder: real photo + the app's white corner brackets)
const cam = el('div','layer',main.sc,{overflow:'hidden',background:'#000'});
const camImg = el('img','',cam,{position:'absolute',left:0,top:0,width:'100%',height:'100%',objectFit:'cover',objectPosition:'30% 50%'});
camImg.src = 'photos/batteries.jpg';
el('div','',cam,{position:'absolute',inset:0,background:'linear-gradient(rgba(0,0,0,.35),rgba(0,0,0,0) 22%,rgba(0,0,0,0) 70%,rgba(0,0,0,.45))'});
const camBr = el('div','brk',cam,{left:(433-300)/2+'px',top:'250px'});
camBr.innerHTML = bracketsSVG(300,300,0,64,8);
const shutterWrap = el('div','',cam,{position:'absolute',left:'50%',bottom:'58px',width:'84px',height:'84px',marginLeft:'-42px'});
el('div','',shutterWrap,{position:'absolute',inset:0,borderRadius:'50%',border:'6px solid #fff'});
const shutterIn = el('div','',shutterWrap,{position:'absolute',inset:'11px',borderRadius:'50%',background:'#fff'});
const flash = el('div','',cam,{position:'absolute',inset:0,background:'#fff',opacity:0});

const layers = [
  {id:'cam', node:cam, a:4.5, fi:.5, b:7.3, kind:'cam'},
  {id:'res', src:SHOTS+'04-result-hazard.png', a:6.3, fi:0, b:9.95, kind:'still', slide:[6.4,7.15]},
  {id:'use', clip:'use', n:118, play:9.5, a:9.45, fi:.5, b:15.55, kind:'clip'},
  {id:'give',clip:'give',n:136, play:15.0, a:14.95, fi:.5, b:20.6, kind:'clip'},
  {id:'res2',src:SHOTS+'04-result-hazard.png', a:20.1, fi:.5, b:21.95, kind:'still'},
  {id:'toss',clip:'toss',n:92,  play:21.5, a:21.4, fi:.45, b:26.95, kind:'clip'},
  {id:'imp', clip:'impact',n:94,play:26.5, a:26.4, fi:.5, b:30.45, kind:'clip'},
  {id:'sett',clip:'sett',n:20,  play:29.95, a:29.9, fi:.5, b:99, kind:'clip'},
];
layers.forEach(l => {
  if (l.kind==='still'){ l.node = el('img','layer',main.sc); l.node.src = l.src; }
  if (l.kind==='clip'){ l.node = el('img','layer',main.sc); l.last=''; }
  l.node.style.display='none';
});
// z-order inside screen: later layers above earlier; island on top
main.sc.appendChild(main.sc.querySelector('.island'));

// ---------- tier pills ----------
const pillTxt = ['Use it','Give it','Toss it right'], pillCol=[C.use,C.give,C.toss], pillFg=['#fff','#fff',C.ink];
const pillWrap = el('div','',stage);
const pills = pillTxt.map((s,i)=>{ const p = el('div','pill',pillWrap); p.textContent = s; return p; });
// measure after fonts load (positions set in render)
let pillX = null;

// ---------- scene text groups ----------
function textGroup(opts){
  const g = {opts};
  g.head = el('div','t',stage,px({left:opts.head.x,top:opts.head.y,width:opts.head.w,fontSize:opts.head.fs,color:opts.color}));
  g.head.textContent = opts.title;
  g.sub = el('div','t sub',stage,px({left:opts.sub.x,top:opts.sub.y,width:opts.sub.w,fontSize:opts.sub.fs}));
  g.sub.textContent = opts.line;
  if (opts.photo){
    g.card = el('div','card',stage,px({left:L.photo.x,top:L.photo.y,width:L.photo.w,height:L.photo.h,borderRadius:V?36:40}));
    g.img = el('img','',g.card); g.img.src = opts.photo; g.pos = opts.pos; g.fit = false;
    if (opts.dual){   // two portrait photos side by side (horizontal) or one sticker (vertical)
      if (!V){ Object.assign(g.card.style, px({top:600,width:322,height:430})); }
      if (!V){ g.card2 = el('div','card',stage,px({left:L.photo.x+322+26,top:600,width:287,height:430,borderRadius:40,zIndex:9}));
        g.img2 = el('img','',g.card2); g.img2.src = opts.dual; }
    }
  }
  return g;
}
const G = {
  cap1: textGroup({title:'Point your\ncamera.', line:'', color:C.ink, head:L.cap, sub:L.capSub}),
  cap2: textGroup({title:'Get the\nbest move.', line:'Use it, give it, or toss it right.', color:C.ink, head:L.cap, sub:L.capSub}),
  use:  textGroup({title:'Use it', line:'Cook it, freeze it, or blend it into something.', color:C.useD, head:L.head, sub:L.sub, photo:'photos/strawberries.jpg', pos:[[.5,.5],[.5,.62]]}),
  give: textGroup({title:'Give it', line:'Pass it on to someone who can use it.', color:C.giveD, head:L.head, sub:L.sub, photo:'photos/chair-wood.jpg', dual:'photos/chair-road.jpg', pos:[[.5,.35],[.5,.7]]}),
  toss: textGroup({title:'Toss it right', line:"Don't put it in the bin. Take it to a drop-off.", color:C.tossD, head:L.head, sub:L.sub, photo:'photos/batteries.jpg', pos:[[.35,.5],[.65,.5]]}),
  imp:  textGroup({title:'Your\nimpact', line:'A running total of what you kept out of the trash.', color:C.ink, head:L.head, sub:L.sub}),
  priv: textGroup({title:'Private by\ndesign.', line:'Your photo never leaves your\nphone unless you say so.\nNo account.', color:C.ink, head:L.head, sub:L.sub}),
};
if (!V) { G.imp.head.style.top = '250px'; G.imp.sub.style.top = '560px'; G.priv.head.style.top = '250px'; G.priv.head.style.fontSize='140px'; G.priv.sub.style.top='560px';
  G.cap1.head.style.top='330px'; G.cap2.head.style.top='330px'; }
else { G.imp.head.style.fontSize='120px'; G.priv.head.style.fontSize='120px'; G.imp.head.style.width='920px'; G.priv.head.style.width='920px';
  G.imp.sub.style.top='420px'; G.priv.sub.style.top='420px'; G.cap1.head.style.fontSize='104px'; G.cap2.head.style.fontSize='104px'; }
// two-line heads in vertical sit on one line to save room
if (V){ G.imp.head.textContent='Your impact'; G.priv.head.textContent='Private by design.'; G.priv.head.style.fontSize='104px'; G.imp.sub.style.top='330px'; G.priv.sub.style.top='330px';
  G.cap1.head.textContent='Point your camera.'; G.cap1.head.style.fontSize='96px'; G.cap2.head.textContent='Get the best move.'; G.cap2.head.style.fontSize='96px';
  G.cap2.sub.style.top='300px'; G.cap1.head.style.top='160px'; G.cap2.head.style.top='160px'; }
// shift photo sticker rotation for vertical
Object.values(G).forEach(g => { if (g.card && L.photo.rot) g.card.style.transform = `rotate(${L.photo.rot}deg)`; });
Object.values(G).forEach(g => { if (g.card) g.card.style.zIndex = 9; });

// text appear/disappear helper (y offset only when `rise`)
function showGroup(g, t, [a,b], rise=true){
  const vin = ramp(t,a+.15,a+.75), vout = ramp(t,b-.35,b-.05);
  const o = eio(vin) * (1-eio(vout));
  const dy = rise ? (1-eio(vin))*28 : 0;
  [g.head,g.sub].forEach((n,i)=>{
    n.style.opacity = o;
    n.style.transform = `translateY(${dy+(i?0:0)}px)`;
    n.style.display = o>0.001 ? '' : 'none';
  });
  if (g.card){
    const ci = eio(ramp(t,a+.3,a+.95));
    const co = o>0? (1-eio(vout)) : 0;
    const oc = ci*co;
    g.card.style.opacity = oc; g.card.style.display = oc>0.001?'':'none';
    const u = ramp(t,a,b);
    const sc = 1.0+0.10*esine(u), p0=g.pos?g.pos[0]:[.5,.5], p1=g.pos?g.pos[1]:[.5,.5];
    if (!g.fit) g.img.style.objectPosition = `${lerp(p0[0],p1[0],esine(u))*100}% ${lerp(p0[1],p1[1],esine(u))*100}%`;
    g.img.style.transform = `scale(${g.fit?1+0.06*esine(u):sc})`;
    const rot = L.photo.rot?`rotate(${L.photo.rot}deg)`:'';
    g.card.style.transform = `${rot} translateY(${(1-ci)*(rise?30:0)}px)`;
    if (g.card2){
      const c2 = eio(ramp(t,a+.45,a+1.1))*co;
      g.card2.style.opacity = c2; g.card2.style.display = c2>0.001?'':'none';
      g.card2.style.transform = `translateY(${(1-eio(ramp(t,a+.45,a+1.1)))*30}px)`;
      g.img2.style.objectPosition = `50% ${lerp(.75,.5,esine(u))*100}%`;
      g.img2.style.transform = `scale(${1+0.08*esine(u)})`;
    }
  }
}

// ---------- end card ----------
const E = L.end;
const endWrap = el('div','',stage,{opacity:0});
const icon = el('img','',endWrap,px({position:'absolute',left:W/2-E.icon/2,top:E.iconY,width:E.icon,height:E.icon,borderRadius:E.icon*0.225,boxShadow:'0 24px 60px rgba(18,32,63,.28)'}));
icon.src = '../../../assets/icon/icon.png';
const eTitle = el('div','t',endWrap,px({left:0,top:E.titleY,width:W,textAlign:'center',fontSize:E.titleFs,color:C.ink}));
eTitle.textContent = 'Second Look';
const eTag = el('div','t',endWrap,px({left:(W-E.tagW)/2,top:E.tagY,width:E.tagW,textAlign:'center',fontSize:E.tagFs,lineHeight:1.12}));
eTag.innerHTML = V ? `<span style="color:#0F9D63">Use it.</span>\n<span style="color:${C.give}">Give it.</span>\n<span style="color:#D98200">Toss it right.</span>`
  : `<span style="color:#0F9D63">Use it.</span> <span style="color:${C.give}">Give it.</span> <span style="color:#D98200">Toss it right.</span>`;
const eBuilt = el('div','t',endWrap,px({left:(W-E.builtW)/2,top:E.builtY,width:E.builtW,textAlign:'center',fontSize:E.builtFs,fontWeight:700,letterSpacing:'0',color:'rgba(18,32,63,.78)'}));
eBuilt.textContent = V ? 'Built for Arbiter Hacks V1\nRethinking Waste' : 'Built for Arbiter Hacks V1  |  Rethinking Waste';
const eCred = el('div','t',endWrap,px({left:(W-E.credW)/2,top:E.credY,width:E.credW,textAlign:'center',fontSize:E.credFs,fontWeight:600,letterSpacing:'0',lineHeight:1.35,color:'rgba(18,32,63,.58)'}));
eCred.textContent = 'Photos via Wikimedia Commons: Peter Fiskerstrand (CC BY-SA 4.0), Martin Reynolds (CC BY-SA 2.0), NWhits (CC BY 4.0), Santeri Viinamäki (CC BY-SA 4.0), QueenCityCebu (CC BY-SA 4.0), Eduardo Sánchez (CC0), Vitaium (CC0). Details in CREDITS.md.';

// ---------- phone placement ----------
function placePhone(p, cx, cy, s, op=1, dx=0, dy=0){
  p.ph.style.left = (cx-232.5)+'px'; p.ph.style.top = (cy-486)+'px';
  p.ph.style.transform = `translate(${dx}px,${dy}px) scale(${s})`;
  p.ph.style.opacity = op; p.ph.style.display = op>0.001?'':'none';
}

// ---------- clip loader ----------
const pending = [];
function setSrc(node, url){
  if (node.dataset.u === url) return;
  node.dataset.u = url; node.src = url;
  pending.push(node.decode().catch(()=>{}));
}
const clipUrl = (name,i) => `file://${WORK}/clips/${name}/${String(i).padStart(4,'0')}.jpg`;

// ---------- render ----------
async function render(t){
  pending.length = 0;
  await document.fonts.ready;
  stage.style.opacity = 1;

  // washes
  const cx = (t<T.imp[0]+2 ? L.phone.cx : W/2), cy = (t<T.imp[0]+2 ? L.phone.cy : H/2);
  washes.forEach(w => {
    const x = clamp((t-w.t)/w.dur); const r = w.ease(x)*Math.hypot(W,H)*1.05;
    const wc = (w.t > T.end[0]-1) ? [W/2,H/2] : [L.phone.cx, L.phone.cy];
    w.el.style.clipPath = x<=0 ? 'circle(0px at 0 0)' : `circle(${r}px at ${wc[0]}px ${wc[1]}px)`;
  });

  // hook
  {
    const idx = Math.min(hookPhotos.length-1, Math.floor(t/HOOK_STEP));
    const u = t - idx*HOOK_STEP;
    hookImgs.forEach((im,i)=>{
      let o = 0; if (i===idx) o = idx===0?1:clamp(u/0.09); else if (i===idx-1 && u<0.09) o = 1;
      im.style.opacity = o; im.style.display = o>0?'':'none';
      const k = i===idx ? (1.0+0.07*clamp(u/HOOK_STEP)) : 1.05;
      const p = hookPhotos[i].pos; im.style.objectPosition = `${p[0]*100}% ${p[1]*100}%`;
      im.style.transform = `scale(${k})`;
    });
    const bs = 1 + 0.13*(1-eout(clamp(u/0.24)));
    hookBr.style.transform = `scale(${bs})`;
    hookBr.style.opacity = idx===hookPhotos.length-1 && u>1.2 ? 1 : (0.35+0.65*eout(clamp(u/0.2)));
    const exit = eio(ramp(t,3.85,4.6));
    const enter = eio(ramp(t,0.05,0.55));
    const sh = V ? 0 : 1;
    hookHead.style.opacity = enter*(1-exit);
    hookHead.style.transform = `translate(${-exit*90}px,${(1-enter)*24}px)`;
    const cg = (1-exit);
    [hookCard,hookBr].forEach(n=>{ n.style.opacity = (n===hookBr? hookBr.style.opacity : 1) * cg; n.style.display = cg>0.001?'':'none'; });
    hookCard.style.transform = V ? `translateY(${exit*140}px)` : `translateX(${exit*130}px)`;
    hookBr.style.transform += V ? ` translateY(${exit*140}px)` : ` translateX(${exit*130}px)`;
  }

  // text groups
  showGroup(G.cap1,t,[4.5,6.7]); showGroup(G.cap2,t,[6.7,9.0]);
  showGroup(G.use,t,T.use); showGroup(G.give,t,T.give); showGroup(G.toss,t,T.toss,false);
  showGroup(G.imp,t,T.imp); showGroup(G.priv,t,T.priv);

  // tier pills
  {
    const vis = eio(ramp(t,9.2,9.7))*(1-eio(ramp(t,25.7,26.0)));
    const act = t<T.give[0]?0:(t<T.toss[0]?1:2);
    if (pillX===null){
      let x = L.pills.x; pillX = pills.map(p=>{ const r=x; x += p.offsetWidth + 14; return r; });
    }
    pills.forEach((p,i)=>{
      p.style.left = pillX[i]+'px'; p.style.top = L.pills.y+'px';
      const on = i===act;
      p.style.background = on?pillCol[i]:'transparent'; p.style.color = on?pillFg[i]:'rgba(18,32,63,.5)';
      p.style.borderColor = on?pillCol[i]:'rgba(18,32,63,.18)';
    });
    pillWrap.style.opacity = vis; pillWrap.style.display = vis>0.001?'':'none';
  }

  // main phone pose: slide up at 4.0, then at settings scene move to trio centre (vertical only changes)
  {
    const pin = eio(ramp(t,4.0,4.9));
    const mv = eio(ramp(t,T.priv[0]-.1,T.priv[0]+.8));
    const cx2 = lerp(L.phone.cx,L.trio.cx,mv), cy2 = lerp(L.phone.cy,L.trio.cy,mv), s2 = lerp(L.phone.s,L.trio.s,mv);
    const exit = eio(ramp(t,33.2,34.0));
    const bob = t>T.priv[0]+1 ? 0 : 0;
    placePhone(main, cx2, cy2, s2, pin*(1-exit), 0, (1-pin)*170 + exit*70);
    // side phones
    const sIn = eio(ramp(t,T.priv[0]+.35,T.priv[0]+1.35));
    const sx = L.trio.lx, rx = L.trio.rx, scy = L.trio.cy + (V?60:55);
    placePhone(sideL, lerp(L.trio.cx,sx,sIn), scy, L.trio.sideS, sIn*(1-exit), 0, exit*70);
    placePhone(sideR, lerp(L.trio.cx,rx,eio(ramp(t,T.priv[0]+.5,T.priv[0]+1.5))), scy, L.trio.sideS, eio(ramp(t,T.priv[0]+.5,T.priv[0]+1.5))*(1-exit), 0, exit*70);
    // slow settle on the trio
    const z = 1 + 0.025*ramp(t,T.priv[0]+1,33.5);
    if (t>T.priv[0]+.8){ [main,sideL,sideR].forEach(p=>{ p.ph.style.transform += ` scale(${z})`; }); }
  }

  // phone screen layers
  layers.forEach(l => {
    let o = 0;
    if (t>=l.a && t<l.b) o = l.fi>0 ? eio(ramp(t,l.a,l.a+l.fi)) : 1;
    if (l.kind==='cam') {
      o = (t>=l.a && t<l.b) ? eio(ramp(t,l.a,l.a+l.fi)) : 0;
      if (o>0){
        const u = ramp(t,4.5,7.2);
        camImg.style.transform = `scale(${1.0+0.14*u})`;
        const lock = eout(ramp(t,5.1,5.45));
        camBr.style.transform = `scale(${1.28-0.28*lock})`;
        camBr.style.opacity = 0.35+0.65*lock;
        const press = t>5.95 && t<6.2 ? 1:0;
        shutterIn.style.transform = `scale(${press?0.8:1})`;
        const fl = t<6.0?0:(t<6.05? (t-6.0)/0.05 : 1-ramp(t,6.05,6.4));
        flash.style.opacity = clamp(fl)*0.85;
      }
    }
    l.node.style.opacity = o; l.node.style.display = o>0?'':'none';
    if (o>0 && l.kind==='clip'){
      const i = clamp(Math.floor((t-l.play)*FPS),0,l.n-1)+1;
      setSrc(l.node, clipUrl(l.clip,i));
    }
    if (o>0 && l.slide){
      const s = eio(ramp(t,l.slide[0],l.slide[1]));
      l.node.style.transform = `translateY(${(1-s)*100}%)`;
      l.node.style.opacity = t>=l.slide[0]?1:0;
      l.node.style.display = t>=l.slide[0]?'':'none';
      l.node.style.boxShadow = '0 -20px 50px rgba(0,0,0,.18)';
    }
  });

  // end card
  {
    const e0 = T.end[0];
    const f = (a,d=.7)=>eio(ramp(t,e0+a,e0+a+d));
    endWrap.style.opacity = 1; endWrap.style.display = t>e0-0.3?'':'none';
    icon.style.opacity = f(.35); icon.style.transform = `scale(${0.86+0.14*f(.35,.9)})`;
    eTitle.style.opacity = f(.75); eTitle.style.transform = `translateY(${(1-f(.75))*26}px)`;
    eTag.style.opacity = f(1.25); eTag.style.transform = `translateY(${(1-f(1.25))*26}px)`;
    eBuilt.style.opacity = f(2.0); eBuilt.style.transform = `translateY(${(1-f(2.0))*20}px)`;
    eCred.style.opacity = f(2.4,.9);
  }
  await Promise.all(pending);
  await new Promise(r => requestAnimationFrame(()=>requestAnimationFrame(r)));
}
window.render = render; window.DUR = DUR; window.W = W; window.H = H;
})();
