import { DataTexture, RedFormat, RepeatWrapping, LinearFilter, LinearMipmapLinearFilter } from 'three';

// Three octaves of tileable value noise. Build once instead of hashing twelve corners per fragment.
export function turbulence() {
  const size = 256;
  const pixels = new Uint8Array(size * size);
  let seed = 219;
  for (const [period, weight] of [
    [16, 0.55],
    [34, 0.29],
    [70, 0.16],
  ]) {
    const knots = new Uint8Array(period * period);
    for (let i = 0; i < knots.length; i++) {
      seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
      knots[i] = seed >>> 24;
    }
    for (let j = 0; j < size; j++) {
      const y = (j * period) / size,
        row = Math.floor(y),
        a = row * period,
        b = ((row + 1) % period) * period;
      const v = y - row,
        t = v * v * (3 - 2 * v);
      for (let i = 0; i < size; i++) {
        const x = (i * period) / size,
          left = Math.floor(x),
          right = (left + 1) % period;
        const u = x - left,
          s = u * u * (3 - 2 * u);
        const lo = knots[a + left] * (1 - s) + knots[a + right] * s;
        const hi = knots[b + left] * (1 - s) + knots[b + right] * s;
        pixels[j * size + i] += weight * (lo * (1 - t) + hi * t);
      }
    }
  }
  const texture = new DataTexture(pixels, size, size, RedFormat);
  texture.wrapS = texture.wrapT = RepeatWrapping;
  texture.minFilter = LinearMipmapLinearFilter;
  texture.magFilter = LinearFilter;
  texture.generateMipmaps = true;
  texture.needsUpdate = true;
  return texture;
}
