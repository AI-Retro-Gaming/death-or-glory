import { fill } from './vertices.js';

self.onmessage = ({ data: world }) => {
  const { nx, nz, offset, heights: H } = world;
  const cw = nx - 2 * offset,
    ch = nz - 2 * offset;
  const P = new Float32Array(nx * nz * 3);
  const N = new Float32Array(P.length);
  const f = new Float32Array(cw * ch * 4);
  const arrays = { cw, ch, P, N, f, blocks: [] };
  fill(world, arrays, 0, 0, nx, nz);
  const transfer = [P.buffer, N.buffer, f.buffer];
  for (let j0 = 0; j0 < nz - 1; j0 += 80)
    for (let i0 = 0; i0 < nx - 1; i0 += 78) {
      const j1 = Math.min(nz - 1, j0 + 80),
        i1 = Math.min(nx - 1, i0 + 78),
        I = new Uint32Array((j1 - j0) * (i1 - i0) * 6);
      let n = 0;
      for (let j = j0; j < j1; j++)
        for (let i = i0; i < i1; i++) {
          const k = j * nx + i;
          I[n++] = k;
          I[n++] = k + nx;
          I[n++] = k + 1;
          I[n++] = k + 1;
          I[n++] = k + nx;
          I[n++] = k + nx + 1;
        }
      let lo = 1e9,
        hi = -1e9;
      for (let j = j0; j <= j1; j++)
        for (let i = i0; i <= i1; i++) {
          lo = Math.min(lo, H[j * nx + i]);
          hi = Math.max(hi, H[j * nx + i]);
        }

      arrays.blocks.push({ i0, j0, i1, j1, I, lo, hi });
      transfer.push(I.buffer);
    }
  self.postMessage(arrays, transfer);
};
