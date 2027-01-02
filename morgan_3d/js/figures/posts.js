import { heightAt } from '../world/world.js';

/** Metres of a cell. */
export const CELL = 4;
export const middle = (cell) => cell * CELL + CELL / 2;
/** Always the same chance for the same numbers. */
export const chance = (n, k) => {
  const s = Math.sin(n * 127.1 + k * 311.7) * 43758.5453;
  return s - Math.floor(s);
};

const HOUSES = ['house', 'hut', 'barn', 'chapel', 'city house', 'tent'];
/** What steps are loud on. */
const HARD = ['paved road', 'cobbles', 'dungeon floor', "ship's deck"];
const FLAT = ['bridge', 'plank', 'deck', 'dais'];
const SIDES = [[0, -1], [1, 0], [0, 1], [-1, 0]]; // prettier-ignore
/** How far from the middle of a house the men stand along its walls. */
const BESIDE_HOUSE = 2.42;
/** And how far before a throne. */
const BEFORE_THRONE = 1.05;
const NORTH_OR_SOUTH = 5;

/** How the men of a squad share a cell. */
export const ORDERS = {
  dense: { most: 9, columns: 3, gap: 1.05 },
  loose: { most: 6, columns: 3, gap: 1.3 },
  wide: { most: 4, columns: 2, gap: 1.75 },
};

/**
 * The places figures stand on: in blocks on open land, on the platforms of towers and walls, along the open sides of
 * houses, before a throne, and the ways between them. A height of null means: on the ground, wherever that is.
 */
export class Posts {
  #world;
  #sites = new Map();
  /** Walls and things by cell, or null when they have to be sorted anew. */
  #sorted = null;
  /** The height of a stage built over the land, or null beside it: (x, z) => metres; null while there is none. */
  stage = null;

  /** @param {object} world made by world/world.js */
  constructor(world) {
    this.#world = world;
  }

  /** The world has changed at these cells: gates, bridges, water. */
  forget() {
    this.#sites.clear();
    this.#sorted = null;
  }

  stand(x, y) {
    const { w, h, stand } = this.#world;
    return x > 0 && y > 0 && x <= w && y <= h ? stand[(y - 1) * w + x - 1] : null;
  }

  /** Something on the cell men have to climb or to walk round: { kind, x, z, h, along, open }. */
  at(x, y) {
    const key = x + y * 256;
    if (!this.#sites.has(key)) this.#sites.set(key, this.#site(x, y));
    return this.#sites.get(key);
  }

  /** Height of what one walks on at a place, without climbing walls. */
  floor(x, z) {
    const high = this.stage?.(x, z) ?? null;
    if (high !== null) return high;
    const stand = this.stand(Math.floor(x / CELL), Math.floor(z / CELL));
    const ground = heightAt(this.#world, x, z);
    if (!stand) return ground;
    if (FLAT.includes(stand.surface)) return Math.max(ground, stand.y);
    if (!stand.ramp) return ground;
    const { from, to, rise } = stand.ramp;
    const along = z / CELL - Math.floor(z / CELL);
    return from + (to - from) * (rise === 'south' ? along : 1 - along);
  }

  /** Whether steps are heard as on stone or wood: on streets and floors, and on whatever is built. */
  isHard(x, z) {
    if ((this.stage?.(x, z) ?? null) !== null) return true;
    const { w, ground } = this.#world;
    const [cx, cz] = [Math.floor(x / CELL), Math.floor(z / CELL)];
    return !!this.at(cx, cz) || HARD.includes(ground[(cz - 1) * w + cx - 1]);
  }

  /** Whether a place is inside the rock of a cave or the walls of a dungeon, where nobody ever comes. */
  isSolid(x, z) {
    const { w, h, closed, ground, cells } = this.#world;
    const [cx, cz] = [Math.floor(x / CELL), Math.floor(z / CELL)];
    if (!closed) return false;
    if (cx < 1 || cz < 1 || cx > w || cz > h) return true;
    const i = (cz - 1) * w + cx - 1;
    return ground[i] === 'nothing' && cells[i].thing !== 'shaft';
  }

  /** Height of the highest thing one can stand on. */
  top(x, z) {
    const ground = this.floor(x, z);
    const platform = this.height(Math.floor(x / CELL), Math.floor(z / CELL));
    return platform ? Math.max(ground, platform) : ground;
  }

  /** Height of the platform of a cell, or 0. */
  height(x, y) {
    return this.at(x, y)?.h ?? 0;
  }

  get waterLevel() {
    return this.#world.water.level;
  }

  /**
   * Places for n men who look towards `face`: { x, z, y, look }; `look` is the direction the place itself asks for.
   * @param {object} order one of ORDERS
   */
  places(x, y, n, face, order = ORDERS.dense) {
    const site = this.at(x, y);
    if (!site || site.kind === 'throne')
      return this.#block({ x: middle(x), z: site?.z ?? middle(y), h: null }, n, face, order);
    if (site.kind === 'tower') return this.#platform(site, n, face, order);
    if (site.kind === 'wall') return this.#rampart(site, n, face);
    return this.#house(site, n, face, chance(x * 31 + y * 7, 3));
  }

  /**
   * The way of one man over the cells of a path to his place. `offset` is his place in the block, so that a squad does not
   * melt into one line.
   * @returns {{ x: number, z: number, y: number | null }[]}
   */
  route(path, [dx, dz], place) {
    const way = [];
    const to = (x, z, y) => way.push({ x, z, y: y || null });
    let height = this.height(...path[0]);
    if (height) {
      const start = this.at(...path[0]);
      to(start.x + dx * 0.2, start.z + dz * 0.2, height);
    }
    for (let i = 1; i < path.length; i++) {
      const [x, y] = path[i];
      const site = this.at(x, y);
      const next = site?.h ?? 0;
      const before = this.at(...path[i - 1]);
      if (height && next < height) to(before.x, before.z, next); // down the stairs inside
      if (next) {
        const [cx, cz] = [site.x + dx * 0.16, site.z + dz * 0.16];
        if (next > height) to(cx, cz, height); // up them
        to(cx, cz, next);
      } else if (i < path.length - 1) {
        if (site && site.kind !== 'throne') {
          const [a, b] = [x - path[i - 1][0], y - path[i - 1][1]];
          const side = (dx * b - dz * a >= 0 ? 1 : -1) * 2.4;
          to(site.x + b * side, site.z - a * side);
        } else to(middle(x) + dx * 0.85, (site?.z ?? middle(y)) + dz * (site ? 0.3 : 0.85));
      }
      height = next;
    }
    to(place.x, place.z, place.y);
    return way;
  }

  #site(x, y) {
    const stand = this.stand(x, y);
    if (!stand) return null;
    const place = { x: middle(x), z: middle(y) };
    if (stand.surface === 'platform') return { kind: 'tower', ...place, h: stand.y };
    if (stand.front) return { kind: 'throne', x: place.x, z: place.z + stand.front * BEFORE_THRONE };
    if (stand.surface === 'rampart') {
      const { links = 0, x: px, z: pz } = this.#pieces(x, y).walls[0] ?? {};
      const along = links === NORTH_OR_SOUTH ? 'z' : links === 10 ? 'x' : null;
      const on = { x: px ?? place.x, z: pz ?? place.z, h: stand.y };
      return along ? { kind: 'wall', along, ...on } : { kind: 'tower', ...on };
    }
    if (stand.surface !== 'interior' || !this.#pieces(x, y).things.some(({ id }) => HOUSES.includes(id))) return null;
    const free = ([a, b]) => {
      const next = this.stand(x + a, y + b);
      return next?.walk && !['interior', 'platform', 'rampart'].includes(next.surface);
    };
    return { kind: 'house', ...place, open: SIDES.filter(free) };
  }

  #pieces(x, y) {
    this.#sorted ??= { walls: this.#sort(this.#world.walls), things: this.#sort(this.#world.things) };
    const key = x + y * 256;
    return { walls: this.#sorted.walls.get(key) ?? [], things: this.#sorted.things.get(key) ?? [] };
  }

  #sort(pieces) {
    const sorted = new Map();
    for (const piece of pieces) {
      const key = Math.floor(piece.x / CELL) + Math.floor(piece.z / CELL) * 256;
      if (!sorted.has(key)) sorted.set(key, []);
      sorted.get(key).push(piece);
    }
    return sorted;
  }

  #block({ x, z, h }, n, face, { columns, gap }, row = null) {
    const [cos, sin] = [Math.cos(face), Math.sin(face)];
    const rows = Math.ceil(n / columns);
    return Array.from({ length: n }, (_, i) => {
      const r = Math.floor(i / columns);
      const inRow = Math.min(columns, n - r * columns);
      const a = ((i % columns) - (inRow - 1) / 2) * gap;
      const b = row ? (row - r) * gap : ((rows - 1) / 2 - r) * gap;
      return { x: x + a * cos + b * sin, z: z + b * cos - a * sin, y: h };
    });
  }

  /** On a tower the first row stands at the battlements. */
  #platform(site, n, face, order) {
    const straight = (Math.round(face / (Math.PI / 2)) * Math.PI) / 2;
    if (n === 1) return [{ x: site.x + Math.sin(straight) * 0.75, z: site.z + Math.cos(straight) * 0.75, y: site.h }];
    return this.#block(site, n, straight, { ...order, gap: Math.min(order.gap, 0.98) }, order.columns === 3 ? 1 : 0.5);
  }

  /** On a wall in two rows, looking over it. */
  #rampart({ x, z, h, along }, n, face) {
    const side = (along === 'x' ? Math.cos(face) : Math.sin(face)) >= 0 ? 1 : -1;
    const look = along === 'x' ? (side > 0 ? 0 : Math.PI) : (side * Math.PI) / 2;
    const front = Math.ceil(n / 2);
    const gap = Math.min(0.82, (CELL - 0.6) / Math.max(1, front - 1));
    return Array.from({ length: n }, (_, i) => {
      const isFront = i < front;
      const inRow = isFront ? front : n - front;
      const u = ((isFront ? i : i - front) - (inRow - 1) / 2) * gap;
      const v = (n === 1 ? 0.1 : isFront ? 0.3 : -0.3) * side;
      return along === 'x' ? { x: x + u, z: z + v, y: h, look } : { x: x + v, z: z + u, y: h, look };
    });
  }

  /** Along the open walls of a house, most before the side they look to, backs to the wall. */
  #house({ x, z, open }, n, face, seed) {
    const facing = ([a, b]) => a * Math.sin(face) + b * Math.cos(face);
    const sides = open.length ? [...open].sort((a, b) => facing(b) - facing(a)) : [[0, 1]];
    const spots = [[0, 0], [0, -1.05], [0, 1.05], [1, -0.6], [1, 0.6], [2, -0.6], [2, 0.6], [3, 0], [0, 2.1], [1, 1.7]]; // prettier-ignore
    const free = spots.filter(([side]) => side < sides.length);
    return Array.from({ length: n }, (_, i) => {
      const [side, u] = free[i] ?? [0, 0];
      const [a, b] = sides[side];
      const jitter = (chance(seed * 1000 + i, 3) - 0.5) * 0.3;
      const out = BESIDE_HOUSE + jitter * 0.3;
      return { x: x + a * out + b * (u + jitter), z: z + b * out + a * (u + jitter), y: null, look: Math.atan2(a, b) };
    });
  }
}
