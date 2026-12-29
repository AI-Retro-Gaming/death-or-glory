import * as THREE from 'three';
import { VIS, NOISE } from './gl.js';
import { MASKS } from './layers.js';
import { sway } from './flora.js';
import { Sight } from './lod.js';
/** Generate progressively thinned blade ribbons in visible meadow patches. */
export function grass(world, land) {
  const group = new THREE.Group();
  // the meadow: every blade a bent ribbon, placed on the graphics card. Each square of 3 m has the same ranked
  // blades at any distance;
  // beyond DENSE metres the last ranks sink into the ground one after the other and the rest grow wider, up to
  // END where the meadow is only a picture on the ground
  const blade = (seg) => {
    const g = new THREE.InstancedBufferGeometry(),
      v = [],
      i = [];
    for (let s = 0; s < seg; s++) v.push(-1, s / seg, 0, 1, s / seg, 0);
    v.push(0, 1, 0);
    for (let s = 0; s < seg - 1; s++) i.push(s * 2, s * 2 + 1, s * 2 + 3, s * 2, s * 2 + 3, s * 2 + 2);
    i.push(seg * 2 - 2, seg * 2 - 1, seg * 2);
    g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(v), 3));
    g.setAttribute('normal', new THREE.BufferAttribute(new Float32Array(v.length), 3));
    g.setIndex(i);
    g.boundingSphere = new THREE.Sphere(new THREE.Vector3(), 1e6);
    return g;
  };
  const TILE_M = 3,
    SIDE = 78,
    BLADES = SIDE * SIDE,
    DENSE = 9,
    THIN = 1.52,
    END0 = 88,
    END = 128,
    part = (q) => Math.min(1, Math.pow(DENSE / Math.max(q, 0.1), THIN));
  const RINGS = [
    [0, 6],
    [12, 6],
    [16, 4],
    [22, 3],
    [30, 3],
    [41, 2],
    [57, 2],
    [80, 2],
  ].map(([from, seg]) => ({ from, seg, share: Math.min(1, part(from) * 1.02) }));
  const G = RINGS.map((R) => {
    const g = blade(R.seg),
      N = Math.ceil(BLADES * R.share),
      max = 1400,
      A = new THREE.InstancedBufferAttribute(new Float32Array(max * 2), 2, false, N);
    A.setUsage(THREE.DynamicDrawUsage);
    g.setAttribute('aTile', A);
    g.instanceCount = 0;
    R.count = { value: new THREE.Vector3(N, 1, 1) };
    const m = new THREE.MeshStandardMaterial({ side: THREE.DoubleSide, roughness: 0.55, metalness: 0 });
    m.defines = { THROUGH: 1, SIDE, ...m.defines };
    m.onBeforeCompile = (s) => {
      Object.assign(s.uniforms, land.U, {
        tH: { value: land.height },
        uHS: { value: land.hsize },
        uTile: { value: TILE_M },
        uCount: R.count,
        SEG: { value: R.seg },
      });
      s.vertexShader = s.vertexShader
        .replace(
          '#include <common>',
          `
#include <common>
attribute vec2 aTile;
uniform sampler2D tH;
uniform vec2 uHS;
uniform float uTile;
uniform int SEG;
uniform vec3 uCount;
varying vec4 vB;
varying vec3 vCol;
varying vec3 vP;
varying vec3 vF;
` +
            MASKS +
            NOISE +
            sway +
            /* glsl */ `
vec4 landAt(vec2 p) {
  vec2 g = (p - uBox.xy) * 2.0;
  vec2 i = floor(g), f = g - i;
  ivec2 k = ivec2(clamp(i, vec2(0), uHS - 2.0));
  vec4 a = texelFetch(tH, k, 0), b = texelFetch(tH, k + ivec2(1, 0), 0), c = texelFetch(tH, k + ivec2(0, 1),
    0), d = texelFetch(tH, k + 1, 0);
  return f.x + f.y < 1.0 ? a + (b - a) * f.x + (c - a) * f.y : d + (c - d) * (1.0 - f.x) + (b - d) * (1.0
    - f.y);
}
`,
        )
        .replace(
          '#include <beginnormal_vertex>',
          /* glsl */ `
int nr = gl_InstanceID % int(uCount.x + .5);
float rank = (float(nr) + .5) / float(SIDE * SIDE);
vec2 key = vec2(float(nr % 97), float(nr / 97)) + aTile * 7.31;
vec2 r0 = h22(key), r1 = h22(key + 17.3), r2 = h22(key + 41.9);
vec2 p = aTile + fract(float(nr) * vec2(.7548777, .5698403) + h22(aTile + 3.7) + (r0 - .5) * 1.1
  / sqrt(float(nr) + 1.0)) * uTile;
// the first blades of the order already cover the square evenly
// clumps: neighbours lean and grow alike
vec2 cq = p / .62, ci = floor(cq);
float best = 9.0;
vec2 cid = ci;
for (int y = -1; y <= 1; y ++) for (int x = -1; x <= 1; x ++) {
  vec2 c = ci + vec2(x, y), o = c + h22(c) - cq;
  float d = dot(o, o);
  if (d < best) {
    best = d;
    cid = c;
  }
}
vec2 c0 = h22(cid + 5.1), c1 = h22(cid + 23.7);
vec2 toC = cid + h22(cid) - cq;
float few = smoothstep(1.1, 1.75, uCount.y);
p += toC * .62 * (.16 + .60 * few) * r2.x;
// fewer blades stand in tufts
vec2 bu = inBox(p);
vec3 a1 = texture2D(m1, bu).rgb, a2 = texture2D(m2, bu).rgb, a3 = texture2D(m3, bu).rgb;
float ws = a1.r * 8.0 - 4.0, pv = a1.g * 8.0 - 4.0;
vec4 gd = landAt(p);
vec3 gnv = normalize(vec3(gd.y, sqrt(max(.02, 1.0 - gd.y * gd.y - gd.z * gd.z)), gd.z));
float v1 = vnoise(p / 9.0), v2 = vnoise(p / 31.0 + 9.0), v3 = vnoise(p / 2.3 + 3.0);
float verge = overgrown(p, v3);
pv = mix(pv, 2., verge);
a1.b *= 1. - verge;
float dens = smoothstep(.22, .75, ws + (v3 - .5) * .3) * smoothstep(.05, .42, pv + (v3 - .5) * .3) * (1.0
  - smoothstep(.12, .5, a1.b + (v3 - .5) * .3 * step(.02, a1.b))) * (1.0 - .78 * smoothstep(.25, .7, a2.r))
  * (1.0 - smoothstep(.2, .55, a2.g * smoothstep(.95, .85, gnv.y))) * (1.0 - .75 * a2.b) * smoothstep(.58,
  .72, gnv.y) * step(0.0, min(min(bu.x, bu.y), min(1.0 - bu.x, 1.0 - bu.y)));
vec3 biome = texture2D(mBiome,bu).rgb;
float sand = biome.r, barren = texture2D(mSurface,bu).g;
dens *= (1.0 - smoothstep(.12,.76,sand)) * (1.0 - .8 * biome.g) * (1.0 - barren);
float q = distance(vec3(p.x, gd.x, p.y), uEye) * uZoom, thin = min(1.0, pow(${DENSE.toFixed(1)} / q,
  ${THIN})), up = clamp((thin * uCount.z - rank) / (.22 * thin * uCount.z) + (q < ${DENSE.toFixed(1)} ? 1.0
  : 0.0), 0.0, 1.0) * (1.0 - smoothstep(${END0.toFixed(1)}, ${END.toFixed(1)}, q));
float spare = 1.0 - smoothstep(.25, .85, dens);
float keep = dens * mix(1.0, 3.4 * smoothstep(.17, .015, best), spare);
bool on = r1.x < keep && up > .02;
spare = max(spare, few * .75);
float dry = smoothstep(.50, .86, v1 * .5 + v2 * .5 + (v3 - .5) * .25 + a2.b * .5 - .06),
  lush = smoothstep(.45, .75, v3 * .5 + v1 * .5);
float tall = smoothstep(.52, .80, vnoise(p / 4.3 + 21.0) * .6 + vnoise(p / 1.3 + 3.0) * .4) * (1.0 - a3.r);
float Hb = mix(.075, .25, r1.y * r1.y * .5 + c0.x * .5) * mix(.8, 1.4, lush) * (1.0 + .35 * smoothstep(30.0,
  85.0, q) * c0.x) * (1.0 + 1.1 * tall) * mix(1.0, .42, a3.r) * (1.0 + .5 * smoothstep(2.2, .5, ws) * c0.y)
  * mix(1.0, .75, smoothstep(.8, .2, pv)), W = max(mix(.00255, .0051, r2.y) * .92 * pow(thin, -.405) * (1.0
  + .5 * lush), q * .00032 * (.7 + .6 * r2.y)) * uCount.y * mix(1.0, .62, spare);
Hb *= mix(.25, 1.0, up);
W *= sqrt(up);
bool bloom = h21(cid + 71.0) > .93 && r1.y > .76 && a3.r < .5;
if (bloom) {
  Hb *= 1.25;
  W *= .7;
}
float fa = mix(c1.x, r2.y, .55) * 6.2831853;
float gg = mix(.35, gust(p, uTime), uWind);
vec2 face = normalize(vec2(cos(fa), sin(fa)) + vec2(.78, .62) * (gg - .35) * 1.5);
float tilt = mix(.25, .85, r2.x * .6 + c1.y * .4) + (gg - .35) * .55 + sin(uTime * 2.6 + r1.y * 20.0 + p.x)
  * .035 * uWind;
if (bloom) tilt *= .45;
vec3 fw = vec3(face.x, 0, face.y), sd = vec3(- face.y, 0, face.x), tip = vec3(0, cos(tilt), 0) + fw * sin(tilt);
tip *= Hb;
float t = position.y;
bool head = bloom && t > .6;
if (bloom) t = t < .6 ? t * (SEG > 3 ? 1.96 : SEG > 2 ? 2.94 : 1.9) : 1.0;
vec3 P1 = vec3(0, Hb * .42, 0), P2 = mix(vec3(0, Hb * .85, 0), tip, .45) + vec3(0, Hb * .12, 0);
float it = 1.0 - t;
vec3 cv = P1 * 3.0 * it * it * t + P2 * 3.0 * it * t * t + tip * t * t * t, dv = normalize(P1 * 3.0 * it
  * it + (P2 - P1) * 6.0 * it * t + (tip - P2) * 3.0 * t * t + vec3(0, 1e-4, 0));
float w = W * (1.0 - pow(t, 1.5) * .94) * (.8 + .5 * min(t * 4.0, 1.0));
if (bloom) w = W * .5;
vec3 bn = normalize(cross(sd, dv));
vec3 root = vec3(p.x, gd.x - .012, p.y);
vec3 wp = root + cv + sd * position.x * w;
vec3 toEye = normalize(uEye - wp);
float edge = 1.0 - abs(dot(bn, toEye));
wp += normalize(cross(toEye, dv) + 1e-5) * position.x * sign(dot(cross(toEye, dv), sd) + 1e-5) * w * edge
  * edge * .8;
vF = vec3(0);
if (head) {
  vec3 nf = normalize(vec3(0, .75, 0) + fw * .35 + toEye * .3);
  vec3 ax = normalize(cross(sd, nf));
  vec2 hp = position.y > .99 ? vec2(0, 1) : SEG < 5 ? vec2(position.x * .95, -.6) : position.y > .8
    ? vec2(position.x, .15) : vec2(position.x * .62, -.85);
  wp = root + tip + (sd * hp.x + ax * hp.y) * (.0085 + .0045 * r2.x) * pow(thin, -.405) * up;
  bn = nf;
  vF = vec3(hp, 1.0);
}
if (! on) wp = vec3(0, -1e4, 0);
vec3 rn = normalize(bn * sign(bn.y + 1e-4) + sd * position.x * .55);
vec3 objectNormal = normalize(mix(rn, gnv, clamp(.36 + q * .006, 0.0, .72)));
dry=max(dry,clamp(sand + biome.g,0.0,1.0));
dry = max(dry, tall * .55 * c1.y);
vec3 lo = mix(vec3(.030, .052, .010), vec3(.060, .058, .018), dry), hi = mix(vec3(.112, .178, .020),
  vec3(.230, .198, .052), dry);
hi = mix(hi, vec3(.158, .188, .028), c0.x * .6);
float gap = smoothstep(.55, .12, best);
hi *= (.72 + .40 * r2.x) * (.56 + .84 * c1.x) * (.62 + .46 * gap) * (.74 + .5 * v3);
lo *= .55 + .5 * gap;
if (r2.y > .94) hi = vec3(.27, .23, .10);
hi *= mix(vec3(1.0), vec3(1.10, 1.0, .82), smoothstep(.45, .8, v2));
lo = mix(lo, hi * vec3(.62, .58, .50), spare * .8);
vCol = mix(lo, hi, pow(t, .8));
if (head) vCol = c1.x > .5 ? vec3(.70, .69, .62) : c1.x > .14 ? vec3(.74, .50, .05) : vec3(.20, .15, .42);
vB = vec4(t, q, r1.y, spare);
vP = wp;
`,
        )
        .replace('#include <begin_vertex>', 'vec3 transformed = wp;');
      s.fragmentShader = s.fragmentShader
        .replace(
          '#include <common>',
          `
#include <common>
varying vec4 vB;
varying vec3 vCol;
varying vec3 vP;
varying vec3 vF;
` + VIS,
        )
        .replace(
          '#include <color_fragment>',
          `
diffuseColor.rgb = vCol;
if (vF.z > .98) diffuseColor.rgb = mix(vec3(.62, .36, .03), vCol, smoothstep(.28, .40, length(vF.xy)));
float ao = mix(mix(.30, .72, vB.w), 1.0, smoothstep(0.0, .75, vB.x));
ao = mix(ao, ao * .5 + .42, smoothstep(30.0, 90.0, vB.y));
gVis = landVis(vP.xz) * ao;
gSpecVis = ao * .28 * (1.0 - smoothstep(10.0, 60.0, vB.y) * .7);
gThrough = vCol * vec3(1.3, 1.35, .5) * ao * .85;
gSun = mix(.55, 1.0, ao);
`,
        )
        .replace(
          '#include <normal_fragment_begin>',
          `
vec3 normal = normalize(vNormal);
vec3 nonPerturbedNormal = normal;
`,
        );
    };
    const mesh = new THREE.Mesh(g, m);
    mesh.receiveShadow = true;
    mesh.frustumCulled = false;
    group.add(mesh);
    return { ...R, g, A, N, max, mesh };
  });
  // which squares of the meadow can hold grass at all
  const [bx0, bz0, bx1, bz1] = world.mask;
  const [left, top, right, bottom] = world.bounds.map((x) => x * 4);
  const outside = (x, z) => x < left || z < top || x > right || z > bottom;
  const sq = [];
  {
    for (let z = bz0; z < bz1; z += TILE_M)
      for (let x = bx0; x < bx1; x += TILE_M) {
        let y = -9,
          ok = false;
        for (const [u, v] of [
          [0, 0],
          [1, 0],
          [0, 1],
          [1, 1],
          [0.5, 0.5],
        ]) {
          const X = x + u * TILE_M,
            Z = z + v * TILE_M;
          y = Math.max(y, land.floor(X, Z));
          if (land.water(X, Z) > 0.2 && (land.paved(X, Z) > 0 || outside(X, Z)) && land.bare(X, Z) < 0.82) ok = true;
        }
        if (ok) sq.push([x, z, y]);
      }
  }

  const sight = new Sight();
  let prev, density;
  function update(cam, eye, zoom, amount) {
    if (!sight.set(cam, world.water.level) && prev === zoom && density === amount) return;
    prev = zoom;
    density = amount;
    G.forEach((R) => {
      R.c = 0;
    });
    const r = TILE_M * 0.75;
    for (const s of sq) {
      const dx = s[0] + 1.5 - eye.x,
        dy = s[2] - eye.y,
        dz = s[1] + 1.5 - eye.z,
        q = Math.max(0, Math.sqrt(dx * dx + dy * dy + dz * dz) - r) * zoom;
      if (q > END || !sight.sees(s[0] + 1.5, s[2], s[1] + 1.5, r + 0.4)) continue;
      let i = G.length - 1;
      while (i && q < G[i].from) i--;
      const R = G[i];
      if (R.c >= R.max) continue;
      R.A.array[R.c * 2] = s[0];
      R.A.array[R.c * 2 + 1] = s[1];
      R.c++;
    }
    for (const R of G) {
      const per = Math.max(24, Math.ceil(R.N * amount));
      if (R.per !== per) {
        if (R.per) R.g.dispose();
        R.per = per;
        R.count.value.set(per, Math.min(1.7, 1 / Math.sqrt(amount)), amount);
        R.A = new THREE.InstancedBufferAttribute(R.A.array, 2, false, per);
        R.A.setUsage(THREE.DynamicDrawUsage);
        R.g.setAttribute('aTile', R.A);
      }
      R.g._maxInstanceCount = undefined;
      R.g.instanceCount = R.c * per;
      R.A.clearUpdateRanges();
      R.A.addUpdateRange(0, R.c * 2);
      R.A.needsUpdate = R.c > 0;
      R.mesh.visible = R.c > 0;
    }
  }
  return { group, update };
}
