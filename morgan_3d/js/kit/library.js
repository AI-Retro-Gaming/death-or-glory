import * as T from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { MeshoptDecoder } from 'three/addons/libs/meshopt_decoder.module.js';

function unpack(mesh) {
  // Identical detail and shadow primitives may share their compressed buffers.
  const g = mesh.geometry.clone();
  // Expand normalized positions before applying the quantization transform.
  for (const [key, a] of Object.entries(g.attributes)) {
    const data = new Float32Array(a.count * a.itemSize);
    for (let i = 0; i < a.count; i++) {
      for (let k = 0; k < a.itemSize; k++) data[i * a.itemSize + k] = a.getComponent(i, k);
    }
    g.setAttribute(key, new T.BufferAttribute(data, a.itemSize));
  }
  g.applyMatrix4(mesh.matrixWorld);
  g.computeBoundingSphere();
  mesh.material.dispose();
  return g;
}

/** Share decoded meshes between successive maps. */
export function library(root, material) {
  const loader = new GLTFLoader().setMeshoptDecoder(MeshoptDecoder);
  const pending = new Map();
  const parts = new Map();
  async function load(name) {
    const { scene } = await loader.loadAsync(root + name + '.glb');
    scene.updateMatrixWorld(true);
    const steps = {};
    scene.traverse((o) => {
      if (o.isMesh) steps[o.name] = unpack(o);
    });
    const layer = Math.round(steps.near.attributes.color.getW(0) * 16) - 8;
    if (layer >= 0) await material?.loadPaint(name, layer);
    parts.set(name, steps);
  }
  return {
    parts,
    need(items) {
      const jobs = [];
      for (const name of new Set(items.map((p) => p.name))) {
        if (typeof name !== 'string' || parts.has(name)) continue;
        if (!pending.has(name))
          pending.set(
            name,
            load(name).finally(() => pending.delete(name)),
          );
        jobs.push(pending.get(name));
      }
      return jobs.length ? Promise.all(jobs) : null;
    },
  };
}
