const CELL = 4;
const quarter = Math.PI / 2;
/** So many cells it is long and deep: along a wall, whose ends are not in the picture, and on a tower. */
const SIZES = { wall: [9, 3], tower: [4, 3] };
/** How high a course of its stones is, and how far from the middle of a cell its edge stands. */
const COURSE = 3.2;
const EDGE = 1.79;
/** So near, in metres, the stones are seen one by one; those below the floor never are. */
const [FINE, COARSE] = [27, 1];
const BLOCKS = ['square', 'tower'];
const [CROWN, KERB] = ['battlement', 'stone'];
/** So deep the kerb is let into the floor, metres: it must not hide the feet of the men behind it. */
const SUNK = 0.68;

/** The families of the kit it is built of. */
export const STONES = [...BLOCKS, CROWN, KERB];

/** How long and how deep it is, metres. */
export const sizeOf = (kind) => SIZES[kind].map((cells) => cells * CELL);

const random = (n) => {
  const s = Math.sin(n * 127.1 + 31.7) * 43758.5453;
  return s - Math.floor(s);
};

/**
 * The top of a wall or a tower, as wide as a fight needs it: battlements behind the men and, on a tower, at their sides;
 * towards the eye only a kerb, and under it the wall down to the ground.
 * @param {object} where
 * @param {'wall' | 'tower'} where.kind
 * @param {number} where.x its middle, metres
 * @param {number} where.z
 * @param {number} where.y the height of its floor
 * @param {number} where.yaw from where the eye looks, degrees: 0 from the south, 90 from the east
 * @param {number} where.ground the lowest ground below it
 * @returns {object[]} pieces as plan.js makes them
 */
export function terrace({ kind, x, z, y, yaw, ground }) {
  const [long, deep] = SIZES[kind];
  const turn = (yaw * Math.PI) / 180;
  const [sin, cos] = [Math.sin(turn), Math.cos(turn)];
  const items = [];
  const add = (name, right, near, height, { aside = 0, detail = FINE } = {}) =>
    items.push({
      name,
      x: x + right * cos + near * sin,
      y: height,
      z: z - right * sin + near * cos,
      yaw: turn + aside,
      sx: 1,
      sy: 1,
      sz: 1,
      detail,
      tint: 0.86 + 0.24 * random(items.length),
      keys: [],
      footprint: [],
    });
  for (let i = 0; i < long; i++)
    for (let k = 0; k < deep; k++) {
      const [right, near] = [(i - (long - 1) / 2) * CELL, (k - (deep - 1) / 2) * CELL];
      const block = BLOCKS[random(i * 7 + k * 3) < 0.5 ? 0 : 1];
      add(block, right, near, y - COURSE);
      if (!k) add(CROWN, right, near - EDGE, y, { aside: Math.PI });
      if (kind === 'tower' && !i) add(CROWN, right - EDGE, near, y, { aside: -quarter });
      if (kind === 'tower' && i === long - 1) add(CROWN, right + EDGE, near, y, { aside: quarter });
      if (k < deep - 1) continue;
      add(KERB, right, near + EDGE, y - SUNK);
      for (let low = y - 2 * COURSE; low > ground - COURSE; low -= COURSE)
        add(block, right, near, low, { detail: COARSE });
    }
  return items;
}
