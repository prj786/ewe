/* ewe's loader: one big square splits into the five windows, the head comes in, the
   earring closes through the ear, and everything folds back into the square — so the
   last frame meets the first and it can run for as long as the computer starts.

   EweLoader.frame(t, palette)  the SVG content of one moment (viewBox VIEW), t in seconds
   EweLoader.duration           the length of one round
   Plain JavaScript without dependencies: system/plymouth/render.py makes the boot
   screen's frames from it, a page can play it as it is. */
(function (root) {
  const WINS = "M164 76L264 76A8 8 0 0 1 272 84L272 428A8 8 0 0 1 264 436L164 436A36 36 0 0 1 128 400L128 384.7A6 6 0 0 1 133.5 378.8A61 61 0 0 0 188.4 326.8L194.1 287.2A6 6 0 0 1 201.1 282.2A64.1 64.1 0 0 0 230.4 280.6A36 36 0 0 0 256.2 244.2A79.3 79.3 0 0 0 199.7 172.2A6 6 0 0 1 196.4 169.8A82 82 0 0 0 133.6 133.2A6 6 0 0 1 128 127.2L128 112A36 36 0 0 1 164 76ZM296 76H372A8 8 0 0 1 380 84V256A8 8 0 0 1 372 264H296A8 8 0 0 1 288 256V84A8 8 0 0 1 296 76ZM296 280H372A8 8 0 0 1 380 288V428A8 8 0 0 1 372 436H296A8 8 0 0 1 288 428V288A8 8 0 0 1 296 280ZM404 76H452A36 36 0 0 1 488 112V224A8 8 0 0 1 480 232H404A8 8 0 0 1 396 224V84A8 8 0 0 1 404 76ZM404 248H480A8 8 0 0 1 488 256V400A36 36 0 0 1 452 436H404A8 8 0 0 1 396 428V256A8 8 0 0 1 404 248Z";
  const HEAD = "M79.6 183A58 58 0 0 1 176.4 183A30 30 0 0 0 192.8 195.2A55.3 55.3 0 0 1 232.2 245.4A12 12 0 0 1 223.6 257.5A40.1 40.1 0 0 1 187.4 250.4A8 8 0 0 0 174.5 255.5L164.6 323.3A37 37 0 0 1 91.4 323.3L81.5 255.5A8 8 0 0 0 68.6 250.4A40.1 40.1 0 0 1 32.4 257.5A12 12 0 0 1 23.8 245.4A55.3 55.3 0 0 1 63.2 195.2A30 30 0 0 0 79.6 183Z";
  const PIERCED = "M79.6 183A58 58 0 0 1 176.4 183A30 30 0 0 0 192.8 195.2A55.3 55.3 0 0 1 232.2 245.4A12 12 0 0 1 223.6 257.5A40.1 40.1 0 0 1 187.4 250.4A8 8 0 0 0 174.5 255.5L164.6 323.3A37 37 0 0 1 91.4 323.3L81.5 255.5A8 8 0 0 0 68.6 250.4A40.1 40.1 0 0 1 65 252.9Q63.2 254 62.9 251.8A20 27 5 0 0 45.6 232A7 7 0 0 0 44.4 246A6 13 5 0 1 49.3 256.5Q49.3 258.7 47.1 259A40.1 40.1 0 0 1 32.4 257.5A12 12 0 0 1 23.8 245.4A55.3 55.3 0 0 1 63.2 195.2A30 30 0 0 0 79.6 183Z";   // the head with the slot the earring goes through
  const EAR = {"hx":45,"hy":239,"R":20,"rx":13,"w":6,"g":4,"rot":5,"tip":162};
  const VIEW = [-128, 56, 768, 400];
  // T is not a choice: Plymouth plays any theme's throbber in two seconds a round
  // (THROBBER_DURATION in ply-throbber.c), however many frames it has. Most of a
  // round is the finished logo; the moves share the rest.
  const T = 2, SPLIT = [0.04, 0.17, 0.3, 0.4], HEADIN = 0.52, RING = 0.76, FOLD = 1.56, SWING = 2.2;

  const n = v => +v.toFixed(2), clamp = v => Math.max(0, Math.min(1, v)), lerp = (a, b, k) => a + (b - a) * k;
  const out = x => 1 - Math.pow(1 - clamp(x), 4);                             // windows: fast, then settle
  const both = x => (x = clamp(x), x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2);
  // a hoop seen at an angle: its front strand, its back strand, and the slot in the ear. rx < 0 = turned the other way
  const hoop = function(o){
  const m=o.rx<0?-1:1, rx=Math.max(0.6,Math.abs(o.rx)), R=o.R, h=o.w/2, k=(o.rot||0)*Math.PI/180, g=o.g, D=Math.PI/180;
  const n=v=>+v.toFixed(1), at=(x,y)=>[o.hx+m*x*Math.cos(k)-y*Math.sin(k), o.hy+m*x*Math.sin(k)+y*Math.cos(k)];
  const pt=(x,y)=>{const p=at(x,y);return n(p[0])+' '+n(p[1])};
  const rad=d=>[Math.max(0.3,rx+d),R+d], E=(d,a)=>{const q=rad(d);return [q[0]*Math.cos(a*D),R+q[1]*Math.sin(a*D)]};
  const S=s=>m<0?1-s:s, arc=(d,a,s)=>{const q=rad(d);return 'A'+n(q[0])+' '+n(q[1])+' '+n(o.rot||0)+' 0 '+S(s)+' '+pt(...E(d,a))}, cir=(r,s,x,y)=>'A'+n(r)+' '+n(r)+' 0 0 '+S(s)+' '+pt(x,y);
  const c=h+g;
  // edge-on: just a bar
  const bar=(b,y0,y1)=>'M'+pt(-b,y0)+cir(b,1,b,y0)+'L'+pt(b,y1)+cir(b,1,-b,y1)+'Z';
  if(rx<h*1.3) return {front:bar(rx+h,0,2*R-rx),back:'',cut:bar(rx+c,0,R),E:(d,a)=>at(...E(d,a)),rad,c,h};
  const T=E(h,o.tip||142), B=E(-h,90), rc=(T[0]*T[0]+(T[1]-B[1])**2)/(2*Math.max(0.2,B[1]-T[1]));
  const front='M'+pt(0,-h)+arc(h,90,1)+arc(h,o.tip||142,1)+cir(rc,0,B[0],B[1])+arc(-h,-90,0)+cir(h,1,0,-h)+'Z';
  const e=Math.min(236,203+(m<0?15:0)+Math.max(0,rx/R-0.65)*94), back='M'+pt(...E(h,88))+arc(h,e,1)+'L'+pt(...E(-h,e))+arc(-h,88,0)+'Z';
  const cut='M'+pt(0,-c)+arc(c,30,1)+'L'+pt(...E(-c,30))+arc(-c,-90,0)+cir(c,1,0,-c)+'Z';
  return {front,back,cut,E:(d,a)=>at(...E(d,a)),rad,c,h};
};

  // one window; the corners of the whole body are round, the inner ones nearly square
  function pane(x0, y0, x1, y1) {
    const r = (x, y) => Math.abs(x) < 1 && Math.abs(y) < 1 ? 36 : lerp(36, 8, clamp(Math.max(Math.abs(x), Math.abs(y)) / 16));
    const w = x1 - x0, h = y1 - y0, m = v => Math.min(v, w / 2, h / 2);
    const a = m(r(x0 - 128, y0 - 76)), b = m(r(x1 - 488, y0 - 76)), c = m(r(x1 - 488, y1 - 436)), d = m(r(x0 - 128, y1 - 436));
    return 'M' + n(x0 + a) + ' ' + n(y0) + 'L' + n(x1 - b) + ' ' + n(y0) + 'A' + n(b) + ' ' + n(b) + ' 0 0 1 ' + n(x1) + ' ' + n(y0 + b) +
      'L' + n(x1) + ' ' + n(y1 - c) + 'A' + n(c) + ' ' + n(c) + ' 0 0 1 ' + n(x1 - c) + ' ' + n(y1) + 'L' + n(x0 + d) + ' ' + n(y1) +
      'A' + n(d) + ' ' + n(d) + ' 0 0 1 ' + n(x0) + ' ' + n(y1 - d) + 'L' + n(x0) + ' ' + n(y0 + a) + 'A' + n(a) + ' ' + n(a) + ' 0 0 1 ' + n(x0 + a) + ' ' + n(y0) + 'Z';
  }

  // the five windows with every split open by k (0 = still one, 1 = in place): a new
  // window grows in from the edge, the way a tiling window manager makes room for it
  function body(k) {
    const [v1, v2, h1, h2] = k, E = 488, B = 436, out = [];
    const aR = lerp(E, 272, v1), bL = lerp(E + 16, 288, v1);
    out.push(pane(128, 76, aR, B));
    if (v1 > 0) {
      const bR = v2 > 0 ? lerp(E, 380, v2) : E, cL = lerp(E + 16, 396, v2);
      const cut = (x0, x1, y, h) => {
        if (x1 - x0 < 1) return;
        out.push(pane(x0, 76, x1, lerp(B, y, h)));
        const y0 = lerp(B + 16, y + 16, h);
        if (h > 0 && B - y0 > 1) out.push(pane(x0, y0, x1, B));
      };
      if (E - bL > 1) cut(bL, bR, 264, h1);
      if (v2 > 0) cut(cL, E, 232, h2);
    }
    return out.join('');
  }

  function frame(t, pal) {
    const p = Object.assign({ ink: '#faf9f6', accent: '#eeb407' }, pal);
    t = ((t % T) + T) % T;
    const back = both((t - FOLD - 0.06) / 0.36), leave = both((t - FOLD) / 0.26);
    const k = SPLIT.map(s => out((t - s) / 0.34) * (1 - back));
    const come = out((t - HEADIN) / 0.4), here = come * (1 - leave);
    const whole = t > HEADIN + 0.4 && t < FOLD, shift = -52 * (1 - both((t - HEADIN + 0.06) / 0.42) + back);
    let s = '<g transform="translate(' + n(shift) + ' 0)">';
    const dx = -150 * (1 - come) - 120 * leave, o = clamp((t - HEADIN) / 0.1) * (1 - clamp((leave - 0.35) / 0.65));
    if (whole) s += '<path fill="' + p.ink + '" d="' + WINS + '"/>';
    else if (o > 0) s += '<mask id="m" maskUnits="userSpaceOnUse" x="-200" y="0" width="900" height="512"><path fill="#fff" d="M-200 0H700V512H-200Z"/><path transform="translate(' + n(dx) + ' 0)" fill="#000" stroke="#000" stroke-width="' + n(48 * o) + '" stroke-linejoin="round" fill-opacity="' + n(o) + '" d="' + HEAD + '"/></mask><path mask="url(#m)" fill="' + p.ink + '" d="' + body(k) + '"/>';
    else s += '<path fill="' + p.ink + '" d="' + body(k) + '"/>';
    if (here > 0 && o > 0) {
      const v = (t - RING) * SWING;
      s += '<g transform="translate(' + n(dx) + ' 0)" opacity="' + n(o) + '">';
      if (v <= 0) s += '<path fill="' + p.accent + '" d="' + HEAD + '"/>';
      else {
        const pop = Math.max(0.05, 1 - Math.exp(-9 * v) * Math.cos(8 * v)), rest = Math.asin(EAR.rx / EAR.R), done = v > 1.25;
        const spin = Math.pow(1 - clamp(v / 1.15), 2.4) * Math.PI * 2;
        const h = hoop(done ? EAR : Object.assign({}, EAR, { R: EAR.R * pop, w: EAR.w * Math.min(1, pop), g: EAR.g * Math.min(1, pop), rx: EAR.R * pop * Math.sin(rest + spin) }));
        s += '<path fill="' + p.ink + '" fill-opacity=".65" d="' + h.back + '"/>';
        if (done) s += '<path fill="' + p.accent + '" d="' + PIERCED + '"/>';
        else s += '<mask id="e" maskUnits="userSpaceOnUse" x="-200" y="0" width="900" height="512"><path fill="#fff" d="M-200 0H700V512H-200Z"/><path fill="#000" d="' + h.cut + '"/></mask><path mask="url(#e)" fill="' + p.accent + '" d="' + HEAD + '"/>';
        s += '<path fill="' + p.ink + '" d="' + h.front + '"/>';
      }
      s += '</g>';
    }
    return s + '</g>';
  }

  root.EweLoader = { frame, duration: T, view: VIEW };
  if (typeof module !== 'undefined') module.exports = root.EweLoader;
})(typeof window !== 'undefined' ? window : globalThis);
