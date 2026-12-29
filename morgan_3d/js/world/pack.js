// The renderer consumes little-endian u16 heights, RGB8 textures and two
// flat streams of eight f32s per instance. Encoding images belongs to the host.
export function pack(w) {
  const xy = (id) =>
    w.things.filter((a) => a.id === id).map((p) => [Math.floor(p.x / 4) + 0.5, Math.floor(p.z / 4) + 0.5]);
  const road = [];
  for (let z = 1; z <= w.h; z++) {
    for (let x = 1; x <= w.w; x++) {
      if (w.ground[(z - 1) * w.w + x - 1] === 'paved road') road.push([x * 4 + 2, z * 4 + 2]);
    }
  }
  const meta = {
    xs: Array.from(w.xs),
    zs: Array.from(w.zs),
    lo: w.lo,
    hi: w.hi,
    mask: w.mask,
    far: w.far,
    trees: w.trees.length,
    stones: w.stones.length,
    road,
    sheep: xy('sheep'),
    stumps: xy('tree stump'),
  };
  const trees = Float32Array.from(w.trees.flatMap((a) => [a.x, a.y, a.z, a.height, a.yaw, a.type, a.tint, +a.near]));
  const stones = Float32Array.from(w.stones.flatMap((a) => [a.x, a.y, a.z, a.size, a.yaw, a.tilt, a.flat, a.kind]));
  return { meta, trees, stones, height: w.height, ...w.masks };
}
