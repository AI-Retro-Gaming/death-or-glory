import * as THREE from 'three';

const layers = {
  grass: [0, 1],
  sand: [4],
  'dry earth': [2],
  swamp: [4],
  'dirt path': [2],
  'paved road': [6],
  cobbles: [6],
  'forest floor': [3],
  'brown rock': [7, 8],
  ash: [7, 8],
  'cave floor': [5, 7],
  'dungeon floor': [6, 7],
  snow: [4],
  "ship's deck": [5],
};
/** Map named surfaces to the photographs needed by this climate. */
export function palette(world) {
  const set = new Set(world.palette.flatMap((name) => layers[name] ?? []));
  if (!world.closed && world.kind !== 'ships') {
    for (const i of [2, 4, 5, 7, 8]) set.add(i);
  }
  return [...set].sort();
}

/** Decode and combine the active material layers in a worker. */
export function surface(base, indices, aniso) {
  return new Promise((resolve, reject) => {
    const worker = new Worker(new URL('./pack.js', import.meta.url), { type: 'module' });
    worker.onerror = (e) => {
      worker.terminate();
      reject(new Error(e.message));
    };
    worker.onmessage = ({ data: { col, nor, S, L, error } }) => {
      worker.terminate();
      if (error) return reject(new Error(error));
      const arr = (d, srgb) => {
        const t = new THREE.DataArrayTexture(d, S, S, L);
        t.format = THREE.RGBAFormat;
        t.wrapS = t.wrapT = THREE.RepeatWrapping;
        t.minFilter = THREE.LinearMipmapLinearFilter;
        t.magFilter = THREE.LinearFilter;
        t.generateMipmaps = true;
        t.anisotropy = aniso;
        t.colorSpace = srgb ? THREE.SRGBColorSpace : THREE.NoColorSpace;
        t.needsUpdate = true;
        return t;
      };

      resolve({ col: arr(col, true), nor: arr(nor, false), indices });
    };
    worker.postMessage({ base, indices });
  });
}
