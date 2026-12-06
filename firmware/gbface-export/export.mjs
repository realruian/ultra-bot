// 12-03：RongleCat 提取的 src/engine 漏了 5 个函数（Am Nm jm Im Mm，在 data/extracted/src 里有），没有它们 idle / streaming / curious / playful 有 20 帧算不出来。先补上
globalThis.Am = function Am(e,t){let n=[e,...t.map(e=>e.to)],r=t.map((e,t)=>e.kind===`line`?{kind:`line`,to:n[t]}:{...e,to:n[t],sweep:-e.sweep}).reverse();return{from:n[n.length-1],to:e,segments:r}};
globalThis.Nm = function Nm(e){let t=e=>`${e[0]} ${e[1]}`,n=new Map;for(let r of e){let e=n.get(t(r.from));e===void 0?n.set(t(r.from),[r]):e.push(r)}let r=new Set,i=[];for(let a of e){let e=[],o=a;for(;o!==void 0&&!r.has(o);)r.add(o),e.push(...o.segments),o=n.get(t(o.to))?.find(e=>!r.has(e));e.length>0&&i.push(e)}return i};
globalThis.jm = function jm(e,t,n){let r=n.map(e=>({point:e,angle:Im(Math.atan2(e[1],e[0]))})).sort((e,t)=>e.angle-t.angle),i=[];for(let n=0;n<r.length;n++){let a=r[n],o=r[(n+1)%r.length],s=n+1<r.length?o.angle-a.angle:o.angle+2*Math.PI-a.angle;if(s<=0)continue;let c=a.angle+s/2;t.reduce((e,t)=>e+Mm(t,c),0)===0&&i.push({from:a.point,to:o.point,segments:[{kind:`arc`,to:o.point,radii:e,sweep:s}]})}return i};
globalThis.Im = function Im(e){let t=e%(2*Math.PI);return t<0?t+2*Math.PI:t};
globalThis.Mm = function Mm(e,t){let n=Math.atan2(e.from[1],e.from[0]);return(e.sweep>0?Im(t-n):Im(n-t))<Math.abs(e.sweep)?Math.sign(e.sweep):0};
// 把 Grok Bot 客户端头像引擎（RongleCat 移植，0.78.1）逐帧导出成 superbot 用的轮廓数据 gbface.bin
// 用法：node export.mjs <rc_repo> <out.bin> [preview.json]
import { flatten } from './flatten.mjs';
import fs from 'node:fs';
const R = process.argv[2];
const m = await import(R + '/src/index.mjs');
const { client } = m;
const { f_, eo, go, Xg, hp, no, u_, o_ } = client;
const clipDur = Object.fromEntries(JSON.parse(fs.readFileSync(R + '/data/clips.json')).map(c => [c.name, c.duration]));

// 设备要用的状态（名字 = 客户端状态表的名字）。cap：引擎移植缺函数、超过这个秒数会报错的只录到这里
const STATES = [
  ['idle'], ['listening'], ['thinking'], ['streaming'], ['sleeping'], ['waking'], ['bored'], ['drowsy'],
  ['happy'], ['excited'], ['laughing'], ['proud'], ['curious', 5.5], ['playful'], ['shy'], ['surprised'],
  ['suspicious'], ['angry'], ['confused'], ['sad'], ['scared'], ['approving'], ['orbit'], ['humming'],
  ['notifying'], ['dragging'], ['showcase'], ['alerting'], ['failed'], ['finished'],
];
const FPS = 30, SUB = 2;  // 每帧推进 2 个 1/60 秒（客户端默认 60 帧）
const Q = 32;             // 坐标精度 1/32 像素（客户端 240 画布）

function resample(c, n) {
  const L = [0]; for (let i = 1; i <= c.length; i++) { const a = c[i - 1], b = c[i % c.length]; L.push(L[i - 1] + Math.hypot(b[0] - a[0], b[1] - a[1])); }
  const tot = L[c.length]; if (tot < 1e-6) return c.slice(0, 1);
  const out = []; let j = 0;
  for (let k = 0; k < n; k++) { const s = tot * k / n; while (L[j + 1] < s) j++;
    const a = c[j], b = c[(j + 1) % c.length], u = (s - L[j]) / Math.max(1e-9, L[j + 1] - L[j]); out.push([a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u]); }
  return out;
}
const perim = c => c.reduce((s, p, i) => { const q = c[(i + 1) % c.length]; return s + Math.hypot(q[0] - p[0], q[1] - p[1]); }, 0);
const area = c => Math.abs(c.reduce((s, p, i) => { const q = c[(i + 1) % c.length]; return s + p[0] * q[1] - q[0] * p[1]; }, 0) / 2);
function inside(pt, c) { let ins = false; const [x, y] = pt; for (let i = 0, n = c.length; i < n; i++) { const [x1, y1] = c[i], [x2, y2] = c[(i + 1) % n]; if ((y1 > y) !== (y2 > y) && x < x1 + (y - y1) * (x2 - x1) / (y2 - y1)) ins = !ins; } return ins; }

// 一帧 → 要画的东西：{poly:[[x,y]..] | circle, white 0..1（0=球色/背景色，1=眼睛色）, alpha}
function frameShapes(svg) {
  const out = [];
  for (const s of flatten(svg)) {
    if (s.kind === 'circle') {   // 点 / 光环：白
      const c = s.contours[0], cx = c.reduce((a, p) => a + p[0], 0) / c.length, cy = c.reduce((a, p) => a + p[1], 0) / c.length;
      const r = Math.hypot(c[0][0] - cx, c[0][1] - cy), ri = s.contours[1] ? Math.hypot(s.contours[1][0][0] - cx, s.contours[1][0][1] - cy) : 0;
      out.push({ circle: [cx, cy, r, ri], white: 1, alpha: s.op });
      continue;
    }
    const cs = s.contours, holes = [], inks = [];
    cs.forEach((c, i) => { const d = s.evenodd ? cs.filter((o, j) => j !== i && inside(c[0], o)).length : 0; (d % 2 ? holes : inks).push(c); });
    for (const c of inks) {
      let white;
      if (holes.length) white = 0;                      // 带脸的球：球是黑的（和背景一样）
      else {
        const p = perim(c), circ = 4 * Math.PI * area(c) / (p * p);   // 1 = 正圆
        white = circ > 0.9 ? Math.min(1, Math.max(0, (0.6 - s.scale) / 0.35)) : 1;  // 缩小的球渐变成白；「!」这种字形直接白
      }
      const n = Math.max(24, Math.min(96, Math.round(perim(c) / 2)));
      out.push({ poly: resample(c, n), white, alpha: s.op });
    }
    for (const c of holes) out.push({ poly: resample(c, 40), white: 1, alpha: s.op, hole: true });
  }
  return out;
}
function extentOf(shapes) {  // 除了「满屏的黑球」以外，画出来的东西离中心最远多少（客户端像素）
  let e = 0;
  for (const s of shapes) {
    if (s.white < 0.3 && !s.hole) continue;
    if (s.circle) e = Math.max(e, Math.hypot(s.circle[0] - 120, s.circle[1] - 120) + s.circle[2]);
    else for (const [x, y] of s.poly) e = Math.max(e, Math.hypot(x - 120, y - 120));
  }
  return e;
}

const chunks = [], table = [], preview = {};
let frameCount = 0; const frameOffsets = []; let dataLen = 0;
for (const [st, cap] of STATES) {
  const def = client.lo[st];
  let dur = def.clips.reduce((a, c) => a + clipDur[c], 0);
  if (cap) dur = Math.min(dur, cap);
  dur = Math.max(dur, 3);
  const props = f_({ size: 240, id: 'gb', body: m.bodyFor('blob'), appearance: o_('#000000'), state: st });
  const driver = eo({ body: props.body });
  const machine = go(driver, st, { seed: u_('superbot'), isCompact: false, isResting: false });
  const res = Math.round(240 * no(props.fill) * 100) / 100;
  const n = Math.round(dur * FPS); let ext = 0, last = [], bad = 0; const badSet = new Set(); const first = frameCount; preview[st] = [];
  for (let i = 0; i < n; i++) {
    for (let k = 0; k < SUB; k++) { machine.advance(1 / 60); driver.advance(1 / 60); }
    let shapes;
    try { shapes = frameShapes(hp(Xg(driver.frame(), props.appearance, res, 'gb', { displaySize: 240, extent: '100%' }))); last = shapes; }
    catch (e) { shapes = last; bad++; badSet.add(e.message.slice(0, 30)); }
    ext = Math.max(ext, extentOf(shapes));
    if (i % 15 === 0) preview[st].push(shapes);
    // 编码
    const parts = [Buffer.from([shapes.length])];
    for (const s of shapes) {
      const a = Math.round(Math.max(0, Math.min(1, s.alpha)) * 255), w = Math.round(s.white * 255);
      if (s.circle) { const b = Buffer.alloc(12); b.writeUInt8(1, 0); b.writeUInt8(w, 1); b.writeUInt8(a, 2); b.writeUInt8(0, 3);
        [0, 1, 2, 3].forEach(j => b.writeInt16LE(Math.round((j < 2 ? s.circle[j] - 120 : s.circle[j]) * Q), 4 + j * 2)); parts.push(b); }
      else { const b = Buffer.alloc(6 + s.poly.length * 4); b.writeUInt8(0, 0); b.writeUInt8(w, 1); b.writeUInt8(a, 2); b.writeUInt8(0, 3); b.writeUInt16LE(s.poly.length, 4);
        s.poly.forEach(([x, y], j) => { b.writeInt16LE(Math.round((x - 120) * Q), 6 + j * 4); b.writeInt16LE(Math.round((y - 120) * Q), 8 + j * 4); }); parts.push(b); }
    }
    const fb = Buffer.concat(parts); frameOffsets.push(dataLen); chunks.push(fb); dataLen += fb.length; frameCount++;
  }
  table.push({ st, first, n, ext });
  process.stderr.write(`${st} ${dur.toFixed(1)}s ${n}f ext ${ext.toFixed(1)}${bad ? ' BAD ' + bad + ' ' + [...badSet] : ''}\n`);
}
frameOffsets.push(dataLen);
// 文件：头 32 字节 | 状态表 32 字节/个 | 帧偏移 u32 × (帧数+1) | 帧数据
const HDR = 32, ST = 32, nS = table.length;
const tabOff = HDR, idxOff = tabOff + nS * ST, dataOff = idxOff + frameOffsets.length * 4;
const head = Buffer.alloc(HDR); head.write('GBF1', 0); head.writeUInt32LE(1, 4); head.writeUInt32LE(nS, 8); head.writeUInt32LE(FPS, 12);
head.writeUInt32LE(Q, 16); head.writeUInt32LE(idxOff, 20); head.writeUInt32LE(dataOff, 24); head.writeUInt32LE(dataOff + dataLen, 28);
const tab = Buffer.alloc(nS * ST); table.forEach((t, i) => { tab.write(t.st.slice(0, 19), i * ST); tab.writeUInt32LE(t.first, i * ST + 20); tab.writeUInt16LE(t.n, i * ST + 24); tab.writeFloatLE(t.ext, i * ST + 28); });
const idx = Buffer.alloc(frameOffsets.length * 4); frameOffsets.forEach((o, i) => idx.writeUInt32LE(o, i * 4));
const all = Buffer.concat([head, tab, idx, ...chunks]);
fs.writeFileSync(process.argv[3], all);
if (process.argv[4]) fs.writeFileSync(process.argv[4], JSON.stringify(preview));
process.stderr.write(`total ${frameCount} frames, ${(all.length / 1024 / 1024).toFixed(2)} MB\n`);
