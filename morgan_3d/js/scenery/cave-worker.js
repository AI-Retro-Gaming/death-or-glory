import { carve } from './karst.js';

self.onmessage = ({ data: w }) => {
  const chunks = [],
    transfer = [];
  for (let z = 1; z <= w.h; z += 6) {
    for (let x = 1; x <= w.w; x += 6) {
      const bounds = [x, z, Math.min(w.w + 1, x + 6), Math.min(w.h + 1, z + 6)];
      const surfaces = carve(w, bounds);
      chunks.push({ bounds, surfaces });
      for (const mesh of Object.values(surfaces)) {
        for (const a of Object.values(mesh)) if (a.buffer) transfer.push(a.buffer);
      }
    }
  }
  self.postMessage(chunks, transfer);
};
