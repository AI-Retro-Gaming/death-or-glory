import * as THREE from 'three';
import { Troop } from '../figures/troop.js';
import { eyesOf, findShot } from './shots.js';

const { radToDeg } = THREE.MathUtils;
/** Two who stand further apart are shown one by one, metres. */
const TOGETHER = 13;
/** Nobody but the speakers stands so near to what the eye looks along. */
const CLEAR = 2.3;
/** Light on faces while somebody speaks. */
const LAMP = 0.6;
const GUEST = -1;

/**
 * A conversation on the battlefield: the eye goes to who speaks, past the shoulder of who listens. Speakers without a
 * figure on the map are there as guests as long as they talk.
 */
export class Dialogue {
  #screen;
  #speaker = null;
  #listener = null;
  #guest = null;
  #hidden = new Set();
  /** Counts pages and ends: a guest who arrives after that is not needed any more. */
  #turn = 0;

  /** @param {import('./screen.js').Screen} screen */
  constructor(screen) {
    this.#screen = screen;
  }

  /** @param {{ at: number[], guest: string }} page who speaks stands at this cell; `guest`: the look of a guest there */
  async show({ at, guest }) {
    const { theatre, camera, stage } = this.#screen;
    if (!at) return;
    const turn = ++this.#turn;
    stage.shared.uLamp.value = LAMP;
    if (guest) await this.#invite(guest, at);
    if (turn !== this.#turn) return;
    const speaker = this.#guest?.cell.join() === at.join() ? this.#guest : theatre.at(...at);
    this.#reveal();
    if (!speaker?.alive.length) return camera.look(...at);
    if (speaker !== this.#speaker) this.#listener = this.#speaker;
    this.#speaker = speaker;
    const listener = this.#listener?.alive.length && this.#distance() < TOGETHER ? this.#listener : null;
    const [man] = speaker.alive;
    man.act(man.moves.talk[0]);
    this.#shoot(man, listener?.alive[0] ?? null);
  }

  #distance() {
    const [a, b] = [this.#speaker.alive[0], this.#listener.alive[0]];
    return Math.hypot(a.x - b.x, a.z - b.z);
  }

  /** Turns the two to each other and brings the eye to where it sees who speaks. */
  #shoot(man, listener) {
    const { camera, field } = this.#screen;
    const { from, look } = findShot(man, listener, (a, b) => field.isClear(a, b));
    man.look = look;
    if (listener) listener.look = look + Math.PI;
    const target = eyesOf(man);
    const tall = man.body.height;
    const away = from.distanceTo(target);
    target.y -= tall * 0.1;
    const line = from.clone().sub(target);
    const lens = 2 * radToDeg(Math.atan((tall * 0.42) / away));
    const view = {
      target,
      distance: line.length(),
      yaw: radToDeg(Math.atan2(line.x, line.z)),
      tilt: radToDeg(Math.asin(line.y / line.length())),
      lens: Math.min(38, Math.max(9, lens)),
    };
    camera.shoot(view, true);
    this.#clear(from, eyesOf(man), [man, listener]);
  }

  /** Others who stand in the way are not shown meanwhile. */
  #clear(from, to, speakers) {
    const line = new THREE.Line3(from, to);
    const near = new THREE.Vector3();
    for (const troop of this.#screen.theatre.troops) {
      for (const man of troop.men) {
        const chest = man.body.chest(new THREE.Vector3());
        if (speakers.includes(man) || line.closestPointToPoint(chest, true, near).distanceTo(chest) > CLEAR) continue;
        man.body.shown = false;
        this.#hidden.add(man);
      }
    }
  }

  #reveal() {
    for (const man of this.#hidden) man.body.shown = true;
    this.#hidden.clear();
  }

  async #invite(look, [x, y]) {
    if (this.#guest?.look === look && this.#guest.cell.join() === `${x},${y}`) return;
    this.#dismiss();
    const turn = this.#turn;
    const { wardrobe, crowd, field, theatre } = this.#screen;
    const outfits = await wardrobe.dress(look, true);
    if (turn !== this.#turn) return;
    const figure = { id: GUEST, kind: 'lead', le: 9, side: 'enemy', move_class: 'foot', look, x, y };
    this.#guest = theatre.guest = new Troop({ figure, outfits, crowd, posts: field.posts });
  }

  #dismiss() {
    if (this.#speaker === this.#guest) this.#speaker = null;
    if (this.#listener === this.#guest) this.#listener = null;
    this.#guest?.leave();
    this.#guest = this.#screen.theatre.guest = null;
  }

  /** Everybody has said what he had to say. */
  close() {
    this.#turn++;
    this.#reveal();
    this.#dismiss();
    for (const troop of [this.#speaker, this.#listener]) if (troop?.alive[0]) troop.alive[0].look = null;
    this.#speaker = this.#listener = null;
    this.#screen.stage.shared.uLamp.value = 0;
    this.#screen.camera.release();
  }

  update(dt) {
    this.#guest?.step(dt);
  }
}
