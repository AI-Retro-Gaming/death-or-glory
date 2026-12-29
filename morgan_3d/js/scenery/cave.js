import { irradiance, caveSites } from './lamplight.js';
import * as THREE from 'three';
import { heightAt } from '../world/math.js';
import { freeTexture, picture, release } from './assets.js';
import { carve } from './karst.js';
import { caveMaterial } from './mineral.js';

/** Build the expensive part of the rock once, outside the render loop. */
export function excavate({ w, h, cells, seed, xs, zs, nx, heights }) {
  return new Promise((resolve, reject) => {
    const worker = new Worker(new URL('./cave-worker.js', import.meta.url), { type: 'module' });
    worker.onmessage = ({ data }) => {
      worker.terminate();
      resolve(data);
    };
    worker.onerror = (e) => {
      worker.terminate();
      reject(Error(e.message));
    };
    worker.postMessage({ w, h, cells, seed, xs, zs, nx, heights });
  });
}

/** Load paired colour and relief photographs from the site's asset root. */
export async function minerals(base) {
  const textures = {};
  const names = ['strata', 'basalt', 'gravel', 'slab'];
  await Promise.all(
    names.flatMap((name) =>
      ['', '-relief'].map(async (suffix) => {
        const url = new URL('../cave/' + name + suffix + '.webp', base);
        const t = await picture(url, { repeat: true, aniso: 2 });
        textures[name + (suffix ? 'Bump' : '')] = { value: t };
      }),
    ),
  );
  return textures;
}

function section(surfaces, materials, [l, t, r, b]) {
  const centre = new THREE.Vector3(2 * (l + r), 2, 2 * (t + b));
  const radius = Math.hypot(2 * (r - l) + 1.5, 3, 2 * (b - t) + 1.5);
  const group = new THREE.Group();
  for (const [name, { position, tone, index, normal, full }] of Object.entries(surfaces)) {
    if (!index.length) continue;
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.BufferAttribute(position, 3));
    g.setAttribute('tone', new THREE.BufferAttribute(tone, 3));
    g.setIndex(new THREE.BufferAttribute(index, 1));
    g.setAttribute('normal', new THREE.BufferAttribute(normal, 3));
    g.setDrawRange(0, full);
    g.userData.full = full;
    g.boundingSphere = new THREE.Sphere(centre, radius);
    const mesh = new THREE.Mesh(g, materials[name]);
    mesh.castShadow = name === 'wall';
    if (mesh.castShadow) mesh.layers.enable(1);
    group.add(mesh);
  }
  return group;
}

/** Keep the displayed cutaway independent of the generator's collision field. */
export function caveLand(w, shared, maps, chunks) {
  const group = new THREE.Group();
  const bounce = new THREE.HemisphereLight(0xdbeaff, 0x938277, 1.28);
  bounce.layers.enable(1);
  group.add(bounce);
  const field = irradiance(w);
  let sites = caveSites(w);
  field.bake(sites);
  const U = {
    ...maps,
    uTime: shared.uTime,
    uVis: shared.uVis,
    uVisBox: shared.uVisBox,
    source: { value: field.texture },
    tMirror: { value: null },
    uFilled: { value: new THREE.Vector2(1, 1) },
    projection: { value: new THREE.Matrix4() },
    detail: { value: 1 },
  };
  const materials = { floor: caveMaterial(U, true), wall: caveMaterial(U, false) };
  const parts = chunks.map(({ bounds, surfaces }) => {
    const mesh = section(surfaces, materials, bounds);
    group.add(mesh);
    return { bounds, mesh };
  });
  function resolution(eye, radius) {
    for (const { mesh } of parts) {
      const g = mesh.children[0].geometry;
      const { full } = g.userData;
      if (full === g.index.count) continue;
      const near = g.boundingSphere.center.distanceTo(eye) < radius;
      g.setDrawRange(near ? 0 : full, near ? full : g.index.count - full);
    }
  }
  const heights = w.heights.slice();
  const previous = new THREE.Matrix4();
  const lens = new THREE.Matrix4();
  return {
    U,
    group,
    get sites() {
      return sites;
    },
    beforeDraw(stage, camera, eye) {
      const { renderer, scene, pic, settings } = stage;
      U.detail.value = settings.detail === 'high' ? 1 : settings.detail === 'medium' ? 0.5 : 0;
      resolution(eye, 0);
      const still = previous.equals(camera.matrixWorld) && lens.equals(camera.projectionMatrix);
      if (!U.detail.value || (!stage.stale && still && stage.turn % 6)) return;
      if (U.detail.value < 1 && !stage.stale && stage.turn % 3) return;
      previous.copy(camera.matrixWorld);
      lens.copy(camera.projectionMatrix);
      stage.stale = false;
      const plane = { mirror: 0, U: { uRefl: U.projection } };
      stage.reflect(camera, eye, plane, renderer, scene, pic);
      U.tMirror.value = pic.refl.texture;
      U.uFilled.value = pic.u.uFilled.value;
    },
    floor: (x, z) => heightAt(w, x, z),
    focus(eye) {
      resolution(eye, U.detail.value ** 1.5 * 54);
    },
    change({ changed, vertices }) {
      sites = caveSites(w);
      field.bake(sites);
      for (const part of parts) {
        if (!affected(w, part.bounds, changed, vertices, heights)) continue;
        group.remove(part.mesh);
        for (const child of part.mesh.children) child.geometry.dispose();
        part.mesh = section(carve(w, part.bounds), materials, part.bounds);
        group.add(part.mesh);
      }
      heights.set(w.heights);
    },
    dispose() {
      release(group);
      field.texture.dispose();
      for (const { value } of Object.values(maps)) freeTexture(value);
    },
  };
}

// An earthquake may touch distant cells in one transaction. Compare only the
// changed range, including the extra samples read by the sightline test.
function affected(w, [l, t, r, b], changed, vertices, previous) {
  for (const k of changed) {
    const x = 1 + (k % w.w),
      z = 1 + Math.floor(k / w.w);
    if (x >= l - 1 && x <= r && z >= t - 1 && z <= b) return true;
  }
  if (!vertices) return false;
  const left = Math.max(vertices[0], (l - 1) * 8 - 14);
  const top = Math.max(vertices[1], (t - 1) * 8 - 14);
  const right = Math.min(vertices[2], (r - 1) * 8 + 15);
  const bottom = Math.min(vertices[3], (b - 1) * 8 + 15);
  for (let j = top; j < bottom; j++) {
    for (let i = left; i < right; i++) {
      const k = i + j * w.nx;
      if (previous[k] !== w.heights[k]) return true;
    }
  }
  return false;
}
