export const MASKS = /* glsl */ `
uniform sampler2D m1, m2, m3, mFar, mBiome, mSurface;
uniform vec4 uBox, uFar, uPlay;
float overgrown(vec2 q, float n) {
  vec2 d = max(max(uPlay.xy - q, q - uPlay.zw), 0.);
  return smoothstep(4., 25., length(d) + (n - .5) * 7.);
}
vec2 inBox(vec2 p) {
  return (p - uBox.xy) / (uBox.zw - uBox.xy);
}
float nearK(vec2 u) {
  vec2 e = min(u, 1.0 - u);
  return smoothstep(.0, .02, min(e.x, e.y));
}
`;
export const LAND = /* glsl */ `
uniform highp sampler2DArray tCol, tNor;
uniform sampler2D tRip;
uniform float uTime, uZoom, uSeaLevel;
uniform vec3 uEye;
varying vec3 vW;
varying vec3 vGN;
struct Ground {
  vec3 c;
  vec3 n;
  float r;
  float ao;
  float lit;
  vec3 glow;
};
struct Lay {
  vec3 c;
  float h;
  vec2 n;
  float r;
  float ao;
};
float lum(vec3 c) {
  return dot(c, vec3(.2126, .7152, .0722));
}
Lay take(int i, vec2 u, vec2 dx, vec2 dy, vec3 want, vec3 mean, float keep) {
  vec4 a = textureGrad(tCol, vec3(u, float(i)), dx, dy), b = textureGrad(tNor, vec3(u, float(i)), dx, dy);
  vec3 q = a.rgb / mean;
  return Lay(want * mix(vec3(lum(a.rgb) / lum(mean)), q, keep), a.a, b.rg * 2.0 - 1.0, b.b, b.a);
}
Lay blend(Lay a, Lay b, float m, float d) {
  if (m <= .001) return a;
  if (m >= .999) return b;
  float x = a.h + 1.0 - m, y = b.h + m, t = max(x, y) - d;
  x = max(x - t, 0.0);
  y = max(y - t, 0.0);
  float s = 1.0 / (x + y);
  x *= s;
  y *= s;
  return Lay(a.c * x + b.c * y, a.h * x + b.h * y, a.n * x + b.n * y, a.r * x + b.r * y, a.ao * x + b.ao * y);
}
// the same photo at two shifted places, mixed by height: no visible repeat
Lay lay(int i, vec2 p, float size, vec3 want, vec3 mean, float keep) {
  vec2 u = p / size, dx = dFdx(u), dy = dFdy(u);
  float k = vnoise(p / size * .43 + float(i) * 7.0) * 6.0, f = fract(k), l = floor(k);
  Lay a = take(i, u + sin(vec2(3.1, 7.3) * l) * 3.0, dx, dy, want, mean, keep);
  float w = smoothstep(.3, .7, f);
  if (w < .002) return a;
  Lay b = take(i, u + sin(vec2(3.1, 7.3) * (l + 1.0)) * 3.0, dx, dy, want, mean, keep);
  return blend(a, b, w, .25);
}
Lay rock(int i, vec3 p, vec3 n, float size, vec3 want, vec3 mean, out vec3 bump) {
  vec3 w = pow(abs(n), vec3(6.0));
  w /= w.x + w.y + w.z;
  Lay r = Lay(vec3(0), 0.0, vec2(0), 0.0, 0.0);
  bump = vec3(0);
  vec2 dx, dy, u;
  u = p.zy / size;
  dx = dFdx(u);
  dy = dFdy(u);
  if (w.x > .02) {
    Lay a = take(i, u * vec2(1, -1), dx, dy, want, mean, .4);
    r.c += a.c * w.x;
    r.h += a.h * w.x;
    r.r += a.r * w.x;
    r.ao += a.ao * w.x;
    bump += vec3(0, a.n.y, a.n.x) * w.x;
  }
  u = p.xz / size;
  dx = dFdx(u);
  dy = dFdy(u);
  if (w.y > .02) {
    Lay a = take(i, u, dx, dy, want, mean, .4);
    r.c += a.c * w.y;
    r.h += a.h * w.y;
    r.r += a.r * w.y;
    r.ao += a.ao * w.y;
    bump += vec3(a.n.x, 0, - a.n.y) * w.y;
  }
  u = p.xy / size;
  dx = dFdx(u);
  dy = dFdy(u);
  if (w.z > .02) {
    Lay a = take(i, u * vec2(1, -1), dx, dy, want, mean, .4);
    r.c += a.c * w.z;
    r.h += a.h * w.z;
    r.r += a.r * w.z;
    r.ao += a.ao * w.z;
    bump += vec3(a.n.x, a.n.y, 0) * w.z;
  }
  return r;
}
Ground ground(vec3 p, vec3 gn) {
  vec2 q = p.xz, u = inBox(q), v = (q - uFar.xy) / (uFar.zw - uFar.xy);
  float k = nearK(u);
  vec3 a = texture2D(m1, u).rgb, b = texture2D(m2, u).rgb, c = texture2D(m3, u).rgb, f = texture2D(mFar, v).rgb;
  vec2 fe = min(v, 1.0 - v);
  float fk = smoothstep(0.0, .02, min(fe.x, fe.y));
  float ws = mix(mix(8.0, f.r * 16.0 - 8.0, fk), a.r * 8.0 - 4.0, k), pv = mix(mix(8.0, f.g * 16.0 - 8.0,
    fk), a.g * 8.0 - 4.0, k), dirt = a.b * k, wood = mix(f.b * fk, b.r, k), rk = b.g * k, hill = b.b * k,
    graze = c.r * k;
  float n1 = vnoise(q / 9.0), n2 = vnoise(q / 31.0 + 9.0), n3 = vnoise(q / 2.3 + 3.0), n4 = vnoise(q * 1.9);
  float verge = overgrown(q, n3);
  pv = mix(pv, 2., verge);
  dirt *= 1. - verge;
  vec2 shift=vec2(vnoise(q*.29+15.),vnoise(q*.36+5.))-.5;
  vec2 soilUV = u + (shift*1.8+.25*(n4-.5))/(uBox.zw-uBox.xy);
  vec3 biome=texture2D(mBiome,soilUV).rgb;
  vec3 surface=texture2D(mSurface,soilUV).rgb;
  Ground G;
  G.glow=vec3(0);
  #ifdef DUNGEON
  vec3 bump;
  Lay cliff=rock(PHOTO_7,p,gn,3.6,vec3(.136,.142,.154)*(.65+.7*n3),vec3(.234,.144,.080),bump);
  Lay L=lay(PHOTO_6,q,3.8,vec3(.245,.248,.265),vec3(.199,.185,.149),.3);
  float wall=smoothstep(.1,.7,1.0-gn.y);
  bump=mix(vec3(L.n.x,0,-L.n.y),bump,wall);
  L=blend(L,cliff,wall,.35);
  float pools=smoothstep(.64,.82,n1*.45+n3*.45+n4*.1) * (1.0-wall);
  float dark=(1.0-smoothstep(1.75,5.0,p.y))*smoothstep(-6.0,-.1,p.y);
  dark*=1.0-smoothstep(.3,.85,b.g);
  G.c=L.c*(.65+.5*n1)*dark*(1.0-.55*pools);
  G.n=normalize(gn+bump*(1.0-.86*pools));
  G.r=mix(.68,.16,pools);
  G.ao=mix(.4,1.,L.ao);
  G.lit=0.;
  return G;
  #else
  #ifdef HAS_GRASS
  float dry = smoothstep(.50, .86, n1 * .5 + n2 * .5 + (n3 - .5) * .25 + hill * .5 + rk * .3 - .06);
  Lay L = lay(PHOTO_0, q, 2.0, vec3(.078, .100, .016), vec3(.317, .233, .100), .35);
  L.r = .9;
  if (dry > .01) L = blend(L, lay(PHOTO_1, q, 1.7, vec3(.128, .128, .043), vec3(.077, .044, .008), .25),
    dry * .85, .3);
  #else
  Lay L=lay(PHOTO_4,q,2.0,vec3(.32,.212,.123),vec3(.112,.093,.069),.3);
  #endif
  #ifdef HAS_FOREST_FLOOR
  float fm = smoothstep(.16, .62, wood + (n3 - .5) * .35) ;
  if (fm > .01) L = blend(L, lay(PHOTO_3, q, 2.5, vec3(.070, .054, .031), vec3(.146, .101, .055), .6), fm
    * .92, .3);
  #endif
  L.c *= .80 + .36 * n1;
  {
    float c1_ = vnoise(q / .62), c2_ = vnoise(q / 1.5 + 5.0);
    L.c *= mix(1.0, (.58 + .62 * c1_) * (.72 + .50 * c2_) * 1.12, .85) * mix(.72, 1.0, smoothstep(.3, .6, n3));
    L.c *= mix(vec3(.46, .62, .44), vec3(1.11, 1.10, .94), smoothstep(6.0, 60.0, distance(p, uEye) * uZoom));
  }
  L.c *= mix(vec3(1.0), vec3(1.10, 1.0, .82), smoothstep(.45, .8, n2));
  float dm = clamp(dirt * 1.15 + (n3 - .5) * .5 * step(.02, dirt) + smoothstep(.85, .05, pv) * (.25 + .55
    * n3), 0.0, 1.0);
  if (dm > .01) L = blend(L, lay(PHOTO_2, q, 2.0, vec3(.150, .114, .070), vec3(.279, .227, .129), .6), dm, .3);
  #ifdef HAS_DRY_EARTH
  float earth=smoothstep(.15,.9,biome.g+.34*(n3-.5))*k;
  if(earth>.01)
    L=blend(L,lay(PHOTO_2,q+shift*.28,2.8,vec3(.128,.073,.032)*(.68+.65*n1),vec3(.279,.227,.129),.43),earth,.35);
  #endif
  #ifdef HAS_SWAMP
  float bog=smoothstep(.09,.79,biome.b+.15*(n4-.5))*k;
  if(bog>.01) {
    Lay mud=lay(PHOTO_4,q,1.9,vec3(.050,.055,.021),vec3(.112,.093,.069),.5);
    mud.r=mix(.64,.09,smoothstep(.36,.58,n3*.6+mud.h*.4));
    L=blend(L,mud,bog,.31);
  }
  #endif
  float slope = 1.0 - gn.y;
  vec3 bump = vec3(L.n.x, 0, - L.n.y);
  float hm = clamp(hill * smoothstep(.02, .16, slope) * 1.4 + (n3 - .5) * .3 * step(.02, hill), 0.0, 1.0);
  if (hm > .01) {
    L = blend(L, lay(PHOTO_8, q, 3.0, vec3(.172, .132, .084), vec3(.148, .081, .029), .4), hm, .3);
  }
  bump = vec3(L.n.x, 0, - L.n.y);
  float rm = clamp(rk * 1.3 * smoothstep(.05, .2, slope) + smoothstep(.30, .5, slope) * step(ws * -1.0,
    -1.0) * (1.0 - smoothstep(.08, .35, hill)) + (1.0 - k) * smoothstep(.10, .30, slope + smoothstep(90.0,
    170.0, p.y) * .12), 0.0, 1.0);
  rm = smoothstep(.15, .75, rm + (n3 - .5) * .4);
  if (rm > .01) {
    vec3 bb;
    Lay r = rock(PHOTO_7, p, gn, 4.0, vec3(.235, .222, .200) * (.8 + .4 * vnoise(vec2(p.y * .8, n2 * 3.0))),
      vec3(.234, .144, .080), bb);
    L = blend(L, r, rm, .3);
    bump = mix(bump, bb * 1.5, rm);
  }
  // the bank: wet earth, then the stones of the bed
  float bm = smoothstep(.75, .12, ws + (n3 - .5) * .55 + (n4 - .5) * .25) * smoothstep(8.0, 3.0, abs(p.y));
  if (bm > .01) {
    L = blend(L, lay(PHOTO_4, q, 1.8, vec3(.098, .078, .052), vec3(.112, .093, .069), .6), bm, .3);
    bump = vec3(L.n.x, 0, - L.n.y);
  }
  float sm = smoothstep(.12, - .35, ws + (n4 - .5) * .3);
  if (sm > .01) {
    #ifdef DESERT
    L = blend(L, lay(PHOTO_4, q, 3.4, vec3(.205, .150, .088) * (.7 + .5 * n1), vec3(.112, .093, .069), .2), sm, .3);
    bump = vec3(L.n.x, 0, - L.n.y) * .4;
    #else
    L = blend(L, lay(PHOTO_5, q, 2.0, vec3(.190, .170, .128), vec3(.194, .152, .104), .7), sm, .3);
    bump = vec3(L.n.x, 0, - L.n.y) * 1.4;
    #endif
  }
  #ifdef HAS_SAND
  float sand=biome.r*k;
  #ifdef COAST
  if(ws<0.0) sand*=smoothstep(-.8,.1,ws);
  #endif
  #ifdef DESERT
  sand=max(1.-k,sand*(1.-surface.b*.22));
  if(biome.r<.5 && biome.g<.5) L.c*=vec3(.65,.78,.64);
  #endif
  #ifdef COAST
  sand=max(sand,smoothstep(3.5,.4,ws+n1-.5)*smoothstep(-1.7,-.35,ws));
  #endif
  sand=smoothstep(.09,.78,sand+.22*(n3-.5));
  if(sand>.005) {
    Lay s=lay(PHOTO_4,q,1.3,vec3(.38,.254,.126),vec3(.112,.093,.069),.11);
    float phase=dot(q,vec2(17.,7.))+n3*11.+n1*38.+n4*.82;
    float ridge=sin(phase)+.27*sin(phase*2.);
    float amp=(1.-smoothstep(.5,3.,fwidth(phase)))*(.45+.55*n1);
    s.c=mix(vec3(.359,.208,.089),s.c,.35)*(.61+.38*n1+.2*n2+.1*n4+amp*ridge*.044);
    s.n=s.n*.25+vec2(.082,-.04)*amp*cos(phase);
    s.r=.85;
    L=blend(L,s,sand,.4);
    bump=mix(bump,vec3(s.n.x,0.,-s.n.y),sand);
  }
  #endif
  #ifdef HAS_ASH
  float ash=smoothstep(.12,.77,surface.g+.38*(n3-.5)+.6*hill);
  L.c=mix(L.c,L.c*vec3(.67,.56,.55),hill);
  L.c=mix(L.c,vec3(.046,.037,.034)*(.58+n4)*(.3+L.h),ash);
  float lava=texture2D(uVis,soilUV).a;
  float seam = smoothstep(.28, .96, lava + .57 * (n3 - .5) + .62 * (L.h - .5));
  // plates of crust that drift on the melt, cracks between them, open pools
  vec2 drift = vec2(.045, .028) * uTime;
  vec2 melt = q * .42 + 1.15 * vec2(vnoise(q * .23 + drift), vnoise(q * .23 + 9. - drift));
  float stream = vnoise(melt) * .58 + vnoise(melt * 2.7 + drift) * .28 + vnoise(melt * 6.3 - drift) * .14;
  float away = abs(stream - .47);
  float cracks = 1. - smoothstep(.004, .030, away);
  float open = smoothstep(.61, .82, stream);
  float hot = seam * max(cracks * (.45 + .55 * n2), open * (.72 + .28 * vnoise(melt * 9. + drift * 5.)));
  L.c = mix(L.c, vec3(.015, .011, .010) * (.6 + .9 * n4), seam);
  L.r = mix(L.r, .92, seam);
  G.glow = seam * vec3(.13, .0075, .0) * exp(-26. * away) * (.5 + n3) + vec3(1.05, .085, .001) * hot
    + vec3(1.5, .46, .03) * pow(hot, 6.);
  #endif
  #if defined(HAS_PAVED_ROAD) || defined(HAS_COBBLES)
  // paving
  float cm = smoothstep(.22, - .22, pv + (n3 - .5) * .30 + (n4 - .5) * .22) * step(- .15, ws + step(p.y,
    - 9.0));
  if (cm > .01) {
    Lay cb = lay(PHOTO_6, q, 3.1, vec3(.225, .212, .190) * (.86 + .28 * n1), vec3(.199, .185, .149), .8);
    cb.c *= mix(.68, 1.05, smoothstep(.12, .5, cb.h));
    cb.c = mix(cb.c, vec3(.085, .083, .042), smoothstep(.38, .12, cb.h) * smoothstep(.35, .75, n1 * .6 + n3
      * .4) * .75);
    cb.h = cb.h * .5 + .5;
    L = blend(L, cb, cm, .25);
    bump = mix(bump, vec3(L.n.x, 0, - L.n.y) * 1.35, cm);
  }
  #endif
  #ifndef DESERT
  {
    vec2 bd = max(max(uBox.xy - q, q - uBox.zw), 0.0);
    float o = smoothstep(0.0, 70.0, length(bd) + (n2 - .5) * 20.0);
    if (o > .004) {
      float a1 = vnoise(q / 23.0), a2 = vnoise(q / 7.3 + 3.0), a3 = vnoise(q / 61.0 + 7.0), a4 = vnoise(q
        / 3.1), e = 2.5;
      float woods = smoothstep(.30, .52, a3 * .55 + a1 * .45 + .22 - slope * .55 - smoothstep(95.0, 150.0,
        p.y) * .7);
      woods *= smoothstep(.28, .44, a1 * .6 + a3 * .5 + a2 * .12);
      vec3 crown = mix(vec3(.013, .024, .012), vec3(.050, .070, .026), a2 * .6 + a4 * .4 + a1 * .35 - .25);
      float bare = rm * (1.0 - woods);
      L.c = mix(L.c, vec3(.080, .094, .024) * (.65 + .7 * a1) * (.8 + .4 * a2), o * .75 * (1.0 - bare));
      L.c = mix(L.c, crown, woods * o);
      vec2 qs = q + p.y * vec2(.75, -.65);
      float s1 = vnoise(qs / 31.0 + 4.0), s2 = vnoise(qs / 9.0 + 8.0), s3 = vnoise(qs / 3.3),
        beds = vnoise(vec2(p.y * .13 + s1 * 2.5, a3 * 5.0));
      L.c = mix(L.c, vec3(.185, .180, .175) * (.38 + .62 * beds + .5 * s2) * (.72 + .5 * s3), bare * o * .92);
      float white = o * smoothstep(118.0, 178.0, p.y + (s1 - .5) * 90.0 + (s2 - .5) * 30.0) * smoothstep(.74,
        .86, gn.y + (s1 - .5) * .26 + (s2 - .5) * .24);
      L.c = mix(L.c, vec3(.60, .64, .70), white);
      L.r = mix(L.r, .8, white);
      vec2 g1 = vec2(vnoise((q + vec2(e, 0)) / 7.3 + 3.0), vnoise((q + vec2(0, e)) / 7.3 + 3.0)) - a2,
        g2 = vec2(vnoise((q + vec2(6.0, 0)) / 23.0), vnoise((q + vec2(0, 6.0)) / 23.0)) - a1;
      float fw = 1.0 / (1.0 + length(fwidth(q)) * .9);
      bump += (vec3(- g1.x, 0.0, - g1.y) * mix(1.0, 1.8, woods) - vec3(g2.x, 0.0, g2.y) * .8) * o * fw;
      L.ao = mix(L.ao, .5 + .5 * a2, woods * o);
      L.r = mix(L.r, .95, o);
    }
  }
  #endif
  float wet = smoothstep(.55, .02, ws) * step(p.y, .1) * smoothstep(-.55, -1.05, p.y);
  wet = max(wet, step(p.y, uSeaLevel) * (1. - smoothstep(.1, 1.8, ws)));
  G.c = L.c * mix(1.0, .62, wet);
  G.r = mix(clamp(L.r, .35, 1.0), .30, wet * .75);
  G.ao = mix(1.0, L.ao, .6);
  G.n = normalize(gn + bump * vec3(1.0) * .95);
  #if !defined(DESERT) && !defined(HIGHLAND)
  float snow = smoothstep(11.0, 15.0, p.y + n3 * 3.0) * smoothstep(.75, .93, G.n.y) * smoothstep(.2, .7,
    G.n.y - G.n.z * .5) * rk;
  G.c = mix(G.c, vec3(.72, .76, .82), snow);
  #endif
  // light bundled by the waves on the bed
  G.lit = 0.0;
  if (p.y < uSeaLevel && ws < 1.) {
    vec2 w = q * .33 + vec2(vnoise(q * .7 + uTime * .3), vnoise(q * .7 + 9.0 - uTime * .27)) * .12;
    float x = texture2D(tRip, w + uTime * vec2(.013, .021)).b, y = texture2D(tRip, w * 1.31 - uTime
      * vec2(.017, .011)).b;
    G.lit = (pow(1.0 - abs(x + y - 1.0), 9.0) * 2.6 - .7) * smoothstep(0.0, .3, uSeaLevel - p.y)
      * smoothstep(3.0, .4, uSeaLevel - p.y) * mix(1., .2, smoothstep(.015, .09, length(fwidth(q))));
  }
  #ifdef HAS_SNOW
  G.c=mix(G.c,vec3(.76,.8,.87),smoothstep(.5,.89,gn.y));
  #endif
  return G;
  #endif
}
`;
