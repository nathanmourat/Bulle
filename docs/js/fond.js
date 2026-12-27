// Fond de l'écran de démonstration : une lumière lente, et des bulles qui la réfractent.
// Chaque bulle est une lentille : elle renvoie l'image décalée, un peu différemment pour le rouge, le vert et le bleu.
import { anime, enVue } from './outils.js';

const sommets = 'attribute vec2 p;void main(){gl_Position=vec4(p,0.,1.);}';
const couleurs = `precision highp float;
uniform vec2 r;uniform float t;uniform vec2 m;uniform vec3 a,b,c;uniform float clair;
float hash(vec2 p){return fract(sin(dot(p,vec2(12.9898,78.233)))*43758.5453);}
vec3 lumiere(vec2 p){
  vec2 q=p+.34*vec2(sin(p.y*1.7+t*.13),cos(p.x*1.35-t*.11));
  q+=.17*vec2(sin(q.y*3.1-t*.17+1.3),sin(q.x*2.6+t*.09));
  float pli=sin(q.x*1.5-q.y*2.1+t*.06);
  float nappe=smoothstep(-.55,1.,pli);
  float rai=pow(max(0.,1.-abs(q.y*.92+.34*sin(q.x*1.15+t*.08)-.12)),5.);
  vec3 nuit=mix(c*.2,c*.78,smoothstep(1.5,-.7,length(p-vec2(-.25,.05))));
  vec3 v=mix(nuit,b*.86,nappe*smoothstep(1.55,.1,length(q-vec2(.42,.12)))*.9);
  v+=a*rai*smoothstep(-1.1,.9,q.x)*.6;
  vec3 jour=mix(vec3(.93,.94,.98),mix(vec3(1.),b,.42),nappe*.8);
  jour=mix(jour,mix(vec3(1.),a,.66),rai*smoothstep(-1.,.8,q.x)*.8);
  return mix(v,jour,clair);
}
void main(){
  vec2 p=(gl_FragCoord.xy*2.-r)/min(r.x,r.y*1.35);
  vec3 v=lumiere(p);
  for(int i=0;i<6;i++){
    float k=float(i),n=k*2.399;
    float rayon=.09+.17*fract(k*.618+.31);
    vec2 o=vec2(sin(n+t*.035*(1.+.2*k))*(.55+.16*k),cos(n*1.7+t*.045)*.5+.1);
    o.x*=r.x/r.y*.62;
    o+=m*(.02+.03*fract(k*.37));
    vec2 d=(p-o)/rayon;float q=dot(d,d);
    if(q<1.){
      float z=sqrt(1.-q);
      vec2 e=d*rayon;
      float f=1.-z;
      vec3 w=vec3(lumiere(o-e*(1.25+.9*f)).r,lumiere(o-e*(1.32+1.05*f)).g,lumiere(o-e*(1.4+1.2*f)).b);
      float bord=pow(f,2.6);
      float sens=dot(normalize(d+1e-4),normalize(vec2(-1.,1.)));
      float arete=smoothstep(.965,.992,sqrt(q))*(.28+.67*pow(max(sens,0.),1.5)+.47*pow(max(-sens,0.),3.));
      float eclat=smoothstep(.2,0.,length((d-vec2(-.36,.42))*vec2(1.,1.55)));
      vec3 u=w*(1.06-.22*bord)+vec3(1.)*(arete*.85+eclat*.8+bord*.1);
      v=mix(v,u,smoothstep(1.,.985,q));
    }
  }
  v+=(hash(gl_FragCoord.xy)-.5)/200.;
  gl_FragColor=vec4(v,1.);
}`;

const rvb = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255);

export function fond(toile) {
  const g = toile.getContext('webgl', { alpha: false, antialias: false, powerPreference: 'low-power' });
  if (!g) return null;                                     // le dégradé CSS reste
  const partie = (type, src) => { const s = g.createShader(type); g.shaderSource(s, src); g.compileShader(s); return s; };
  const prog = g.createProgram();
  g.attachShader(prog, partie(g.VERTEX_SHADER, sommets));
  g.attachShader(prog, partie(g.FRAGMENT_SHADER, couleurs));
  g.linkProgram(prog);
  if (!g.getProgramParameter(prog, g.LINK_STATUS)) return null;
  g.useProgram(prog);
  g.bindBuffer(g.ARRAY_BUFFER, g.createBuffer());
  g.bufferData(g.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), g.STATIC_DRAW);
  g.enableVertexAttribArray(0); g.bindAttribLocation(prog, 0, 'p'); g.vertexAttribPointer(g.getAttribLocation(prog, 'p'), 2, g.FLOAT, false, 0, 0);
  const u = Object.fromEntries(['r', 't', 'm', 'a', 'b', 'c', 'clair'].map(n => [n, g.getUniformLocation(prog, n)]));

  const but = { a: rvb('#f9a97c'), b: rvb('#d0496f'), c: rvb('#3b1e6b'), clair: 0, m: [0, 0] };
  const vu = structuredClone(but);
  let visible = false, image = 0, passe = 0, temps = 14, avant = 0;

  const taille = () => {
    const k = Math.min(devicePixelRatio || 1, 1.5) * (innerWidth > 1100 ? .62 : .8);
    toile.width = Math.max(2, toile.clientWidth * k | 0); toile.height = Math.max(2, toile.clientHeight * k | 0);
    g.viewport(0, 0, toile.width, toile.height);
    dessine();
  };
  const glisse = k => {
    let reste = 0;
    for (const n of ['a', 'b', 'c', 'm']) vu[n] = vu[n].map((v, i) => { const e = but[n][i] - v; reste += Math.abs(e); return v + e * k; });
    const e = but.clair - vu.clair; vu.clair += e * k; reste += Math.abs(e);
    return reste;
  };
  function dessine() {
    g.uniform2f(u.r, toile.width, toile.height); g.uniform1f(u.t, temps); g.uniform2f(u.m, ...vu.m);
    g.uniform3f(u.a, ...vu.a); g.uniform3f(u.b, ...vu.b); g.uniform3f(u.c, ...vu.c); g.uniform1f(u.clair, vu.clair);
    g.drawArrays(g.TRIANGLES, 0, 3);
  }
  // Une image sur deux suffit à un mouvement aussi lent, et laisse la place à la loupe.
  const tourne = ms => {
    image = 0;
    if (!visible || document.hidden) { avant = 0; return; }
    if (anime()) {
      if (++passe % 2) { const dt = avant ? Math.min(.1, (ms - avant) / 1000) : .033; avant = ms; temps += dt; glisse(.07); dessine(); }
      image = requestAnimationFrame(tourne);
    } else { glisse(1); dessine(); }
  };
  const reveille = () => { if (!image) image = requestAnimationFrame(tourne); };
  new ResizeObserver(taille).observe(toile);
  enVue(toile, () => { visible = true; reveille(); }, () => { visible = false; });
  document.addEventListener('visibilitychange', reveille);
  document.addEventListener('bulle:anim', reveille);
  toile.addEventListener('webglcontextlost', e => { e.preventDefault(); visible = false; toile.hidden = true; });
  toile.classList.add('pret');
  return {
    couleurs(a, b, c, clair) { but.a = rvb(a); but.b = rvb(b); but.c = rvb(c); but.clair = clair ? 1 : 0; reveille(); },
    regarde(x, y) { but.m = [x, y]; },
  };
}
