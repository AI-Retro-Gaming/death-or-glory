import * as THREE from 'three';
import { CELL, middle } from '../figures/posts.js';
import { landmarks } from './landmarks.js';
import { arrival, visit } from './routes.js';

/** So many places are shown at least where the land is known, and so far from each other they are, metres. */
const LEAST = 2;
const APART = 9 * CELL;
/** How far a leader, the goal of the mission, and at least a place that changes reach from their middle, metres. */
const [LEADER, GOAL, SPOT] = [4.6, 12, 8];
const CHEST = 1.2;
/** Changes of the land so near to each other are seen together, cells; so many places are visited for one event. */
const TOGETHER = 5;
const MOST = 2;
/** So long the eye goes round where water comes, and where something else changes, seconds. */
const LASTS = { flood: 5.2, other: 3 };

/** Shows the player the land: before a battle begins what is worth seeing, later the places where it changes. */
export class Guide {
  #camera;
  #field;
  #theatre;
  #clock;
  #hud;
  #change;

  /**
   * @param {object} parts
   * @param {import('./camera.js').Camera} parts.camera
   * @param {import('./battlefield.js').Battlefield} parts.field
   * @param {import('./theatre.js').Theatre} parts.theatre
   * @param {import('../play/clock.js').Clock} parts.clock
   * @param {() => import('../hud/hud.js').Hud} parts.hud
   * @param {(tiles: number[][]) => void} parts.change lets the land change
   */
  constructor({ camera, field, theatre, clock, hud, change }) {
    this.#camera = camera;
    this.#field = field;
    this.#theatre = theatre;
    this.#clock = clock;
    this.#hud = hud;
    this.#change = change;
  }

  /**
   * The flight over a new land.
   * @param {{ cell: number[], name: string, is_place: boolean }[]} sights leaders of the enemy and places
   * @param {boolean} isKnown whether the player may see the whole land
   */
  async arrive(sights, isKnown) {
    const { aim: end } = this.#camera;
    const [width, depth] = this.#field.size;
    const places = sights.map((sight) => this.#sight(sight));
    if (isKnown) this.#fill(places, end);
    await this.#fly(arrival({ end, size: { width, depth }, places, isKnown, air: this.#air() }));
  }

  /**
   * The land changes: the eye goes there, sees it happen and comes back.
   * @param {{ tiles: number[][], heard?: string[] }} event tiles as [x, y, tile, tile before]
   * @param {(x: number, y: number) => boolean} isHidden whether nobody sees what happens at a cell
   */
  async witness({ tiles, heard = [] }, isHidden) {
    const seen = tiles.filter(([x, y]) => !isHidden(x, y));
    const seconds = heard.includes('flood') ? LASTS.flood : LASTS.other;
    const places = clusters(seen).slice(0, MOST).map((cells) => ({ ...this.#spot(cells), seconds })); // prettier-ignore
    const happen = () => {
      this.#change(tiles);
      if (places.length) heard.forEach((what) => this.#theatre.hear(what, places[0].target));
    };
    if (!places.length) return happen();
    places[0].reached = happen;
    const { view, aim } = this.#camera;
    await this.#fly(visit(view, places, aim, this.#air()), this.#clock.pace);
  }

  async #fly(route, pace) {
    const hud = this.#hud();
    hud.hush(true);
    await this.#camera.fly(route, this.#field.heights(), pace);
    hud.caption('');
    hud.hush(false);
  }

  #air() {
    return { top: this.#field.heights(), isClear: (from, to) => this.#field.isClear(from, to) };
  }

  /** A leader where he stands, or a place. */
  #sight({ cell, name, is_place: isPlace }) {
    const target = this.#theatre.spot(cell);
    target.y += CHEST;
    const say = (text) => () => this.#hud().caption(text);
    return { target, reach: isPlace ? GOAL : LEADER, reached: say(name), left: say('') };
  }

  /** Where there is little to see otherwise the land itself has something. */
  #fill(places, end) {
    const isNew = ({ x, z }) => [...places, end].every(({ target }) => Math.hypot(target.x - x, target.z - z) > APART);
    for (const { x, z, reach } of landmarks(this.#field.world)) {
      if (places.length >= LEAST) return;
      if (isNew({ x, z })) places.push({ target: this.#ground(x, z, reach * 0.3), reach });
    }
  }

  /** The middle of some cells and how far they reach. */
  #spot(cells) {
    const mean = (i) => cells.reduce((sum, cell) => sum + middle(cell[i]), 0) / cells.length;
    const [x, z] = [mean(0), mean(1)];
    const reach = Math.max(...cells.map((cell) => Math.hypot(middle(cell[0]) - x, middle(cell[1]) - z)));
    return { target: this.#ground(x, z, CHEST), reach: SPOT + reach * 0.8 };
  }

  #ground(x, z, height) {
    return new THREE.Vector3(x, Math.max(this.#field.posts.floor(x, z), this.#field.world.water.level) + height, z);
  }
}

/** Cells that lie together, the largest group first. */
export function clusters(cells) {
  const out = [];
  for (const cell of cells) {
    const isNear = ([x, y]) => Math.max(Math.abs(x - cell[0]), Math.abs(y - cell[1])) <= TOGETHER;
    const near = out.filter((group) => group.some(isNear));
    for (const group of near) out.splice(out.indexOf(group), 1);
    out.push([...near.flat(), cell]);
  }
  return out.sort((a, b) => b.length - a.length);
}
