import { smooth } from './lod.js';

/** Sample the same arrival and ebb field as the water vertex shader. */
export function floodHeight(uniforms, x, z, base) {
  const { x: time, y: ebb, z: mud } = uniforms.uFl.value;
  if (time <= 0) return base;
  const { width, height, data } = uniforms.tFl.value.image;
  if (x <= 0 || z <= 0 || x >= width - 1 || z >= height - 1) return base;
  const col = Math.floor(x);
  const row = Math.floor(z);
  const dx = x - col,
    dz = z - row;
  function read(channel) {
    const i = 4 * (col + row * width) + channel;
    const j = i + 4 * width;
    return (data[i] * (1 - dx) + data[i + 4] * dx) * (1 - dz) + (data[j] * (1 - dx) + data[j + 4] * dx) * dz;
  }
  const t = time - read(0),
    high = read(1);
  const surge = 0.42 * Math.exp(-(((t - 0.9) / 0.55) ** 2)) * smooth(base, 0.6, high) * mud;
  return base + (high - ebb * 2.6 - base) * smooth(0, 1.3, t) * (1 - smooth(0.55, 1, ebb)) + surge;
}
