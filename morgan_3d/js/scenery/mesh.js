import * as THREE from 'three';
import { fill } from './vertices.js';

/** Prepare shared vertex arrays off the render thread, retaining the live world for edits. */
export function prepareGround({ nx, nz, xs, zs, heights, offset }) {
  return new Promise((resolve, reject) => {
    const worker = new Worker(new URL('./grid-worker.js', import.meta.url), { type: 'module' });
    worker.onerror = (e) => {
      worker.terminate();
      reject(Error(e.message));
    };
    worker.onmessage = ({ data }) => {
      worker.terminate();
      resolve(data);
    };
    worker.postMessage({ nx, nz, xs, zs, heights, offset });
  });
}

/** Each culling region indexes a common set of positions and normals. */
export function groundMesh(world, arrays) {
  const { xs, zs, nx, nz, heights: H } = world;
  const { P, N, f, cw, ch, blocks } = arrays;
  const ht = new THREE.DataTexture(f, cw, ch, THREE.RGBAFormat, THREE.FloatType);
  ht.needsUpdate = true;
  const pa = new THREE.BufferAttribute(P, 3),
    na = new THREE.BufferAttribute(N, 3);
  const pieces = [];
  for (const { i0, j0, i1, j1, I, lo, hi } of blocks) {
    const box = new THREE.Box3();
    box.set(new THREE.Vector3(xs[i0], lo, zs[j0]), new THREE.Vector3(xs[i1], hi, zs[j1]));
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', pa);
    g.setAttribute('normal', na);
    g.setIndex(new THREE.BufferAttribute(I, 1));
    g.boundingBox = box;
    g.boundingSphere = box.getBoundingSphere(new THREE.Sphere());
    g.userData = { i0, j0, i1, j1 };
    pieces.push(g);
  }

  function edit([left, top, right, bottom]) {
    const l = Math.max(0, left - 1),
      t = Math.max(0, top - 1),
      r = Math.min(nx, right + 1),
      b = Math.min(nz, bottom + 1);
    fill(world, arrays, l, t, r, b);
    ht.needsUpdate = true;
    for (const a of [pa, na]) {
      for (let j = t; j < b; j++) a.addUpdateRange((j * nx + l) * 3, (r - l) * 3);
      a.needsUpdate = true;
    }
    for (const g of pieces) {
      const { i0, j0, i1, j1 } = g.userData;
      if (i1 < l || i0 >= r || j1 < t || j0 >= b) continue;
      const box = g.boundingBox;
      for (let j = Math.max(j0, t); j <= Math.min(j1, b - 1); j++)
        for (let i = Math.max(i0, l); i <= Math.min(i1, r - 1); i++) {
          box.min.y = Math.min(box.min.y, H[j * nx + i]);
          box.max.y = Math.max(box.max.y, H[j * nx + i]);
        }
      box.getBoundingSphere(g.boundingSphere);
    }
  }
  return { pieces, edit, height: ht, hsize: new THREE.Vector2(cw, ch) };
}
