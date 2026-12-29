import { floodHeight } from './flood.js';
import * as THREE from 'three';
import { MASKS } from './layers.js';
import { VIS, NOISE } from './gl.js';

const RISE = `
uniform sampler2D tFl;
uniform vec4 uFl;
uniform float uLevel,uTime;
vec4 flood(vec2 p) {
  return texture2D(tFl,(p+.5)/vec2(textureSize(tFl,0)));
}
float swell(vec2 p) {
  #ifdef SEA
  return
    .19*sin(dot(p,vec2(.38,.17))+1.23*sin(p.y*.17+p.x*.053)-uTime*1.56)
    +.105*sin(dot(p,vec2(-.25,.62))+1.8*cos(p.x*.155)-uTime*1.98)
  +.043*sin(dot(p,vec2(.97,.61))-uTime*2.5);
  #else
  return 0.;
  #endif
}
float rise(vec2 p) {
  float water=uLevel+swell(p);
  if(uFl.x<=0. || any(lessThanEqual(p,vec2(0.)))
    || any(greaterThanEqual(p,vec2(textureSize(tFl,0))-1.))) return water;
  vec4 a=flood(p);
  float t=uFl.x-a.r;
  return water+(a.g-uFl.y*2.6-water)*smoothstep(0.,1.3,t)*(1.-smoothstep(.55,1.,uFl.y))
  +.42*exp(-pow(abs(t-.9)/.55,2.))*smoothstep(water,.6,a.g)*uFl.z;
}
`;

function grid(w, level, sea) {
  const axis = (size) => {
    const extent = (size + 1) * 4;
    const a = Array.from({ length: extent + 1 }, (_, i) => i);
    const edge = [];
    if (sea) for (let d = 1; d < 450; d += 1 + d * 0.036) edge.push(d);
    edge.push(1850);
    return [...edge.map((v) => -v).reverse(), ...a, ...edge.map((v) => extent + v)];
  };
  const xs = axis(w.w),
    zs = axis(w.h);
  const g = new THREE.PlaneGeometry(1, 1, xs.length - 1, zs.length - 1);
  g.rotateX(-Math.PI / 2);
  let i = 0;
  for (const z of zs) for (const x of xs) g.attributes.position.setXYZ(i++, x, level, z);
  return g;
}

/** Build the surface and expose matching CPU queries for waves and floodwater. */
export function makeWater(world, land, pic, { uSun, uSkyLight }) {
  const sea = world.water.kind === 'sea',
    base = world.water.level;
  const g = grid(world, base, sea);
  const none = new THREE.DataTexture(new Float32Array([99, base, 0, 1]), 1, 1, THREE.RGBAFormat, THREE.FloatType);
  none.needsUpdate = true;
  const U = {
    ...land.U,
    uLevel: { value: base },
    uSun,
    uSkyLight,
    tFlow: { value: land.flow },
    tScene: { value: null },
    tDepth: { value: null },
    tRefl: { value: null },
    uRefl: { value: new THREE.Matrix4() },
    uPI: pic.u.uPI,
    uCW: pic.u.uCW,
    uEyeW: pic.u.uEye,
    uPx: pic.u.uPx,
    uFilled: pic.u.uFilled,
    tFl: { value: none },
    uFl: { value: new THREE.Vector4(-1, 0, 0, 0) },
  }; // tFl: arrival, height, direction; uFl: time since the dam broke, ebb, mud
  const m = new THREE.MeshStandardMaterial({ color: 0x000000, roughness: 0.09, metalness: 0 });

  if (sea) m.defines.SEA = 1;
  m.depthTest = false;
  m.depthWrite = false;
  m.onBeforeCompile = (s) => {
    Object.assign(s.uniforms, U);
    s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nvarying vec3 vW;' + RISE).replace(
      '#include <begin_vertex>',
      `
#include <begin_vertex>
transformed.y = rise(position.xz);
vW = transformed;
`,
    );
    s.fragmentShader = s.fragmentShader
      .replace(
        '#include <common>',
        '#include <common>\n' +
          MASKS +
          VIS +
          NOISE +
          RISE +
          /* glsl */ `
uniform sampler2D tFlow, tScene, tDepth, tRefl, tRip;
uniform mat4 uRefl, uPI, uCW;
uniform vec3 uEyeW, uSun, uSkyLight;
uniform vec2 uPx, uFilled;
varying vec3 vW;
vec3 behind(vec2 u) {
  vec4 p = uPI * vec4(u * 2.0 - 1.0, texture2D(tDepth, u).r * 2.0 - 1.0, 1.0);
  return (uCW * vec4(p.xyz / p.w, 1.0)).xyz;
}
float smear(vec2 p, vec2 a, vec2 f, float t, float s, float len) {
  float u = fract(t), v = fract(t + .5), x = 0.0, y = 0.0;
  for (int i = -3; i <= 3; i ++) {
    vec2 q = p + a * float(i) * len;
    x += vnoise((q - f * u) * s);
    y += vnoise((q - f * v) * s + 7.3);
  }
  return mix(x, y, abs(u * 2.0 - 1.0)) / 7.0;
}
float cells_(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  float d = 1.0, e = 1.0;
  for (int y = -1; y <= 1; y ++) for (int x = -1; x <= 1; x ++) {
    vec2 g = vec2(x, y), o = g + h22(i + g) - f;
    float q = dot(o, o);
    if (q < d) {
      e = d;
      d = q;
    }
    else if (q < e) e = q;
  }
  return 1.0 - smoothstep(.02, .26, sqrt(e) - sqrt(d));
}
float web(vec2 p, vec2 f, float t) {
  float u = fract(t), v = fract(t + .5), k = abs(u * 2.0 - 1.0);
  vec2 a = p - f * u, b = p - f * v;
  vec2 w = vec2(vnoise(p * 1.7), vnoise(p * 1.7 + 5.0)) * .35;
  return mix(cells_((a + w) * 3.1) * .6 + cells_((a + w) * 7.7) * .4, cells_((b + w) * 3.1 + 4.0) * .6
    + cells_((b + w) * 7.7 + 4.0) * .4, k);
}
// ripples of a size s; every size lies turned another way, or their repeats would stand in rows
vec3 rip(vec2 p, vec2 f, float t, float s, mat2 turn) {
  float a = fract(t), b = fract(t + .5);
  vec2 q = turn * p / s, g = turn * f / s;
  vec3 r = mix(texture2D(tRip, q - g * a).rgb, texture2D(tRip, q + .37 - g * b).rgb, abs(a * 2.0 - 1.0)) - .5;
  return vec3(r.xy * turn, r.z);
}
`,
      )
      .replace(
        '#include <map_fragment>',
        /* glsl */ `
vec2 su = gl_FragCoord.xy * uPx;
// the ground ends a little before the horizon, and the air is laid over things that have a depth only
if (texture2D(tDepth, su).r >= 1.0) discard;
vec3 bed = behind(su), ray = normalize(vW - uEyeW);
if (dot(bed - vW, ray) < 0.0) discard;
vec2 bu = inBox(vW.xz);
float nk = nearK(bu);
// a flood shows its new water, which rises above the old one, only behind its front
vec2 front = uFl.x > 0. ? flood(vW.xz).rg : vec2(99., uLevel);
bool inland = nk > .99 && texture2D(m1, bu).r > .83;
if (front.r > uFl.x && (inland || front.r < 60. && front.g > uLevel + .2)) discard;
vec3 fl = mix(vec3(.02, .4, .9), texture2D(tFlow, bu).rgb, nk);
vec2 flow = normalize(fl.rg * 2.0 - 1.0 + 1e-4) * fl.b;
float deep = vW.y - bed.y, quick = smoothstep(.35, .95, fl.b), age = -1.0, over = 0.0;
vec2 slope = vec2(0.0);
if (uFl.x > 0.0) {
  vec4 A = flood(vW.xz);
  age = uFl.x - A.r;
  over = smoothstep(0.0, 1.0, age) * uFl.z;
  flow = mix(flow, A.ba * (1.0 - uFl.y), over * .85);
  quick = mix(quick, 1.0, over);
  float y = rise(vW.xz);
  slope = vec2(rise(vW.xz + vec2(.7, 0)) - y, rise(vW.xz + vec2(0, .7)) - y) / .7;
}
vec2 fv = flow * 2.6;
vec3 r1 = rip(vW.xz, fv, uTime * .25, 3.1, mat2(.92, .39, -.39, .92)),
  r2 = rip(vW.xz + 5.0, fv * 1.3, uTime * .37 + .3, 1.15, mat2(.42, .91, -.91, .42)),
  r3 = rip(vW.xz, vec2(.35, .2), uTime * .16, 7.5, mat2(.8, -.6, .6, .8));
float shal = smoothstep(.02, .5, deep);
vec2 wave = (r1.xy * .9 + r2.xy * .8 * quick + r3.xy * .8) * (.30 + .45 * quick) * mix(.4, 1.0, shal);
#ifdef SEA
slope=vec2(swell(vW.xz+vec2(.18,0))-swell(vW.xz),swell(vW.xz+vec2(0,.18))-swell(vW.xz))/.18;
wave+=r2.xy*.25;
slope+=(vec2(vnoise(vW.xz*.31+uTime*.45),vnoise(vW.xz*.42-uTime*.24))-.5)*.23;
#endif
float far_ = length(fwidth(vW.xz));
wave *= 1.0 / (1.0 + far_ * 6.0);
if (over > 0.0) wave += (vec2(vnoise((vW.xz - flow * uTime * 3.0) * .9), vnoise((vW.xz - flow * uTime
  * 3.0) * .9 + 7.0)) - .5) * .55 * over;
vec3 wn = normalize(vec3(wave.x - slope.x, 1.0, wave.y - slope.y));
gVis = landVis(vW.xz);
`,
      )
      .replace('#include <roughnessmap_fragment>', 'float roughnessFactor = clamp( .07 + far_ * .5, .07, .4 );')
      .replace(
        '#include <normal_fragment_begin>',
        `
vec3 normal = normalize((viewMatrix * vec4(wn, 0.0)).xyz);
vec3 nonPerturbedNormal = normal;
`,
      )
      .replace('#include <normal_fragment_maps>', '')
      .replace(
        '#include <opaque_fragment>',
        /* glsl */ `
vec3 V = - ray;
float path = length(bed - vW);
vec2 off = wn.xz * .055 * min(deep * 1.6, 1.0) / max(1.0, distance(vW, uEyeW) * .06);
vec2 ru = clamp(su + off * uFilled, vec2(.001), uFilled - .001);
vec3 b2 = behind(ru);
if (dot(b2 - vW, ray) < 0.0 || b2.y > vW.y) {
  ru = su;
  b2 = bed;
}
path = length(b2 - vW);
#ifdef SEA
float distanceIn=(.5-texture2D(m1,bu).r)*8.;
float bar = vnoise(vW.xz * .21 + r3.xy) * .72 + vnoise(vW.xz * .07) * .61;
float offshore = mix(1., smoothstep(.12, 4.1, distanceIn + bar - .63), nk);
float optical = .48 + (3.1 + bar * 2.) * offshore;
path = mix(path, optical, smoothstep(.08, .58, deep) * smoothstep(0., .6, distanceIn));
path = mix(path, max(path, 6.4), 1. - nk);
#endif
vec3 T = exp(- mix(vec3(.83, .34, .28) * 1.68, vec3(3.2, 4.0, 5.4), over) * path), under = texture2D(tScene,
  ru).rgb;
vec3 sunE = directionalLights[0].color * gSun * max(uSun.y, .08), skyE = uSkyLight * gVis;
vec3 tBody = vec3(.0033,.022,.027);
#ifdef SEA
tBody = mix(vec3(.002,.055,.064), vec3(.002,.022,.045), offshore * (.45 + bar * .48));
tBody *= .97 + .27 * wn.z + .14 * wn.x + .38 * (vW.y - uLevel);
#endif
vec3 body = mix(tBody, vec3(.112, .078, .043) * (.24 + .10 * vnoise((vW.xz - flow * uTime * 2.2) * .55)),
  over) * (sunE + skyE);
vec3 refr = under * T * vec3(.54, .58, .57) + body * (1.0 - T);
float F = .02 + .98 * pow(1.0 - saturate(dot(wn, V)), 5.0);
F *= smoothstep(0.0, .08, deep) ;
vec4 rc = uRefl * vec4(vW.x, vW.y, vW.z, 1.0);
vec2 mu = rc.xy / rc.w + wn.xz * vec2(.055, .10);
vec3 mirror = texture2D(tRefl, clamp(mu, .002, .998) * uFilled).rgb;
vec3 water = mix(refr, mirror, F) + min(reflectedLight.directSpecular, vec3(4.0)) * .35 * smoothstep(.0, .12,
  deep);
// foam: along the edge and where the river runs fast over stones, drawn out along the flow
float fo=0.;
bool foaming = deep < .85 || over > 0.;
#ifdef SEA
foaming = foaming && (distanceIn < 3.65 || over > 0.);
#endif
if(foaming) {
  vec2 along = normalize(flow + 1e-5);
  float strand = smear(vW.xz, along, fv, uTime * .25, 2.6, .20) * .62 + smear(vW.xz, along, fv, uTime * .31,
    7.0, .07) * .38;
  float edge = smoothstep(.12, .0, deep), rapid = smoothstep(.45, .8, vnoise(vW.xz * .23 + 4.0) * .8
    + vnoise(vW.xz * .8) * .2) * smoothstep(.62, .98, fl.b) * smoothstep(.62, .20, deep);
  float solid = smoothstep(.54, .66, strand + rapid * .06), net = web(vW.xz, fv, uTime * .25);
  net = mix(net * net, .25, smoothstep(.02, .09, far_));
  fo = solid * net * max(rapid * .38 * (1.0 - over), edge * quick * .45) * smoothstep(0.0, .025, deep);
  if (over > 0.0) {
    vec2 q = vW.xz - flow * uTime * 3.4;
    float n = vnoise(q * 1.3) * .5 + vnoise(q * 3.1 + 5.0) * .3 + vnoise(q * 7.0) * .2,
      crest = exp(- pow((age - .75) / .75, 2.0)), churn = smoothstep(7.0, 1.0, age) * .55 + .22;
    fo = max(fo, (smoothstep(.62 - crest * .42, .80 - crest * .20, n) * max(crest, churn * smoothstep(.45,
      .62, strand)) + smoothstep(.30, .02, deep) * smoothstep(.42, .62, n) * .8) * over);
  }
  #ifdef SEA
  float crest = .5 + .5 * sin(distanceIn * 3.6 + uTime * 2.2 + bar * 3. + strand * 4.);
  float surf = (1. - smoothstep(.06, .83, deep)) * (.22 + .6 * crest * crest);
  fo = max(fo, surf * smoothstep(.28, .56, strand) * (.64 + net));
  fo *= 1. - smoothstep(1.1, 3.6, distanceIn);
  #endif
}
vec3 white = vec3(.74, .80, .82) * (sunE + skyE * .74) * RECIPROCAL_PI;
outgoingLight = mix(water, white, saturate(fo) * .7);
outgoingLight = mix(texture2D(tScene, su).rgb, outgoingLight, smoothstep(0.0, .035, deep));
diffuseColor.a = 1.0;
#include <opaque_fragment>
`,
      );
  };
  const mesh = new THREE.Mesh(g, m);
  mesh.receiveShadow = true;
  mesh.frustumCulled = false;
  mesh.layers.set(2);

  function level(x, z) {
    const t = land.U.uTime.value;
    return floodHeight(
      U,
      x,
      z,
      base +
        (sea
          ? 0.19 * Math.sin(0.38 * x + 0.17 * z + 1.23 * Math.sin(z * 0.17 + x * 0.053) - t * 1.56) +
            0.105 * Math.sin(-0.25 * x + 0.62 * z + 1.8 * Math.cos(x * 0.155) - t * 1.98) +
            0.043 * Math.sin(0.97 * x + 0.61 * z - t * 2.5)
          : 0),
    );
  }
  return {
    mesh,
    U,
    level,
    bed: land.floor,
    mirror: base,
    dispose() {
      mesh.removeFromParent();
      g.dispose();
      m.dispose();
      if (U.tFl.value !== none) U.tFl.value?.dispose();
      none.dispose();
    },
  };
}
