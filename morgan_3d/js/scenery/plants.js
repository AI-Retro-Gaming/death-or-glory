import { makeAtlas } from './atlas.js';
import { release, pause } from './assets.js';
import { trees } from './trees.js';
import { grass } from './grass.js';
import { tufts } from './tufts.js';
import { stones } from './stones.js';
import { scrub } from './scrub.js';
import { herd } from './herd.js';

/** Keep shared photos and geometry sources separate from the instances of one world. */
export async function plants(stage, w, land) {
  const { data, scene, shared, renderer, sun } = stage;
  if (!data.atlas && w.trees.some((t) => t.kind !== 'palm')) data.atlas = await makeAtlas(renderer, data);
  const parts = new Map();
  const meadow = w.palette.includes('grass') && w.climate !== 'arid';
  const make = {
    trees: () => data.atlas && w.trees.some((t) => t.kind !== 'palm') && trees(w, data, sun, shared),
    stones: () => stones(w, data, shared, land),
    grass: () => meadow && grass(w, land),
    tufts: () => meadow && tufts(w, land, data, shared),
    scrub: () => scrub(w, land, shared),
    herd: () => herd(w, data, shared, land),
  };
  function replace(key) {
    const old = parts.get(key);
    if (old) release(old.group);
    parts.delete(key);
    const part = make[key]();
    if (part) {
      scene.add(part.group);
      parts.set(key, part);
    }
  }
  for (const key in make) {
    replace(key);
    await pause();
  }
  return {
    change({ parts: dirty }) {
      const has = (name) => dirty.includes(name);
      if (has('trees')) replace('trees');
      if (has('stones')) replace('stones');
      if (has('height') || has('masks')) {
        replace('grass');
        replace('tufts');
      }
      if (has('trees') || has('things') || has('masks')) replace('scrub');
      if (has('things')) replace('herd');
    },
    update(...args) {
      for (const p of parts.values()) p.update?.(...args);
    },
    /** Points that trees shall not hide. */
    reveal(points) {
      parts.get('trees')?.reveal(points);
    },
    dispose() {
      for (const p of parts.values()) release(p.group);
      parts.clear();
    },
  };
}
