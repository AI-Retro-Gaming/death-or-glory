import { hash } from '../world/math.js';

/** Place a broken fringe of river cobbles and outcrops off the centre lanes. */
export function scree(world, land) {
  const out = [];
  const arid = world.climate === 'arid';
  for (let i = 0; i < world.cells.length; i++) {
    const cell = world.cells[i],
      x0 = 6 + (i % world.w) * 4,
      z0 = 6 + Math.floor(i / world.w) * 4;
    const cliff = cell.thing === 'mountain' || cell.thing === 'volcano';
    const stream = !arid && world.water.kind !== 'sea' && Math.abs(land.water(x0, z0)) < 3.7;
    if (!cliff && !stream && !(arid && hash(i, 6, world.seed) < 0.16)) continue;
    const count = cliff ? 5 : stream ? 54 : 5;
    for (let j = 0; j < count; j++) {
      const roll = (n) => hash(i, j * 19 + n, world.seed);
      const dx = 4 * roll(0) - 2,
        dz = 4 * roll(1) - 2;
      const x = x0 + dx,
        z = z0 + dz,
        y = land.floor(x, z);
      if (cell.walk && dx * dx + dz * dz < 1.65) continue;
      if (cliff && y < 1.3) continue;
      if (stream && !cliff) {
        const d = land.water(x, z);
        if (Math.abs(d - 0.09) > 0.46 || land.paved(x, z) < 0.52 || y > world.water.level + 0.66) continue;
      }
      const size = cliff ? 0.65 + roll(4) * 1.93 : (0.1 + roll(4) ** 2 * 0.49) * (arid ? 0.7 : 1);
      out.push(
        x,
        y - size * (cliff ? 0.21 : -0.055),
        z,
        size,
        roll(5) * 6.28,
        roll(6) - 0.5,
        cliff ? 0.75 + roll(7) * 1.14 : 0.38 + roll(7) * 0.37,
        Math.floor(roll(8) * 4),
      );
    }
  }
  return out;
}
