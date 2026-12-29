import { CELL, middle } from '../figures/posts.js';
import { heightAt } from '../world/world.js';

/** A fight takes so many cells to both sides of its middle and in depth. */
const [ASIDE, DEEP] = [2, 2];
/** So many rows there are between the fight and the eye, and so much higher than the row before may the ground be there. */
const TO_THE_EYE = 4;
const SIGHT = 0.27 * CELL;
/** What nobody has to look past. */
const LOW = ['stones', 'bones', 'grate', 'camp fire', 'chest', 'table', 'graves', 'tree stump', 'bed'];
/** Where the eye is, seen from the fight, in the order in which one likes it: south, north, east, west; and its yaw. */
const SIDES = [
  { x: 0, y: 1, yaw: 0 },
  { x: 0, y: -1, yaw: 180 },
  { x: 1, y: 0, yaw: 90 },
  { x: -1, y: 0, yaw: -90 },
];
/** What speaks against a place. */
const COSTS = {
  side: 0.3,
  beyond: 6,
  hidden: 0.5,
  built: 10,
  closed: 4,
  rock: 4,
  thing: 2.5,
  /** What hides it, in the rows from there to the eye; rock counts as so many tall things. */
  before: [2.5, 0.5, 0, 0],
  cliff: 1.5,
  /** For a metre between the highest and the lowest cell, beyond half a metre; for another ground; for a cell of way. */
  slope: 3,
  other: 0.5,
  way: 0.1,
};

/**
 * Places for the battle screen: open, level strips of the battlefield itself, on the ground of the fight and near it.
 */
export class Arenas {
  #world;
  #posts;
  /** By cell: what is in the way of men, how much stands there, the height of its middle. */
  #cells;

  /**
   * @param {object} world made by world/world.js
   * @param {import('../figures/posts.js').Posts} posts
   */
  constructor(world, posts) {
    this.#world = world;
    this.#posts = posts;
    this.#cells = world.cells.map((_, i) => this.#survey(i));
  }

  /**
   * @param {object} wish
   * @param {number[]} wish.cell where the fight is
   * @param {boolean} wish.isAfloat whether it needs water
   * @param {(x: number, y: number) => boolean} [wish.isHidden] cells the player has not seen yet: better others
   * @returns {{ x: number, z: number, yaw: number, open: number }} the middle of the best place, where the eye looks at
   *   it from, and for how many metres towards the eye nothing is in the way
   */
  find({ cell: [x, y], isAfloat = false, isHidden = () => false }) {
    const [w, h] = this.#world.play;
    const ground = this.#world.ground[this.#index(x, y)];
    let best = null;
    let least = Infinity;
    for (let b = 1; b <= h; b++)
      for (let a = 1; a <= w; a++)
        for (const [i, side] of SIDES.entries()) {
          const start = i * COSTS.side + Math.hypot(a - x, b - y) * COSTS.way;
          if (start >= least) continue;
          const cost = start + this.#cost([a, b], side, { ground, isAfloat, isHidden });
          if (cost < least) [least, best] = [cost, { cell: [a, b], side }];
        }
    const { cell, side } = best;
    const half = ((DEEP - 1) / 2) * CELL;
    const [px, pz] = [middle(cell[0]) + side.x * half, middle(cell[1]) + side.y * half];
    return { x: px, z: pz, yaw: side.yaw, open: this.#open(cell, side) };
  }

  /** How far it is from the middle of a place to the first row before it in which something hides the men. */
  #open([x, y], side) {
    const { height } = this.#cells[this.#index(x, y)];
    const row = strip(side).toEye.findIndex((cells, i) =>
      cells.some(([a, b]) => this.#hides(this.#cells[this.#index(x + a, y + b)], i, height)),
    );
    return row < 0 ? Infinity : (row + DEEP / 2) * CELL;
  }

  /** How much there is on a cell of a row before a place at a height that one cannot look over. */
  #hides(cell, row, height) {
    if (!cell) return 0;
    return cell.tall + (cell.height > height + (row + 1) * SIGHT ? 1 : 0);
  }

  #cost([x, y], side, wish) {
    const { cells, toEye } = strip(side);
    let cost = 0;
    let [low, high] = [Infinity, -Infinity];
    for (const [a, b, weight] of cells) {
      const cell = this.#cells[this.#index(x + a, y + b)];
      cost += weight * this.#room(cell, x + a, y + b, wish);
      if (cell) [low, high] = [Math.min(low, cell.height), Math.max(high, cell.height)];
    }
    toEye.forEach((row, i) => {
      for (const [a, b] of row) cost += COSTS.before[i] * this.#hides(this.#cells[this.#index(x + a, y + b)], i, low);
    });
    return cost + COSTS.slope * Math.max(0, high - low - 0.5);
  }

  /** What speaks against a cell for men who fight there. */
  #room(cell, x, y, { ground, isAfloat, isHidden }) {
    if (!cell) return COSTS.beyond;
    const isClosed = isAfloat ? !cell.isWet : cell.isClosed;
    return (
      cell.cost +
      (isClosed ? COSTS.closed : 0) +
      (cell.ground === ground ? 0 : COSTS.other) +
      (isHidden(x, y) ? COSTS.hidden : 0)
    );
  }

  #survey(i) {
    const { w, closed, cells, ground, stand, instances } = this.#world;
    const [x, y] = [(i % w) + 1, Math.floor(i / w) + 1];
    const { trees, walls, things } = instances[i];
    const tall = trees.length + walls.length + things.filter(({ id }) => !LOW.includes(id)).length;
    const isRock = closed && ground[i] === 'nothing';
    const isBuilt = !!this.#posts.at(x, y);
    return {
      tall: tall + (isRock ? COSTS.cliff : 0) + (isBuilt ? 1 : 0),
      ground: ground[i],
      isWet: !!cells[i].wet,
      isClosed: !stand[i].walk,
      cost: (isBuilt ? COSTS.built : 0) + (isRock ? COSTS.rock : 0) + COSTS.thing * tall,
      height: heightAt(this.#world, middle(x), middle(y)),
    };
  }

  #index(x, y) {
    const { w, h } = this.#world;
    return x > 0 && y > 0 && x <= w && y <= h ? (y - 1) * w + x - 1 : -1;
  }
}

const strips = new Map();

/** The cells of a row, seen from the middle of the one furthest from the eye: [x, y, weight]. */
const rowOf = (side, depth, weight = () => 1) =>
  Array.from({ length: ASIDE * 2 + 1 }, (_, i) => {
    const aside = i - ASIDE;
    return [aside * side.y + depth * side.x, aside * side.x + depth * side.y, weight(Math.abs(aside))];
  });

/** The cells of a place, and the rows from there to the eye. */
function strip(side) {
  if (strips.has(side)) return strips.get(side);
  const edge = (aside) => (aside === ASIDE ? 0.6 : 1);
  const cells = Array.from({ length: DEEP }, (_, depth) => rowOf(side, depth, edge)).flat();
  const toEye = Array.from({ length: TO_THE_EYE }, (_, i) => rowOf(side, DEEP + i));
  strips.set(side, { cells, toEye });
  return strips.get(side);
}
