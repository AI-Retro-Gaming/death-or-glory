import { Body } from './body.js';
import { Man } from './man.js';
import { CELL, ORDERS, chance, middle } from './posts.js';

const BIG = 1.95;
/** Tints of the men of a squad: a little different, so that they are not copies of one. */
const SHADES = { own: [0.9, 0.92, 0.94, 0.14], enemy: [0.84, 0.82, 0.76, 0.22] };
/** The colours of the badges, for who is seen through a wall. */
const VEILS = { own: [1, 0.62, 0.12], ally: [0.16, 0.42, 1], enemy: [1, 0.09, 0.05] };

/** How the men of an outfit share a cell. */
function orderOf({ mount, family, model }) {
  if (mount || family === 'wing' || family === 'snake' || model.height > BIG) return ORDERS.wide;
  return family === 'man' ? ORDERS.dense : ORDERS.loose;
}

/** All men of one figure of the game. */
export class Troop {
  men = [];
  face = 0;
  #crowd;
  #posts;
  #outfits;
  #order;
  #joined = 0;
  #onFall;

  /**
   * @param {object} parts
   * @param {object} parts.figure as the game describes it
   * @param {object[]} parts.outfits see Wardrobe.dress
   * @param {import('./crowd.js').Crowd} parts.crowd
   * @param {import('./posts.js').Posts} parts.posts
   * @param {(man: Man, late: number) => void} [parts.onFall] somebody falls who was not struck down in a fight
   */
  constructor({ figure, outfits, crowd, posts, onFall = () => {} }) {
    this.id = figure.id;
    this.cell = [figure.x, figure.y];
    this.side = figure.side;
    this.look = figure.look;
    this.isLeader = figure.kind === 'lead';
    this.strength = figure.le;
    this.mover = figure.move_class;
    this.#crowd = crowd;
    this.#posts = posts;
    this.#outfits = outfits;
    this.#onFall = onFall;
    this.#order = orderOf(outfits[0]);
    this.face = this.side === 'enemy' ? 0 : Math.PI;
    while (this.men.length < this.#wanted) this.#join();
    this.#rank();
    for (const man of this.men) man.jumpTo(man.post, man.post.look ?? this.face);
    this.step(0);
  }

  get alive() {
    return this.men.filter((man) => !man.isDead);
  }

  /** So many men are there although they have been lost. */
  get surplus() {
    return Math.max(0, this.alive.length - this.#wanted);
  }

  get outfits() {
    return this.#outfits;
  }

  get isWalking() {
    return this.men.some((man) => man.isWalking && !man.isDead);
  }

  get shoots() {
    return this.#outfits[0].shoots;
  }

  /** The place over the heads of the men, for badges and numbers. */
  head(out) {
    const men = this.alive.length ? this.alive : this.men;
    const mean = (value) => men.reduce((sum, man) => sum + value(man), 0) / (men.length || 1);
    const height = Math.max(0, ...men.map((man) => man.body.top));
    return out.set(mean((man) => man.x), height, mean((man) => man.z)); // prettier-ignore
  }

  /** Walks the cells of a path. */
  walk(path) {
    const [from, to] = path.slice(-2);
    if (to) this.face = Math.atan2(to[0] - from[0], to[1] - from[1]);
    this.cell = path.at(-1);
    this.#rank();
    for (const man of this.alive) {
      man.look = null;
      man.way = this.#route(path, man);
    }
  }

  /** Everybody back to his place in the own cell. */
  home() {
    this.#rank();
    const site = this.#posts.at(...this.cell);
    for (const man of this.alive) {
      const { post } = man;
      man.look = null;
      man.way = [];
      if (man.y !== post.y) {
        if (man.y) man.way.push({ x: man.x, z: man.z, y: man.y });
        if (post.y) man.way.push({ x: site.x, z: site.z, y: null }, { x: site.x, z: site.z, y: post.y });
      }
      man.way.push({ x: post.x, z: post.z, y: post.y });
    }
  }

  turn(face) {
    this.face = face;
    this.home();
  }

  set shown(on) {
    for (const man of this.men) man.body.shown = on;
  }

  /** All do the same, not all at once. */
  act(role, { spread = 0.35, ...how } = {}) {
    for (const man of this.alive) {
      const moves = man.moves[role];
      man.act(moves[Math.floor(Math.random() * moves.length)], {
        ...how,
        late: (how.late ?? 0) + Math.random() * spread,
      });
    }
  }

  /** So many are left: whoever is too many falls, whoever is missing comes. */
  setStrength(strength) {
    this.strength = strength;
    this.suffer();
    this.alive.slice(0, this.surplus).forEach((man, i) => {
      man.fall(i * 0.12);
      this.#onFall(man, i * 0.12);
    });
    if (this.alive.length >= this.#wanted) return;
    while (this.alive.length < this.#wanted) {
      const man = this.#join();
      const [x, y] = this.cell;
      const aside = (k) => (chance(this.men.length, k) - 0.5) * (CELL / 4);
      man.jumpTo({ x: middle(x) + aside(5), z: middle(y) + aside(6), y: this.#posts.height(x, y) || null }, this.face);
    }
    this.home();
  }

  /** What a leader has lost by now is seen on him. */
  suffer() {
    if (this.isLeader) this.men.forEach((man) => man.body.left(this.strength));
  }

  arrive() {
    this.men.forEach((man) => man.arrive());
  }

  step(dt) {
    this.men.forEach((man) => man.step(dt, this.face));
    this.men = this.men.filter((man) => !man.isGone);
  }

  leave() {
    this.men.forEach((man) => man.leave());
    this.men = [];
  }

  /** Men that are seen for the strength that is left: large ones stand for several. */
  get #wanted() {
    if (this.strength <= 0) return 0;
    if (this.isLeader) return 1;
    const { most } = this.#order;
    return Math.min(most, Math.ceil(most < 9 ? (this.strength * most) / 9 : this.strength));
  }

  #join() {
    const man = this.recruit(this.#joined++);
    this.men.push(man);
    return man;
  }

  /** A man of this troop who does not belong to its men: whoever asks for him leads him. The same number, the same man. */
  recruit(number) {
    const luck = (k) => chance(this.id * 9 + number, k);
    const [r, g, b, more] = SHADES[this.side] ?? SHADES.own;
    const own = { veil: VEILS[this.side] };
    if (!this.isLeader) {
      own.size = 0.965 + 0.07 * luck(5);
      own.tint = [r + more * luck(1), g + more * luck(2), b + more * luck(3)];
    }
    const outfit = this.#outfits[Math.floor(luck(4) * this.#outfits.length)];
    const body = new Body(this.#crowd, outfit, own);
    if (this.isLeader) body.left(this.strength);
    // neither the man beside him nor the one behind him stands as he does
    const turn = this.id + number + Math.floor(number / 3);
    const man = new Man(body, this.#posts, { mover: this.mover, luck, turn });
    return Object.assign(man, { isLeader: this.isLeader, isHero: this.isLeader && this.side !== 'enemy' });
  }

  /** Gives everybody his place in the cell. */
  #rank() {
    const men = this.alive;
    const [x, y] = this.cell;
    const places = this.#posts.places(x, y, men.length, this.face, this.#order);
    men.forEach((man, i) => {
      const post = { ...places[i] };
      if (post.y === null && post.look === undefined && men.length > 1) {
        post.x += man.scatter[0];
        post.z += man.scatter[1];
      }
      man.post = post;
      man.place = post.look ?? null;
    });
  }

  #route(path, { post }) {
    const [x, y] = this.cell;
    const inside = (offset) => Math.max(-1.3, Math.min(1.3, offset));
    const offset = [inside(post.x - middle(x)), inside(post.z - middle(y))];
    if (this.mover !== 'flier') return this.#posts.route(path, offset, post);
    const over = path.slice(1, -1).map(([a, b]) => ({ x: middle(a) + offset[0], z: middle(b) + offset[1], y: null }));
    return [...over, { x: post.x, z: post.z, y: post.y }];
  }
}
