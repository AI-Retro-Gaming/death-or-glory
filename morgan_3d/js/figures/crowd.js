import * as THREE from 'three';
import { rests } from '../scenery/shadows.js';
import { Sight } from './copies.js';

const STEPS = ['near', 'less', 'far', 'dot'];
/**
 * Metres through the normal lens at which a step of detail gives way to the next: it comes back below the first number
 * and goes above the second. In between whatever is shown stays, so that nothing changes to and fro.
 */
const BANDS = [
  [12, 15.5],
  [31, 40],
  [92, 112],
];
/** Seconds in which one step becomes the other. */
const FADE = 0.2;
const NOTHING = [1, 1, 1];
/** What can cover a figure, in the order of the shaders, and how many steps there are from clean to covered. */
const COATS = ['red', 'dark', 'embers', 'soot', 'frost', 'acid'];
const THICKEST = 7;
/** How the last number of a copy is made up, see shaders.js. */
const UNITS = { dye: 2, coat: 4, kind: 32, parts: 256 };
/** Added to the number of a part when there is nothing but that. */
const ONLY = 64;
const DOT = STEPS.length - 1;

/** So many more or fewer lost life points are seen on somebody in a second. */
const OPENS = 7;

/** One copy of a model: where it is and which moment of which movements it shows. */
class Copy {
  position = new THREE.Vector3();
  yaw = 0;
  shown = true;
  /** Rows of the two strongest movements and the share of the second; see turn for a part that flies. */
  rows = [0, 0, 0];
  /** Number of the step of detail that is shown, null while the copy is out of sight; the one before, as it fades. */
  #step = null;
  #before = null;
  #fade = 1;
  #dye;
  /** How much covers it, 0 to 1, and what. */
  #coat = 0;
  #kind = 0;
  /** The parts that are missing, a bit for each; number of the one that is all there is of it. */
  #lost = 0;
  #only = 0;
  /** So many life points he has lost (injuries.js), and how many of them are seen by now. */
  injured = 0;
  #hurt = 0;

  constructor(model, { size, tint, dye, veil = null }) {
    this.model = model;
    this.size = size;
    this.tint = tint;
    this.#dye = dye ? UNITS.dye : 0;
    /** Colour in which it is seen through walls, or null. */
    this.veil = veil;
  }

  /** Size, what covers it and what is missing in one number; `worn`: of the figure itself, not of what it holds. */
  wear(worn) {
    const parts = this.#only ? ONLY + this.#only : this.#lost;
    const coat = Math.round(this.#coat * THICKEST) * UNITS.coat + this.#kind * UNITS.kind;
    return this.size + (worn ? this.#dye : 0) + coat + parts * UNITS.parts;
  }

  /** More blood or something else (COATS) covers it, up to a limit. */
  stain(what, much, most = 1) {
    const kind = COATS.indexOf(what);
    if (kind < 0) return;
    this.#kind = kind;
    this.#coat = Math.max(this.#coat, Math.min(most, this.#coat + much));
  }

  /** A part of it is gone. */
  lose(name) {
    this.#lost |= this.model.parts.known[name].bit;
  }

  /** From now on nothing but one part of it, in the place and the moment of another copy. */
  cut(name, { position, yaw, rows, injured }) {
    this.#only = this.model.parts.known[name].number;
    this.injured = injured;
    this.position.copy(position);
    this.yaw = yaw;
    this.rows = [...rows];
  }

  /** It moves no more, but can turn over. */
  freeze() {
    const [a, b, share] = this.rows;
    this.rows = [share > 0.5 ? b : a, 0, -1];
  }

  /** How far a part that flies has turned over, radians. */
  get turn() {
    return this.rows[1];
  }

  set turn(angle) {
    this.rows[1] = angle;
  }

  /** How far a part has to turn over until two points of it, as they are now, are at the same height, radians. */
  level(from, to) {
    const { x, y, z } = to.clone().sub(from);
    return Math.atan2(y, x * Math.sin(this.yaw) + z * Math.cos(this.yaw));
  }

  /**
   * @param {[object, number, number][]} parts moves with time and weight; the two strongest are shown, each by how much
   *   it is stronger than the third: when that one takes the place of another, nothing jumps
   */
  show(parts) {
    const [a, b, c] = [...parts].sort((one, other) => other[2] - one[2]);
    const rest = c?.[2] ?? 0;
    const { poses } = this.model;
    this.rows[0] = poses.row(a[0], a[1]);
    this.rows[2] = b && b[2] - rest > 0.002 ? (b[2] - rest) / (a[2] + b[2] - 2 * rest) : 0;
    if (this.rows[2]) this.rows[1] = poses.row(b[0], b[1]);
  }

  /**
   * Chooses the steps of detail for this distance.
   * @returns {[string, number][]} steps with the visible share of each; a negative one is what the other leaves free
   */
  steps(distance, dt) {
    const isNew = this.#step === null;
    const more = this.injured - this.#hurt;
    this.#hurt += isNew ? more : Math.sign(more) * Math.min(Math.abs(more), OPENS * dt);
    let step = this.#step ?? 0;
    while (step < BANDS.length && distance > BANDS[step][1]) step++;
    while (step > 0 && distance < BANDS[step - 1][0]) step--;
    if (step !== this.#step) {
      this.#before = isNew ? null : this.#step;
      this.#fade = isNew ? 1 : 0;
      this.#step = step;
    }
    this.#fade = Math.min(1, this.#fade + dt / FADE);
    if (this.#fade === 1) return [[STEPS[step], 1]];
    return [[STEPS[step], this.#fade], [STEPS[this.#before], this.#fade - 1]]; // prettier-ignore
  }

  /** How many of the life points he has lost are seen on him: a wound opens and closes before one's eyes. */
  get hurt() {
    return this.#hurt;
  }

  /** So far away that the badge says all there is to say. */
  get isDot() {
    return this.#step === DOT;
  }

  /** Out of sight: the next time it is there at once as it should be. */
  forget() {
    this.#step = null;
  }

  /** The place of a joint in the world, or of a point so far along what the joint holds, metres. */
  joint(index, out, along = 0) {
    return this.#place((row, to) => this.model.poses.point(index, row, to, along), out);
  }

  /** Where a place of its body is in the world: { joint, at }, see parts.js. */
  spot({ joint, at }, out) {
    return this.#place((row, to) => this.model.poses.carry(joint, row, at, to), out);
  }

  #place(find, out) {
    const [a, b, share] = this.rows;
    find(a, out);
    if (share > 0) out.lerp(find(b, new THREE.Vector3()), share);
    const [sin, cos] = [Math.sin(this.yaw), Math.cos(this.yaw)];
    const { x, y, z } = out.multiplyScalar(this.size);
    return out.set(x * cos + z * sin, y, z * cos - x * sin).add(this.position);
  }
}

/** Draws any number of figures: chooses for every copy which steps of detail are seen, one fading into the next. */
export class Crowd {
  #copies = new Set();
  #sight = new Sight();
  #cascades;
  #values = new Float32Array(13);

  /** @param {THREE.DirectionalLight[]} cascades with userData.box, the part of the land each shadow map holds */
  constructor(cascades) {
    this.#cascades = cascades;
  }

  add(model, options) {
    const copy = new Copy(model, options);
    this.#copies.add(copy);
    return copy;
  }

  remove(copy) {
    this.#copies.delete(copy);
  }

  /**
   * Chooses what is drawn: once per picture, when the shadow maps have found their places.
   * @param {import('./model.js').Model[]} models
   * @param {object} view { camera, eye, zoom, waterLevel, dt, unveils }; unveils: who is hidden shines through walls
   */
  draw(models, view) {
    const seen = models.flatMap((model) => model.seen);
    seen.forEach((copies) => copies.clear());
    this.#sight.set(view.camera, view.waterLevel);
    for (const copy of this.#copies) if (copy.shown) this.#draw(copy, view);
    seen.forEach((copies) => copies.done());
    this.#cascades.forEach((cascade, i) => rests(cascade) || this.#shade(models, cascade, i));
  }

  #draw(copy, { eye, zoom, dt, unveils }) {
    const { position, model } = copy;
    const reach = model.height * copy.size;
    if (!this.#sight.has(position.x, position.y + reach / 2, position.z, reach * 0.9)) return copy.forget();
    // a big figure keeps its detail for longer
    const distance = (position.distanceTo(eye) * zoom * 1.8) / Math.max(1.8, reach);
    for (const [step, share] of copy.steps(distance, dt))
      for (const { copies, worn } of model.steps[step])
        this.#put(copies, copy, share, worn ? copy.tint : NOTHING, worn);
    if (unveils && copy.veil && !copy.isDot)
      for (const { copies } of model.steps.veil) this.#put(copies, copy, 1, copy.veil, true);
  }

  #shade(models, cascade, i) {
    const { box } = cascade.userData;
    const lists = models.map((model) => model.steps.shadow[i]);
    lists.flat().forEach((copies) => copies.clear());
    for (const copy of this.#copies) {
      const { x, y, z } = copy.position;
      const reach = copy.model.height * copy.size;
      const inside = (axis, middle) =>
        Math.abs(x * axis.x + (y + reach / 2) * axis.y + z * axis.z - middle) < box.h + reach;
      if (copy.shown && inside(box.X, box.x) && inside(box.Y, box.y))
        for (const copies of copy.model.steps.shadow[i]) this.#put(copies, copy, 1, copy.tint, true);
    }
    lists.flat().forEach((copies) => copies.done());
  }

  #put(copies, copy, share, tint, worn) {
    const { position, yaw, rows } = copy;
    const v = this.#values;
    v[0] = position.x;
    v[1] = position.y;
    v[2] = position.z;
    v[3] = yaw;
    v[4] = rows[0];
    v[5] = rows[1];
    v[6] = rows[2];
    v[7] = share;
    v[8] = tint[0];
    v[9] = tint[1];
    v[10] = tint[2];
    v[11] = copy.wear(worn);
    v[12] = copy.hurt;
    copies.put(v);
  }
}
