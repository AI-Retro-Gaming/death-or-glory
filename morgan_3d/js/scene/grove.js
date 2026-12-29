import { CELL } from '../figures/posts.js';

/** Crowns as shares of the height of the tree: where they begin, and how far they reach from the trunk. */
const CROWNS = { fir: [0.05, 0.25], palm: [0.72, 0.3], other: [0.25, 0.34] };
/** The way between two points is looked at in steps of so many metres. */
const STEP = 0.3;

const cellOf = (x, z) => `${Math.floor(x / CELL)},${Math.floor(z / CELL)}`;

/** How far the crown reaches at a share of the height: a fir is a cone, the others are round. */
function reach(kind, share) {
  const [start, wide] = CROWNS[kind] ?? CROWNS.other;
  if (share < start || share > 1) return 0;
  const up = (share - start) / (1 - start);
  return wide * (kind === 'fir' ? 1 - up : Math.sqrt(1 - (2 * up - 1) ** 2));
}

/** The trees of a battlefield as something one cannot look through. */
export class Grove {
  #cells = new Map();

  /** @param {{ x: number, y: number, z: number, height: number, kind: string }[]} trees */
  constructor(trees) {
    for (const tree of trees) {
      const key = cellOf(tree.x, tree.z);
      if (!this.#cells.has(key)) this.#cells.set(key, []);
      this.#cells.get(key).push(tree);
    }
  }

  /** Whether leaves hang between two points. */
  hides(from, to) {
    const steps = Math.ceil(from.distanceTo(to) / STEP);
    const point = from.clone();
    for (let i = 0; i <= steps; i++) if (this.#isInside(point.lerpVectors(from, to, i / steps))) return true;
    return false;
  }

  #isInside({ x, y, z }) {
    for (let a = -CELL; a <= CELL; a += CELL)
      for (let b = -CELL; b <= CELL; b += CELL)
        for (const tree of this.#cells.get(cellOf(x + a, z + b)) ?? []) {
          const wide = tree.height * reach(tree.kind, (y - tree.y) / tree.height);
          if (Math.hypot(x - tree.x, z - tree.z) < wide) return true;
        }
    return false;
  }
}
