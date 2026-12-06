// SVG（引擎输出）→ 多边形。只处理引擎会出的：g(transform/opacity)、path(M L A Z, evenodd)、circle
function matMul(a, b) { // [a b c d e f]
  return [a[0]*b[0]+a[2]*b[1], a[1]*b[0]+a[3]*b[1], a[0]*b[2]+a[2]*b[3], a[1]*b[2]+a[3]*b[3], a[0]*b[4]+a[2]*b[5]+a[4], a[1]*b[4]+a[3]*b[5]+a[5]];
}
function parseTransform(s) {
  let m = [1,0,0,1,0,0];
  for (const x of s.matchAll(/(translate|scale|rotate)\(([^)]*)\)/g)) {
    const v = x[2].trim().split(/[\s,]+/).map(Number);
    if (x[1] === 'translate') m = matMul(m, [1,0,0,1,v[0],v[1]||0]);
    else if (x[1] === 'scale') m = matMul(m, [v[0],0,0,v[1]??v[0],0,0]);
    else { const r = v[0]*Math.PI/180, c=Math.cos(r), sn=Math.sin(r);
      if (v.length === 3) m = matMul(matMul(matMul(m,[1,0,0,1,v[1],v[2]]),[c,sn,-sn,c,0,0]),[1,0,0,1,-v[1],-v[2]]);
      else m = matMul(m, [c,sn,-sn,c,0,0]); }
  }
  return m;
}
const ap = (m, x, y) => [m[0]*x+m[2]*y+m[4], m[1]*x+m[3]*y+m[5]];
function arcPts(x1,y1,rx,ry,phi,fa,fs,x2,y2) { // SVG 端点式 → 圆心式，按角度切
  const out = []; if (rx===0||ry===0) return [[x2,y2]];
  const cp=Math.cos(phi), sp=Math.sin(phi);
  const dx=(x1-x2)/2, dy=(y1-y2)/2, x1p=cp*dx+sp*dy, y1p=-sp*dx+cp*dy;
  let lam = x1p*x1p/(rx*rx)+y1p*y1p/(ry*ry); if (lam>1){rx*=Math.sqrt(lam);ry*=Math.sqrt(lam);}
  const num = rx*rx*ry*ry - rx*rx*y1p*y1p - ry*ry*x1p*x1p, den = rx*rx*y1p*y1p + ry*ry*x1p*x1p;
  let co = Math.sqrt(Math.max(0,num/den)); if (fa===fs) co=-co;
  const cxp=co*rx*y1p/ry, cyp=-co*ry*x1p/rx, cx=cp*cxp-sp*cyp+(x1+x2)/2, cy=sp*cxp+cp*cyp+(y1+y2)/2;
  const ang=(ux,uy,vx,vy)=>{const a=Math.atan2(ux*vy-uy*vx,ux*vx+uy*vy);return a;};
  const t1=ang(1,0,(x1p-cxp)/rx,(y1p-cyp)/ry); let dt=ang((x1p-cxp)/rx,(y1p-cyp)/ry,(-x1p-cxp)/rx,(-y1p-cyp)/ry);
  if (!fs && dt>0) dt-=2*Math.PI; else if (fs && dt<0) dt+=2*Math.PI;
  const n = Math.max(2, Math.ceil(Math.abs(dt)/(Math.PI/24)));
  for (let i=1;i<=n;i++){const t=t1+dt*i/n; out.push([cx+rx*Math.cos(t)*cp-ry*Math.sin(t)*sp, cy+rx*Math.cos(t)*sp+ry*Math.sin(t)*cp]);}
  return out;
}
function pathContours(d) {
  const toks = d.match(/[MLAZ]|-?\d*\.?\d+(?:e-?\d+)?/gi); const cs = []; let cur = null, i = 0, cmd = null, px=0, py=0;
  while (i < toks.length) {
    if (/[MLAZ]/i.test(toks[i])) cmd = toks[i++].toUpperCase();
    if (cmd === 'Z') { if (cur && cur.length>2) cs.push(cur); cur = null; continue; }
    if (cmd === 'M') { if (cur && cur.length>2) cs.push(cur); px=+toks[i++]; py=+toks[i++]; cur=[[px,py]]; cmd='L'; continue; }
    if (cmd === 'L') { px=+toks[i++]; py=+toks[i++]; cur.push([px,py]); continue; }
    if (cmd === 'A') { const rx=+toks[i++], ry=+toks[i++], rot=+toks[i++], fa=+toks[i++], fs=+toks[i++], x=+toks[i++], y=+toks[i++];
      cur.push(...arcPts(px,py,rx,ry,rot*Math.PI/180,fa,fs,x,y)); px=x; py=y; continue; }
    throw Error('bad token ' + toks[i]);
  }
  if (cur && cur.length>2) cs.push(cur);
  return cs;
}
export function flatten(svg) {
  const shapes = []; const stack = [{m:[1,0,0,1,0,0], op:1}];
  for (const t of svg.matchAll(/<(\/?)([a-z]+)([^>]*?)(\/?)>/g)) {
    const [, close, tag, attrs, self] = t; const A = {}; for (const a of attrs.matchAll(/([a-z-]+)="([^"]*)"/g)) A[a[1]] = a[2];
    if (close) { if (tag==='g') stack.pop(); continue; }
    const top = stack[stack.length-1];
    if (tag === 'g') { stack.push({m: A.transform ? matMul(top.m, parseTransform(A.transform)) : top.m, op: top.op * (A.opacity ? +A.opacity : 1)}); if (self) stack.pop(); continue; }
    const m = A.transform ? matMul(top.m, parseTransform(A.transform)) : top.m, op = top.op * (A.opacity ? +A.opacity : 1);
    if (tag === 'path') shapes.push({ kind:'path', op, evenodd: A['fill-rule']==='evenodd', contours: pathContours(A.d).map(c=>c.map(p=>ap(m,p[0],p[1]))), scale: Math.hypot(m[0],m[1]) });
    if (tag === 'circle') { const cx=+A.cx, cy=+A.cy, r=+A.r, n=64;
      const ring=(rr)=>{const c=[];for(let k=0;k<n;k++){const a=k/n*2*Math.PI;c.push(ap(m,cx+rr*Math.cos(a),cy+rr*Math.sin(a)));}return c;};
      const stroked = A.stroke && A.stroke !== 'none' && (!A.fill || A.fill === 'none');
      const sw = +(A['stroke-width'] || 1);
      shapes.push({ kind:'circle', op, evenodd: stroked, contours: stroked ? [ring(r+sw/2), ring(Math.max(0,r-sw/2))] : [ring(r)], scale: Math.hypot(m[0],m[1]) }); }
  }
  return shapes;
}
