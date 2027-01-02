import { change } from '../world/world.js';
import { Posts, middle } from '../figures/posts.js';
import { Arenas } from './arena.js';
import { Board } from './board.js';
import { Fog } from './fog.js';
import { Grove } from './grove.js';
import { isOn, lookout } from './lookout.js';
import { Skyline } from './skyline.js';

/** Share of the time until a battlefield is ready that goes into making the landscape. */
const MAKING = 0.15;
/** Hills are looked for in steps of so many metres. */
const GROUND_STEP = 0.4;

const wetness = ({ ground }) => (ground.includes('water') ? 'water' : 'land');

/** The land of a mission as it stands in the picture: landscape, buildings, places for figures, marks on the ground. */
export class Battlefield {
  /** The generated landscape (world/world.js), null before the first mission. */
  world = null;
  posts = null;
  board = null;
  fog = null;
  /** Whether fog and marks lie over the land: not on the battle screen. */
  isMarked = true;
  #base;
  #stage;
  #kit;
  #town = null;
  /** The trees one cannot look through, null until somebody asks. */
  #grove = null;
  /** Places for the battle screen, null until somebody asks. */
  #arenas = null;

  /**
   * @param {object} parts
   * @param {string} parts.base address of the view
   * @param {import('../scenery/stage.js').Stage} parts.stage
   * @param {object} parts.kit the buildings (kit/index.js)
   */
  constructor({ base, stage, kit }) {
    this.#base = base;
    this.#stage = stage;
    this.#kit = kit;
    stage.before.add((camera, eye, zoom) => this.#town?.update(eye, zoom));
  }

  /**
   * @param {import('../game/field.js').Field} field
   * @param {(share: number) => void} step tells how far it is, 0 … 1
   */
  async open(field, step) {
    step(0);
    const world = await this.#generate(field);
    step(MAKING);
    this.#close();
    const raising = this.#kit.raise(world);
    const { light } = field;
    await this.#stage.show(world, { light, step: (share) => step(MAKING + share * (1 - MAKING)) });
    this.#town = await raising;
    if (this.#town.lights?.length) this.#stage.lights(this.#town.lights);
    await this.#stage.prepare();
    this.world = world;
    this.posts = new Posts(world);
    this.board = new Board(world, this.posts, this.#stage.pic);
    this.fog = new Fog(world, this.#stage.pic);
  }

  /**
   * Gates open, bridges fall, water rises: [x, y, tile][].
   * @returns the cells the water has come to or gone from, as the flood of the effects wants them
   */
  change(tiles) {
    if (!this.world) return [];
    const cells = tiles.map(([x, y, tile]) => ({ x, y, tile }));
    const at = ({ x, y }) => wetness(this.world.cells[(y - 1) * this.world.w + x - 1]);
    const before = cells.map(at);
    const done = change(this.world, cells);
    if (!done.changed.length) return [];
    this.#stage.change(this.world, done);
    this.#town.change(this.world, done);
    this.posts.forget();
    this.#grove = this.#arenas = null;
    this.board.survey(this.posts);
    const { level } = this.world.water;
    return cells
      .map((cell, i) => {
        const [x, z] = [middle(cell.x), middle(cell.y)];
        return { x, y: level, z, ground: this.#stage.floor(x, z), from: before[i], to: at(cell) };
      })
      .filter(({ from, to }) => from !== to);
  }

  /** Another time of day or weather over the same land. */
  shine(light) {
    if (this.world) this.#stage.shine(light);
  }

  /** What covers each cell: 'water' or 'land'. */
  waters() {
    return this.world.cells.map(wetness);
  }

  /** Furniture and houses step aside where somebody stands in them; who stands along the walls needs no room. */
  occupy(cells) {
    const isInside = (key) => !this.posts.at(...key.split(',').map(Number))?.open?.length;
    this.#town?.occupy(new Set([...cells].filter(isInside)));
  }

  /** Tells the height of whatever the eye could run into: ground, towers, houses, trees. */
  heights() {
    const skyline = new Skyline(this.world.trees, this.#town.boxes());
    return (x, z) => Math.max(this.#stage.floor(x, z), skyline.top(x, z));
  }

  /**
   * The best place for the battle screen: on the wall or the tower where the fight is (lookout.js), else on open ground
   * near it (arena.js).
   * @returns {{ x: number, z: number, yaw: number, open: number, leave: () => void }} `leave`: nobody needs it any more
   */
  arena(wish) {
    const site = this.posts.at(...wish.cell);
    if (site?.h) return this.#climb(site);
    this.#arenas ??= new Arenas(this.world, this.posts);
    return { ...this.#arenas.find(wish), leave: () => {} };
  }

  #climb(site) {
    const top = this.heights();
    const land = (x, z) => ({ top: top(x, z), ground: this.#stage.floor(x, z) });
    const place = lookout(site, land, this.size);
    const strike = this.#town.raise(place);
    this.posts.stage = (x, z) => (isOn(place, x, z) ? place.y : null);
    const leave = () => {
      strike();
      this.posts.stage = null;
    };
    return { x: place.x, z: place.z, yaw: place.yaw, open: Infinity, leave };
  }

  /** Whether neither walls, houses and trees nor the ground stand between two points. */
  isClear(from, to) {
    const steps = Math.ceil(from.distanceTo(to) / GROUND_STEP);
    const point = from.clone();
    for (let i = 0; i < steps; i++) {
      point.lerpVectors(from, to, i / steps);
      if (point.y < this.posts.floor(point.x, point.z) + 0.1) return false;
    }
    this.#grove ??= new Grove(this.world.trees);
    return !this.#town.blocks(from, to) && !this.#grove.hides(from, to);
  }

  /** Metres from the west and from the north to the far edges. */
  get size() {
    return this.world.play.map((cells) => (cells + 2) * 4);
  }

  #generate(field) {
    const map = { w: field.width, h: field.height, set: field.set, tiles: field.tiles() };
    const worker = new Worker(new URL('./generate.js', import.meta.url), { type: 'module' });
    const made = new Promise((resolve, reject) => {
      worker.onmessage = ({ data: { world, error } }) => (error ? reject(new Error(error)) : resolve(world));
      worker.onerror = (event) => reject(new Error(event.message));
    });
    worker.postMessage({ base: this.#base, map });
    return made.finally(() => worker.terminate());
  }

  #close() {
    this.#town?.dispose();
    this.board?.dispose();
    this.fog?.dispose();
    this.#town = this.board = this.fog = this.world = this.#grove = this.#arenas = null;
  }
}
