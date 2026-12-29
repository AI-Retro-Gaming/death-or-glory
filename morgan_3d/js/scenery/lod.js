// lod.js: many copies of one shape. What is drawn follows from size on screen: parts fade in and out, nothing
// is swapped at once.
import * as THREE from 'three';
export const smooth = (a, b, x) => {
  const t = Math.min(1, Math.max(0, (x - a) / (b - a)));
  return t * t * (3 - 2 * t);
};
// visible share of a copy, as a pattern of picture points: s > 0 shows that share, s < 0 the share a partner
// with 1 + s leaves free
// (at the end of a shader: points dropped earlier would spoil the slopes their neighbours are shaded with)
export const FADE = ['#include <dithering_fragment>', 'show( vShow );'],
  SHOW = /* glsl */ `
void show(float s) {
  if (s >= 1.0 || s <= -1.0) return;
  float p = fract(52.9829189 * fract(dot(floor(gl_FragCoord.xy), vec2(.06711056, .00583715))));
  if (s >= 0.0 ? p >= s : p < 1.0 + s) discard;
}
`;
/** Manage a reusable instance buffer for one detail level or shadow cascade. */
export class Copies {
  // widths: numbers per copy in each attribute; cascade: only drawn into that shadow map
  constructor(geometry, material, { widths = { iA: 4, iB: 4 }, max = 256, depth, cascade = null, layers = [] } = {}) {
    const g = (this.g = new THREE.InstancedBufferGeometry());
    for (const k in geometry.attributes) g.setAttribute(k, geometry.attributes[k]);
    g.setIndex(geometry.index);
    g.boundingSphere = new THREE.Sphere(new THREE.Vector3(), 1e6);
    this.widths = widths;
    this.n = 0;
    this.max = 0;
    this.grow(max);
    const m = (this.mesh = new THREE.Mesh(g, material));
    m.receiveShadow = !cascade;
    m.castShadow = !!cascade;
    if (depth) m.customDepthMaterial = depth;
    layers.forEach((l) => m.layers.enable(l));
    m.matrixAutoUpdate = false;
    m.intersectsFrustum = (f) => this.n > 0 && (cascade ? f === cascade.shadow.getFrustum() : true);
  }
  grow(max) {
    if (this.max) this.g.dispose();
    for (const k in this.widths) {
      const w = this.widths[k],
        old = this.g.getAttribute(k)?.array,
        a = new Float32Array(max * w);
      if (old) a.set(old);
      const b = new THREE.InstancedBufferAttribute(a, w);
      b.setUsage(THREE.DynamicDrawUsage);
      this.g.setAttribute(k, b);
      this[k] = a;
    }
    this.max = max;
    this.g._maxInstanceCount = undefined;
  }
  clear() {
    this.n = 0;
  }
  next() {
    if (this.n === this.max) this.grow(this.max * 2);
    return this.n++;
  }
  done() {
    this.g.instanceCount = this.n;
    for (const k in this.widths) {
      const a = this.g.getAttribute(k);
      a.clearUpdateRanges();
      a.addUpdateRange(0, this.n * this.widths[k]);
      a.needsUpdate = this.n > 0;
    }
  }
}
// what one eye and its mirror picture below the water can see
/** Cull plants against both the camera and its reflection. */
export class Sight {
  constructor() {
    this.a = new THREE.Frustum();
    this.b = new THREE.Frustum();
    this.m = new THREE.Matrix4();
    this.f = new THREE.Matrix4().makeScale(1, -1, 1);
    this.s = new THREE.Sphere();
    this.last = new THREE.Matrix4();
  }
  set(cam, level) {
    this.m.multiplyMatrices(cam.projectionMatrix, cam.matrixWorldInverse);
    const same = this.last.elements.every((v, i) => Math.abs(v - this.m.elements[i]) < 1e-6);
    this.last.copy(this.m);
    this.a.setFromProjectionMatrix(this.m);
    this.m.multiply(this.f.makeScale(1, -1, 1).setPosition(0, 2 * level, 0));
    this.b.setFromProjectionMatrix(this.m);
    return !same;
  }
  /** Whether the eye sees it, itself or in the water. */
  has(x, y, z, r) {
    return this.sees(x, y, z, r) || this.b.intersectsSphere(this.s);
  }
  /** Whether the eye sees the thing itself. */
  sees(x, y, z, r) {
    const s = this.s;
    s.center.set(x, y, z);
    s.radius = r;
    return this.a.intersectsSphere(s);
  }
}
