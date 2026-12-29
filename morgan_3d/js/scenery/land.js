import * as THREE from 'three';

import { heightAt } from '../world/math.js';
import { VIS, NOISE } from './gl.js';
import { MASKS, LAND } from './layers.js';
import { groundMesh } from './mesh.js';
import { release } from './assets.js';

const clamp = (x, n) => Math.max(0, Math.min(n - 1, x | 0));
function sample(world, name, c) {
  const { data, width, height } = world.masks[name];
  const [x0, z0] = world.mask;
  return (x, z) => data[3 * (clamp((z - z0) * 4, height) * width + clamp((x - x0) * 4, width)) + c] / 255;
}
function texture({ width, height, data }) {
  const t = new THREE.DataTexture(data, width, height, THREE.RGBFormat);
  t.internalFormat = 'RGB8';
  t.minFilter = t.magFilter = THREE.LinearFilter;
  t.needsUpdate = true;
  return t;
}

// Use the original row stride so an edit needs no temporary pixel buffer.
function upload(renderer, texture, rect, bounds) {
  const { width, height, data } = texture.image;
  const rate = width / (bounds[2] - bounds[0]);
  const [x, z, r, b] = rect.map((p, i) => (p - bounds[i % 2]) * rate);
  const min = new THREE.Vector2(Math.floor(x), Math.floor(z));
  const max = new THREE.Vector2(Math.ceil(r), Math.ceil(b));
  const src = new THREE.DataTexture(data, width, height, texture.format);
  renderer.initTexture(texture);
  renderer.copyTextureToTexture(src, texture, new THREE.Box2(min, max), min);
  src.dispose();
}

/** Bind the active material palette and the generator's mutable fields. */
export function makeLand(world, shared, surface, rip, arrays) {
  const grid = groundMesh(world, arrays);
  const { pieces } = grid;
  const masks = Object.fromEntries(Object.entries(world.masks).map(([k, m]) => [k, texture(m)]));
  const { mask1: m1, mask2: m2, mask3: m3, far, flow, biome, surface: extra } = masks;
  const U = {
    tCol: { value: surface.col },
    tNor: { value: surface.nor },
    mBiome: { value: biome },
    mSurface: { value: extra },
    m1: { value: m1 },
    m2: { value: m2 },
    m3: { value: m3 },
    mFar: { value: far },
    uBox: { value: new THREE.Vector4(...world.mask) },
    uPlay: { value: new THREE.Vector4(...world.bounds).multiplyScalar(4) },
    uSeaLevel: { value: world.water.level },
    uFar: { value: new THREE.Vector4(...world.far) },
    tRip: { value: rip },
    uTime: shared.uTime,
    uWind: shared.uWind,
    uVis: shared.uVis,
    uVisBox: shared.uVisBox,
    uVisOn: shared.uVisOn,
    uEye: shared.uEye,
    uZoom: shared.uZoom,
  };
  const m = new THREE.MeshStandardMaterial({ roughness: 1, metalness: 0 });
  m.defines = { ...m.defines };
  for (let i = 0; i < 9; i++) m.defines['PHOTO_' + i] = Math.max(0, surface.indices.indexOf(i));
  for (const name of world.palette) m.defines['HAS_' + name.toUpperCase().replace(/[^A-Z]/g, '_')] = 1;
  m.defines[world.kind.toUpperCase()] = 1;
  m.onBeforeCompile = (s) => {
    Object.assign(s.uniforms, U);
    s.vertexShader = s.vertexShader
      .replace('#include <common>', '#include <common>\nvarying vec3 vW; varying vec3 vGN;')
      .replace('#include <begin_vertex>', '#include <begin_vertex>\nvW = position; vGN = normal;');
    s.fragmentShader = s.fragmentShader
      .replace('#include <common>', '#include <common>\n' + MASKS + VIS + NOISE + LAND)
      .replace(
        '#include <map_fragment>',
        `
Ground G = ground(vW, normalize(vGN));
diffuseColor.rgb = G.c;
totalEmissiveRadiance += G.glow;
gVis = landVis(vW.xz) * G.ao;
gSpecVis = G.ao * min(gVis.g, 1.0);
`,
      )
      .replace('#include <roughnessmap_fragment>', 'float roughnessFactor = G.r;')
      .replace(
        '#include <normal_fragment_begin>',
        `
vec3 normal = normalize((viewMatrix * vec4(G.n, 0.0)).xyz);
vec3 nonPerturbedNormal = normal;
`,
      )
      .replace('#include <normal_fragment_maps>', '')
      .replace(
        '#include <lights_fragment_begin>',
        `
#include <lights_fragment_begin>
reflectedLight.directDiffuse *= 1.0 + G.lit;
`,
      );
  };
  const mesh = new THREE.Group();
  for (const g of pieces) {
    const o = new THREE.Mesh(g, m);
    o.receiveShadow = o.castShadow = true;
    o.layers.enable(1);
    o.renderOrder = 5;
    mesh.add(o);
  }

  const dist = (c) => {
    const get = sample(world, 'mask1', c);
    return (x, z) => get(x, z) * 8 - 4;
  };
  const sand = sample(world, 'biome', 0),
    ash = sample(world, 'surface', 1);
  return {
    ...grid,
    group: mesh,
    U,
    flow,
    water: dist(0),
    paved: dist(1),
    pasture: sample(world, 'mask3', 0),
    bare: (x, z) => sand(x, z) + ash(x, z),
    floor: (x, z) => heightAt(world, x, z),
    change(delta, renderer) {
      U.uPlay.value.set(...world.bounds).multiplyScalar(4);
      if (delta.vertices) grid.edit(delta.vertices);
      if (!delta.parts.includes('masks')) return;
      for (const [key, t] of Object.entries(masks)) {
        const far = key === 'far';
        const rect = far ? delta.far : key === 'flow' ? delta.flow : delta.masks;
        if (!rect) {
          t.needsUpdate = true;
          continue;
        }
        upload(renderer, t, rect, far ? world.far : world.mask);
      }
    },
    dispose() {
      release(mesh);
      grid.height.dispose();
      for (const t of Object.values(masks)) t.dispose();
    },
  };
}
