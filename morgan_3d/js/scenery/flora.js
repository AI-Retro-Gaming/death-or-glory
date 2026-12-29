import * as THREE from 'three';
import { picture, freeTexture } from './assets.js';
export const rot = `
vec3 turn(vec3 v, float a) {
  float c = cos(a), s = sin(a);
  return vec3(v.x * c + v.z * s, v.y, - v.x * s + v.z * c);
}
`;
export const sway = /* glsl */ `
uniform float uTime;
uniform vec3 uEye;
uniform float uZoom;
uniform float uWind;
vec3 windy(vec3 w, vec3 root, float h, float amount, float phase) {
  float g = (gust(root.xz, uTime) - .3) * uWind, k = h * h;
  w.xz += vec2(.78, .62) * k * (g * .22 + sin(uTime * 1.3 + phase * 6.28) * .035 * uWind);
  w += vec3(sin(uTime * 3.1 + w.x * 1.7 + phase * 9.0), sin(uTime * 3.7 + w.z * 1.9) * .7, cos(uTime * 2.9
    + w.z * 1.6)) * amount * (.012 * uWind + .03 * max(g, 0.0));
  return w;
}
float near_(vec3 p) {
  return distance(p, uEye) * uZoom;
}
`;
export const patchPair = (mat, depth, f) => {
  mat.onBeforeCompile = (s) => f(s, false);
  depth.onBeforeCompile = (s) => f(s, true);
};

/** Load reusable plant, sheep and stone meshes and textures. */
export async function flora(base) {
  const [J, bin, fir, leaf, grassTex, rc, rn, buf, map] = await Promise.all([
    fetch(base + 'flora.json').then((r) => r.json()),
    fetch(base + 'flora.bin').then((r) => r.arrayBuffer()),
    picture(base + 'fir.webp', { color: true, aniso: 4 }),
    picture(base + 'leaf.webp', { color: true, aniso: 4 }),
    picture(base + 'grass.webp', { color: true, aniso: 4 }),
    picture(base + 'land7_c.webp', { color: true, repeat: true, aniso: 4 }),
    picture(base + 'land7_n.webp', { repeat: true, aniso: 4 }),
    fetch(base + 'ewe.bin').then((r) => r.arrayBuffer()),
    picture(base + 'ewe.webp', { color: true, aniso: 4 }),
  ]);
  const shape = (name) => {
    const m = J.meshes[name],
      w = m.n || 10,
      g = new THREE.InstancedBufferGeometry(),
      b = new THREE.InterleavedBuffer(new Float32Array(bin, m.o, m.v * w), w);
    if (w === 14) g.setAttribute('aX', new THREE.InterleavedBufferAttribute(b, 4, 10));
    g.setAttribute('position', new THREE.InterleavedBufferAttribute(b, 3, 0));
    g.setAttribute('normal', new THREE.InterleavedBufferAttribute(b, 3, 3));
    g.setAttribute('uv', new THREE.InterleavedBufferAttribute(b, 2, 6));
    g.setAttribute('aux', new THREE.InterleavedBufferAttribute(b, 2, 8));
    g.setIndex(new THREE.BufferAttribute(new Uint32Array(bin, m.o + m.v * w * 4, m.i), 1));
    g.instanceCount = 0;
    return g;
  };
  const KIND = [
      ['fira', 10, fir],
      ['firb', 10, fir],
      ['firc', 10, fir],
      ['oaka', 8, leaf],
      ['oakb', 8, leaf],
    ],
    SOFT = 0.15,
    FULL = 26,
    LEAST = KIND.map((k) => J.meshes[k[0]].least / (1 + SOFT) + 0.001),
    GROW = [0.68, 0.68, 0.68, 0.5, 0.5],
    FAR0 = 112,
    FAR1 = 158,
    DIM = ['#include <logdepthbuf_fragment>', '#include <logdepthbuf_fragment>\nshow( vShow );'];
  const PART = (k) =>
    `
vec3 part = position;
if (aX.w >= 0.0) part = aX.xyz + (position - aX.xyz) * clamp((${k} * ${(1 + SOFT).toFixed(2)} - aX.w)
  / ${SOFT}, 0.0, 1.0) * pow(${k}, - grow);
`;

  return {
    shape,
    J,
    KIND,
    SOFT,
    FULL,
    LEAST,
    GROW,
    FAR0,
    FAR1,
    DIM,
    PART,
    grassTex,
    rc,
    rn,
    buf,
    map,
    dispose() {
      [fir, leaf, grassTex, rc, rn, map].forEach(freeTexture);
      this.atlas?.dispose();
    },
  };
}
