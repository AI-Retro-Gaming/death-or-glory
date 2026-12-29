import * as THREE from 'three';
import { SKY } from './sky.js';
const qcam = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1);
/** Draws all over the picture; vUv is the place in the buffers, of which the picture fills a part, uFilled. */
export const SCREEN = `
uniform vec2 uFilled;
varying vec2 vUv;
void main() {
  vUv = uv * uFilled;
  gl_Position = vec4(position.xy, 0.0, 1.0);
}
`;
/** Beside the picture lies what is left of a larger one: there the last point counts, of a buffer with such points. */
const INSIDE = `
uniform vec2 uFilled;
vec2 inside(vec2 u, vec2 point) {
  return min(u, uFilled - .5 * point);
}
`;
const full = (fragmentShader, uniforms = {}) =>
  new THREE.ShaderMaterial({
    vertexShader: SCREEN,
    fragmentShader: INSIDE + fragmentShader,
    uniforms,
    depthTest: false,
    depthWrite: false,
    toneMapped: false,
  });
/**
 * Composite the scene, reflections, ambient occlusion, bloom and colour grade.
 *
 * The buffers are as large as the finest picture. A coarser one lies in their lower left corner: to change how fine it
 * is takes no time, while new buffers would stop the game for a tenth of a second. uPI and uP go between the land and
 * places in the buffers (twice the place less one), so no shader has to know how much of them is used.
 */
export class Picture {
  #toBuffers = new THREE.Matrix4();

  constructor(renderer, shared) {
    this.r = renderer;
    const o = { type: THREE.HalfFloatType, minFilter: THREE.LinearFilter, magFilter: THREE.LinearFilter };
    this.main = new THREE.WebGLRenderTarget(4, 4, { ...o, samples: 4 });
    this.main.depthTexture = new THREE.DepthTexture(4, 4, THREE.UnsignedIntType);
    this.comp = new THREE.WebGLRenderTarget(4, 4, { ...o, depthBuffer: false });
    this.refl = new THREE.WebGLRenderTarget(4, 4, { ...o, generateMipmaps: false });
    this.ao = new THREE.WebGLRenderTarget(4, 4, { depthBuffer: false });
    this.ao2 = this.ao.clone();
    this.ldr = new THREE.WebGLRenderTarget(4, 4, { depthBuffer: false });
    this.edge = this.ldr.clone();
    this.bl = [0, 1, 2, 3, 4].map(() => new THREE.WebGLRenderTarget(4, 4, { ...o, depthBuffer: false }));
    const D = { value: this.main.depthTexture };
    this.u = {
      uPI: { value: new THREE.Matrix4() },
      uP: { value: new THREE.Matrix4() },
      uCW: { value: new THREE.Matrix4() },
      uEye: { value: new THREE.Vector3() },
      /** A point of the buffers, and how much of them the picture fills. */
      uPx: { value: new THREE.Vector2() },
      uFilled: { value: new THREE.Vector2(1, 1) },
      uHaze: { value: 1 },
      uGrade: { value: new THREE.Vector3(1, 1, 1) },
      uFlash: { value: 0 },
      /** Colour laid over the picture, how colourful it is, how much brighter than usual, light of a bolt. */
      uTone: { value: new THREE.Vector3(1, 1, 1) },
      uColour: { value: 1 },
      uGain: { value: 1 },
      uBolt: { value: 0 },
      uAoR: { value: 0.5 },
    };
    const VP = /* glsl */ `
uniform sampler2D tD;
uniform mat4 uPI, uP;
uniform vec2 uPx;
varying vec2 vUv;
vec3 vpos(vec2 u) {
  vec4 p = uPI * vec4(u * 2.0 - 1.0, texture2D(tD, inside(u, uPx)).r * 2.0 - 1.0, 1.0);
  return p.xyz / p.w;
}
// The middle of the depth's pixel at a place. In a picture of half the size every pixel lies on the border of two:
// which of them is read would change from row to row and lay dark stripes over flat ground.
vec2 mid(vec2 u) {
  return (floor(u / uPx - .25) + .5) * uPx;
}
`;
    this.mCopy = full(
      `
uniform sampler2D t;
varying vec2 vUv;
void main() {
  gl_FragColor = min(texture2D(t, vUv), vec4(60.0));
}
`,
      { t: { value: this.main.texture }, uFilled: this.u.uFilled },
    );
    this.mAO = full(
      VP +
        /* glsl */ `
uniform float uAoR;
void main() {
  // how much of the sky the neighbouring surfaces hide
  vec2 m = mid(vUv);
  if (texture2D(tD, m).r >= 1.0) {
    gl_FragColor = vec4(1.0);
    return;
  }
  vec3 p = vpos(m), l = p - vpos(m - vec2(uPx.x, 0)), r = vpos(m + vec2(uPx.x, 0)) - p, d = p
    - vpos(m - vec2(0, uPx.y)), u = vpos(m + vec2(0, uPx.y)) - p;
  vec3 n = normalize(cross(abs(l.z) < abs(r.z) ? l : r, abs(d.z) < abs(u.z) ? d : u));
  float a = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(.06711056, .00583715)))), occ = 0.0;
  vec4 c = uP * vec4(p + vec3(uAoR, 0, 0), 1.0), c0 = uP * vec4(p, 1.0);
  float R = clamp(abs(c.x / c.w - c0.x / c0.w) * .5, uPx.x * 2.0, .09 * uFilled.x);
  for (int i = 0; i < 14; i ++) {
    float f = (float(i) + a) / 14.0, t = float(i) * 2.39996 + a * 6.2831853;
    vec2 o = vec2(cos(t), sin(t) * uPx.y / uPx.x) * f * R;
    vec3 v = vpos(mid(m + o)) - p;
    float L = length(v);
    occ += max(dot(v / (L + 1e-5), n) - .08, 0.0) * smoothstep(uAoR * 1.6, uAoR * .25, L);
  }
  gl_FragColor = vec4(vec3(clamp(1.0 - occ / 14.0 * 2.3, 0.0, 1.0)), 1.0);
}
`,
      { tD: D, ...this.u },
    );
    this.mBlur = full(
      VP +
        /* glsl */ `
uniform sampler2D t;
void main() {
  float z = vpos(mid(vUv)).z, s = 0.0, w = 0.0;
  for (int y = -2; y <= 2; y ++) for (int x = -2; x <= 2; x ++) {
    vec2 u = vUv + vec2(x, y) * uPx * 2.0;
    float k = exp(- abs(vpos(mid(u)).z - z) * 5.0 / (1.0 + abs(z) * .02)) + 1e-4;
    s += texture2D(t, inside(u, uPx * 2.0)).r * k;
    w += k;
  }
  gl_FragColor = vec4(vec3(s / w), 1.0);
}
`,
      { t: { value: null }, tD: D, ...this.u },
    );
    this.mDown = full(
      /* glsl */ `
uniform sampler2D t;
uniform vec2 px;
uniform float cut;
varying vec2 vUv;
void main() {
  vec3 c = vec3(0);
  for (int i = 0; i < 4; i ++) c += texture2D(t, inside(vUv + (vec2(i & 1, i >> 1) * 2.0 - 1.0) * px, px
    * 2.0)).rgb;
  c *= .25;
  if (cut > 0.0) {
    float l = max(c.r, max(c.g, c.b));
    c = min(c * smoothstep(cut, cut * 2.0, l), vec3(12.0));
  }
  gl_FragColor = vec4(c, 1.0);
}
`,
      { t: { value: null }, px: { value: new THREE.Vector2() }, cut: { value: 0 }, uFilled: this.u.uFilled },
    );
    this.mUp = full(
      /* glsl */ `
uniform sampler2D t;
uniform vec2 px;
varying vec2 vUv;
void main() {
  vec3 c = vec3(0);
  for (int y = -1; y <= 1; y ++) for (int x = -1; x <= 1; x ++) c += texture2D(t, inside(vUv + vec2(x, y)
    * px, px)).rgb * (2.0 - abs(float(x))) * (2.0 - abs(float(y)));
  gl_FragColor = vec4(c / 16.0, .7);
}
`,
      { t: { value: null }, px: { value: new THREE.Vector2() }, uFilled: this.u.uFilled },
    );
    this.mUp.transparent = true;
    this.mUp.blending = THREE.AdditiveBlending;
    this.mUp.depthTest = false;
    this.mFinal = full(
      VP +
        SKY +
        /* glsl */ `
uniform sampler2D tC, tA, tB;
uniform mat4 uCW;
uniform float uHaze, uFlash, uColour, uGain, uBolt;
uniform vec3 uGrade, uTone;
uniform vec3 uEye;
#include <tonemapping_pars_fragment>
void main() {
  vec3 c = texture2D(tC, vUv).rgb;
  float z = texture2D(tD, vUv).r;
  vec2 small = inside(vUv, uPx * 2.0); // in the buffers of half the size
  float ao = texture2D(tA, small).r;
  // sky beside an edge has some of what stands there in it, so the air in front of that is laid over it, too
  if (z >= 1.0) {
    vec2 next = inside(vUv + uPx, uPx), last = vUv - uPx;
    z = min(min(texture2D(tD, vec2(next.x, vUv.y)).r, texture2D(tD, vec2(last.x, vUv.y)).r), min(texture2D(tD,
      vec2(vUv.x, next.y)).r, texture2D(tD, vec2(vUv.x, last.y)).r));
  }
  if (z < 1.0) {
    vec4 p = uPI * vec4(vUv * 2.0 - 1.0, z * 2.0 - 1.0, 1.0);
    vec3 w = mat3(uCW) * p.xyz / p.w;
    float l = dot(c, vec3(.2126, .7152, .0722));
    c *= mix(ao, 1.0, smoothstep(.15, 1.1, l) * .75);
    float d = max((length(w) - max(uEye.y-35.,0.)*.84) * uHaze - uAir.y, 0.0), y = (uEye + w).y;
    float T = exp(- d * uAir.x * exp(- max(y, 0.0) * uAir.z));
    vec3 dir = normalize(w);
    c = c * mix(vec3(T), pow(vec3(T), vec3(.8, 1.0, 1.35)), .2) + airOf(dir) * (1.0 - T);
  }
  c += texture2D(tB, small).rgb * .05;
  c *= uGain * (1.0 + uBolt * vec3(.8, .95, 1.25));
  c = AgXToneMapping(c * uGrade * uTone + uFlash);
  c = pow(max(c, 0.0), vec3(1.0 / 2.2));
  c *= vec3(1.012, 1.0, .985);
  c = mix(c, c * c * (3.0 - 2.0 * c), .62);
  float g = dot(c, vec3(.2126, .7152, .0722));
  c = mix(vec3(g), c, 1.17 * uColour);
  c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(.06711056, .00583715)))) - .5) / 255.0;
  gl_FragColor = vec4(c, dot(clamp(c, 0.0, 1.0), vec3(.299, .587, .114)));
}
`,
      {
        tC: { value: this.comp.texture },
        tA: { value: this.ao2.texture },
        tB: { value: this.bl[0].texture },
        tD: D,
        ...shared.sky,
        toneMappingExposure: { value: 1.35 },
        ...this.u,
      },
    );
    this.mEdge = full(
      /* glsl */ `
uniform sampler2D t;
uniform vec2 uPx;
varying vec2 vUv;
vec4 at(vec2 u) {
  return texture2D(t, inside(u, uPx));
}
void main() {
  // edges along their direction, then a touch of sharpness
  vec4 m = texture2D(t, vUv);
  float nw = at(vUv + vec2(-1, 1) * uPx).a, ne = at(vUv + uPx).a, sw = at(vUv - uPx).a, se = at(vUv + vec2(1,
    -1) * uPx).a, lo = min(m.a, min(min(nw, ne), min(sw, se))),
    hi = max(m.a, max(max(nw, ne), max(sw, se)));
  vec3 c = m.rgb;
  if (hi - lo > max(.05, hi * .125)) {
    vec2 d = vec2(- ((nw + ne) - (sw + se)), (nw + sw) - (ne + se));
    float r = max((nw + ne + sw + se) * .03125, .0078);
    d = clamp(d / (min(abs(d.x), abs(d.y)) + r), -6.0, 6.0) * uPx;
    vec3 a = .5 * (at(vUv - d * .1667).rgb + at(vUv + d * .1667).rgb), b = a * .5 + .25 * (at(vUv - d
      * .5).rgb + at(vUv + d * .5).rgb);
    float l = dot(b, vec3(.299, .587, .114));
    c = l < lo || l > hi ? a : b;
  }
  else {
    vec3 s = at(vUv + vec2(uPx.x, 0)).rgb + at(vUv - vec2(uPx.x, 0)).rgb + at(vUv + vec2(0, uPx.y)).rgb
      + at(vUv - vec2(0, uPx.y)).rgb;
    c = clamp(c + (c * 4.0 - s) * .04, 0.0, 1.0);
  }
  gl_FragColor = vec4(c, 1.0);
}
`,
      { t: { value: this.ldr.texture }, uPx: this.u.uPx, uFilled: this.u.uFilled },
    );
    // a picture with fewer points than the screen: enlarged with a curve through 16 points, then sharpened as
    // far as the neighbours allow
    this.mGrow = full(
      /* glsl */ `
uniform sampler2D t;
uniform vec2 uPx, uSize;
varying vec2 vUv;
vec3 curve(vec2 u) {
  vec2 p = u * uSize - .5, f = fract(p), c = floor(p) + .5, w0 = f * (-.5 + f * (1.0 - .5 * f)), w1 = 1.0
    + f * f * (-2.5 + 1.5 * f), w2 = f * (.5 + f * (2.0 - 1.5 * f)), w3 = f * f * (-.5 + .5 * f), w12 = w1 + w2;
  vec2 a = (c - 1.0) * uPx, b = inside((c + w2 / w12) * uPx, uPx), d = inside((c + 2.0) * uPx, uPx);
  return texture2D(t, vec2(b.x, a.y)).rgb * w12.x * w0.y + texture2D(t, vec2(a.x, b.y)).rgb * w0.x * w12.y
    + texture2D(t, b).rgb * (w12.x * w12.y + w0.x * w0.y + w3.x * w0.y + w0.x * w3.y + w3.x * w3.y)
    + texture2D(t, vec2(d.x, b.y)).rgb * w3.x * w12.y + texture2D(t, vec2(b.x, d.y)).rgb * w12.x * w3.y;
}
void main() {
  vec3 c = curve(vUv), n = texture2D(t, inside(vUv + vec2(0, uPx.y), uPx)).rgb, s = texture2D(t, vUv - vec2(0,
    uPx.y)).rgb, e = texture2D(t, inside(vUv + vec2(uPx.x, 0), uPx)).rgb, w = texture2D(t, vUv - vec2(uPx.x,
    0)).rgb, lo = min(c, min(min(n, s), min(e, w))), hi = max(c, max(max(n, s), max(e, w)));
  vec3 k = sqrt(clamp(min(lo, 1.0 - hi) / max(hi, 1e-3), 0.0, 1.0)) * -.10;
  c = (c + (n + s + e + w) * k) / (1.0 + 4.0 * k);
  gl_FragColor = vec4(clamp(c, 0.0, 1.0), 1.0);
}
`,
      {
        t: { value: this.edge.texture },
        uPx: this.u.uPx,
        uFilled: this.u.uFilled,
        uSize: { value: new THREE.Vector2() },
      },
    );
  }
  prepare() {
    const passes = Object.values(this).filter((m) => m?.isMaterial);
    this.quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), passes);
    this.quad.frustumCulled = false;
    this.screen = new THREE.Scene();
    this.screen.add(this.quad);
    this.r.compile(this.screen, qcam);
  }
  /**
   * @param {number[]} points width and height of the picture
   * @param {number[]} buffers of what it is made in; new ones only when this changes
   * @param {number[]} screen of what it is shown on
   * @param {number} [shades] how often the buffers for the shade in corners are halved
   */
  size([w, h], [W, H], screen, shades = 1) {
    this.w = w;
    this.h = h;
    this.grows = screen[0] > w;
    const halved = (length, times) => Math.max(2, length >> times);
    const set = (target, times) => {
      target.setSize(halved(W, times), halved(H, times));
      for (const part of [target.viewport, target.scissor]) part.set(0, 0, halved(w, times), halved(h, times));
      target.scissorTest = true;
    };
    for (const target of [this.main, this.comp, this.ldr, this.edge]) set(target, 0);
    for (const target of [this.ao, this.ao2]) set(target, shades);
    set(this.refl, 1);
    this.bl.forEach((target, i) => set(target, i + 1));
    this.u.uPx.value.set(1 / W, 1 / H);
    this.u.uFilled.value.set(w / W, h / H);
    this.mGrow.uniforms.uSize.value.set(W, H);
    const [x, y] = this.u.uFilled.value;
    this.#toBuffers.set(x, 0, 0, x - 1, 0, y, 0, y - 1, 0, 0, 1, 0, 0, 0, 0, 1);
  }
  pass(m, target) {
    this.quad.material = m;
    this.r.setRenderTarget(target);
    this.r.render(this.screen, qcam);
  }
  camera(cam, zoomed) {
    const u = this.u;
    u.uP.value.multiplyMatrices(this.#toBuffers, cam.projectionMatrix);
    u.uPI.value.copy(u.uP.value).invert();
    u.uCW.value.copy(cam.matrixWorld);
    u.uEye.value.setFromMatrixPosition(cam.matrixWorld);
    u.uHaze.value = zoomed * (cam.fov < 20 ? 0.3 + 0.7 * Math.max(0, (cam.fov - 7) / 13) : 1);
    u.uAoR.value = 0.35;
  }
  dispose() {
    for (const t of [...Object.values(this), ...this.bl]) {
      if (t?.isRenderTarget || t?.isMaterial) t.dispose();
    }
    this.quad.geometry.dispose();
  }
  finish() {
    const { r } = this,
      clear = r.autoClear;
    r.autoClear = false;

    this.pass(this.mAO, this.ao);
    this.mBlur.uniforms.t.value = this.ao.texture;
    this.pass(this.mBlur, this.ao2);
    let src = this.comp;
    this.bl.forEach((t, i) => {
      this.mDown.uniforms.t.value = src.texture;
      this.mDown.uniforms.px.value.set(0.5 / src.width, 0.5 / src.height);
      this.mDown.uniforms.cut.value = i ? 0 : 1.3;
      this.pass(this.mDown, t);
      src = t;
    });
    for (let i = 4; i > 0; i--) {
      this.mUp.uniforms.t.value = this.bl[i].texture;
      this.mUp.uniforms.px.value.set(1 / this.bl[i].width, 1 / this.bl[i].height);
      this.pass(this.mUp, this.bl[i - 1]);
    }
    this.pass(this.mFinal, this.ldr);

    this.pass(this.mEdge, this.grows ? this.edge : null);
    if (this.grows) this.pass(this.mGrow, null);
    r.autoClear = clear;
  }
}
