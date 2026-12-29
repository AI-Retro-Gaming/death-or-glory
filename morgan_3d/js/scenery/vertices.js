/** Refresh a half-open range of vertices and the blade root lookup field. */
export function fill(world, arrays, left, top, right, bottom) {
  const { xs, zs, nx, nz, offset, heights: H } = world;
  const { P, N, f, cw, ch } = arrays;
  for (let j = top; j < bottom; j++)
    for (let i = left; i < right; i++) {
      const k = j * nx + i,
        a = Math.max(0, i - 1),
        b = Math.min(nx - 1, i + 1),
        c = Math.max(0, j - 1),
        d = Math.min(nz - 1, j + 1);
      P[k * 3] = xs[i];
      P[k * 3 + 1] = H[k];
      P[k * 3 + 2] = zs[j];
      const gx = (H[j * nx + b] - H[j * nx + a]) / (xs[b] - xs[a]),
        gz = (H[d * nx + i] - H[c * nx + i]) / (zs[d] - zs[c]),
        length = Math.sqrt(gx * gx + gz * gz + 1);
      N[k * 3] = -gx / length;
      N[k * 3 + 1] = 1 / length;
      N[k * 3 + 2] = -gz / length;

      if (i >= offset && j >= offset && i < offset + cw && j < offset + ch) {
        const o = 4 * ((j - offset) * cw + i - offset);
        f[o] = H[k];
        f[o + 1] = N[k * 3];
        f[o + 2] = N[k * 3 + 2];
      }
    }
}
