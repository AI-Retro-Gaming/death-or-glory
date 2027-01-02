import * as THREE from 'three';
import { Melee } from '../figures/melee.js';
import { Troop } from '../figures/troop.js';
import { middle } from '../figures/posts.js';
import { Blows } from './blows.js';
import { Marching } from './marching.js';
import { Sounds } from './sounds.js';
import { Spellwork } from './spellwork.js';
import { Wounds } from './wounds.js';

/** Nobody walks or falls longer than so many seconds. */
const LONGEST_WALK = 9;
const FALLING = 1.1;
const RESTING = 1.0;
/** What must be seen of a troop: metres around its middle, and how far below the heads. */
const [SQUAD, MAN, KNEES] = [2.4, 1, 1.4];
const AURAS = { shielded: 'shield', stunned: 'bound' };

/** All figures on the battlefield and what they do: the events of the game as they are seen. */
export class Theatre {
  #parts;
  #troops = new Map();
  /** Troops of the fallen, until the ground has taken them. */
  #fallen = new Set();
  #auras = new Map();
  #melee = null;
  #posts = null;
  #spells;
  #sounds;
  #marching;
  #opening = 0;
  /** Somebody who is only there for a conversation, or null. */
  guest = null;
  #interlude = null;
  /** Whether the eye comes closer to fights. */
  isClose = true;

  /**
   * @param {object} parts
   * @param {import('../figures/wardrobe.js').Wardrobe} parts.wardrobe
   * @param {import('../figures/crowd.js').Crowd} parts.crowd
   * @param {import('./camera.js').Camera} parts.camera
   * @param {import('../play/clock.js').Clock} parts.clock
   * @param {import('../effects/effects.js').Effects} parts.effects
   * @param {(point: THREE.Vector3, number: number) => void} parts.numbers men lost at a place, below 0: healed
   * @param {(cue: object) => void} parts.sound something is to be heard (sounds.js)
   */
  constructor(parts) {
    this.#parts = parts;
    const { clock, camera, sound } = parts;
    this.#sounds = new Sounds({ clock, camera: () => camera.camera, tell: sound });
    this.#marching = new Marching(this.#sounds);
    const posts = () => this.#posts;
    this.wounds = new Wounds({ clock, effects: parts.effects, posts });
    this.blows = new Blows({
      clock,
      effects: parts.effects,
      wounds: this.wounds,
      posts,
      numbers: (troop, number) => {
        this.number(troop, number);
        troop.suffer(); // it was weakened before the fight was shown
      },
      sounds: this.#sounds,
    });
    this.#spells = new Spellwork(this, { ...parts, sounds: this.#sounds });
  }

  /** A new battlefield: whoever was there is gone. */
  open(posts) {
    this.#opening++;
    this.clear();
    this.#posts = posts;
    this.#melee = new Melee({ posts, clock: this.#parts.clock, effects: this.blows });
  }

  clear() {
    for (const troop of [...this.#troops.values(), ...this.#fallen]) troop.leave();
    this.#auras.forEach(({ aura }) => aura.end());
    this.#auras.clear();
    this.#troops.clear();
    this.#fallen.clear();
  }

  /** What is played instead of the battle, or null: { parties, step(dt), middles() }. The troops are not seen meanwhile. */
  set interlude(play) {
    this.#interlude = play;
    for (const troop of [...this.#troops.values(), ...this.#fallen]) troop.shown = !play;
  }

  get troops() {
    return [...this.#troops.values()];
  }

  get posts() {
    return this.#posts;
  }

  troop(id) {
    return this.#troops.get(id) ?? null;
  }

  at(x, y) {
    return this.troops.find(({ cell }) => cell[0] === x && cell[1] === y) ?? null;
  }

  // ------------------------------------------------------------ what the director asks for

  has(id) {
    return this.#troops.has(id);
  }

  sees(x, y) {
    return this.#parts.camera.sees(x, y);
  }

  cellOf(id) {
    return this.troop(id).cell;
  }

  async look(x, y) {
    const { camera, clock } = this.#parts;
    camera.look(x, y);
    await clock.until(() => camera.isResting, 1.2);
  }

  /** Somebody comes into the field. */
  async enter(figure) {
    const troop = await this.#dress(figure);
    if (troop) this.#parts.effects.flicker(this.points(troop));
  }

  /** Whoever was hidden until now is there before he does something. */
  async meet(figures) {
    await Promise.all(figures.filter(({ id }) => !this.has(id)).map((figure) => this.#dress(figure)));
  }

  async walk(id, path) {
    const troop = this.troop(id);
    troop.walk(path);
    await this.#parts.clock.until(() => !troop.isWalking, LONGEST_WALK);
    troop.arrive();
  }

  /** Two look at each other before they fight. */
  aim(attacker, defender) {
    const [a, b] = [this.troop(attacker), this.troop(defender)];
    if (!a || !b) return;
    const [dx, dy] = [b.cell[0] - a.cell[0], b.cell[1] - a.cell[1]];
    a.face = Math.atan2(dx, dy);
    b.face = a.face + Math.PI;
  }

  /** A fight of the player's own figures is watched from close by. */
  approach(ids) {
    const troops = ids.map((id) => this.troop(id)).filter(Boolean);
    if (!this.isClose || !troops.some(({ side }) => side === 'own')) return;
    const { x, z } = this.spot(troops.at(-1).cell);
    this.#parts.camera.approach(x, z);
  }

  withdraw() {
    this.#parts.camera.withdraw();
  }

  async fight({ attacker, defender, lost, report }) {
    const [a, b] = [this.troop(attacker), this.troop(defender)];
    if (!a?.alive.length || !b?.alive.length) return;
    a.strength -= lost.attacker;
    b.strength -= lost.defender;
    for (const troop of [a, b]) {
      const { sounds } = [report.left, report.right].find(({ id }) => id === troop.id);
      for (const man of troop.men) man.party = { look: troop.look, sounds };
    }
    await this.#melee.fight(a, b, lost);
  }

  /** What a troop has lost in a fight that was shown elsewhere. */
  lose(id, number) {
    const troop = this.troop(id);
    if (troop && number) this.strengthen(troop, troop.strength - number);
  }

  async rest(id, healed) {
    const troops = healed.map((h) => [this.troop(h.id), h.le]).filter(([troop]) => troop);
    this.#parts.effects.camp(troops.flatMap(([troop]) => this.points(troop)));
    await this.#parts.clock.wait(RESTING / 2);
    for (const [troop, strength] of troops) this.strengthen(troop, strength);
    await this.#parts.clock.wait(RESTING / 2);
  }

  cast(event) {
    return this.#spells.cast(event);
  }

  async fall(id) {
    const troop = this.troop(id);
    if (!troop) return;
    troop.strength = 0;
    const wasStanding = troop.alive.length > 0;
    troop.setStrength(0);
    this.#bury(id);
    void this.#sounds.make('fallen', this.spot(troop.cell), { by: troop.look });
    if (wasStanding) await this.#parts.clock.wait(FALLING);
  }

  /** Figures of a story go; `blink`: they vanish before one's eyes. */
  async leave(figures, blink) {
    const ids = figures.map((figure) => figure.id).filter((id) => this.has(id));
    if (blink) await this.flicker(ids);
    ids.forEach((id) => this.#remove(id));
  }

  async flicker(ids) {
    const troops = ids.map((id) => this.troop(id)).filter(Boolean);
    this.#parts.effects.flicker(troops.flatMap((troop) => this.points(troop)));
    await this.#parts.clock.wait(0.8);
  }

  /** Something is to be heard at a place. */
  hear(what, at) {
    void this.#sounds.make(what, at);
  }

  quake(seconds) {
    this.#parts.effects.quake(seconds);
  }

  // ------------------------------------------------------------ what others need

  /** The middle of the men, one point each at their chests. */
  points(troop) {
    return troop.alive.map((man) => man.body.chest(new THREE.Vector3()));
  }

  /** One point for each troop, where its men are now, and how much around it belongs to them. */
  middles() {
    if (this.#interlude) return this.#interlude.middles();
    return [...this.troops, ...(this.guest ? [this.guest] : [])]
      .filter(({ alive }) => alive.length)
      .map((troop) => {
        const { x, y, z } = troop.head(new THREE.Vector3());
        return { x, y: y - KNEES, z, wide: troop.alive.length > 1 ? SQUAD : MAN };
      });
  }

  /** So many men are left, and a number says how many went or came back. */
  strengthen(troop, strength, isShown = true) {
    const lost = troop.strength - strength;
    if (lost && isShown) this.number(troop, lost);
    if (lost) troop.setStrength(strength);
  }

  number(troop, number) {
    if (number) this.#parts.numbers(troop.head(new THREE.Vector3()), number);
  }

  /**
   * The state of the game is the truth: whoever is missing comes, whoever is too many goes, everybody stands where he
   * belongs. Called when nothing moves.
   * @param {Map<number, object>} figures
   */
  async sync(figures) {
    const opening = this.#opening;
    for (const id of this.#troops.keys()) if (!figures.has(id)) this.#remove(id);
    const missing = [];
    for (const figure of figures.values()) {
      const troop = this.troop(figure.id);
      if (!troop || troop.look !== figure.look || troop.side !== figure.side) missing.push(figure);
      else this.#set(troop, figure);
    }
    await Promise.all(missing.map((figure) => this.#dress(figure)));
    if (opening !== this.#opening) return;
    for (const figure of figures.values()) this.#mark(figure);
    const all = [...this.#troops.values(), ...this.#fallen, ...(this.guest ? [this.guest] : [])];
    this.#parts.wardrobe.keep(all.flatMap((troop) => troop.outfits));
  }

  #set(troop, { x, y, le }) {
    if (troop.cell[0] !== x || troop.cell[1] !== y) {
      troop.walk([troop.cell, [x, y]]);
      troop.arrive();
    }
    this.strengthen(troop, le, false);
  }

  async #dress(figure) {
    const opening = this.#opening;
    const outfits = await this.#parts.wardrobe.dress(figure.look, figure.kind === 'lead');
    if (opening !== this.#opening) return null;
    const before = this.troop(figure.id);
    before?.leave();
    const onFall = (man, late) => void this.wounds.die(man, late);
    const troop = new Troop({ figure, outfits, crowd: this.#parts.crowd, posts: this.#posts, onFall });
    if (before) troop.face = before.face;
    this.#troops.set(figure.id, troop);
    return troop;
  }

  /** A spell that lasts is seen on whom it holds. */
  #mark({ id, status }) {
    const troop = this.troop(id);
    if (!troop) return;
    const now = this.#auras.get(id);
    if (now?.status === status) return;
    now?.aura.end();
    this.#auras.delete(id);
    for (const man of troop.men) man.dazed = status === 'stunned';
    if (AURAS[status])
      this.#auras.set(id, { status, aura: this.#parts.effects.aura(AURAS[status], this.points(troop)) });
  }

  #unmark(id) {
    this.#auras.get(id)?.aura.end();
    this.#auras.delete(id);
  }

  #remove(id) {
    this.#unmark(id);
    this.troop(id)?.leave();
    this.#troops.delete(id);
  }

  #bury(id) {
    this.#unmark(id);
    this.#fallen.add(this.troop(id));
    this.#troops.delete(id);
  }

  update(dt) {
    for (const troop of this.#troops.values()) troop.step(dt);
    this.#interlude?.step(dt);
    this.#marching.update(this.#interlude?.parties ?? this.#troops.values(), this.#posts);
    for (const troop of this.#fallen) {
      troop.step(dt);
      if (!troop.men.length) this.#fallen.delete(troop);
    }
    for (const [id, { aura }] of this.#auras) if (this.troop(id).isWalking) aura.move(this.points(this.troop(id)));
  }

  /** The cells somebody stands on: "x,y". */
  occupied() {
    return new Set(this.troops.map(({ cell: [x, y] }) => `${x},${y}`));
  }

  /** The middle of a cell on whatever one stands on there. */
  spot([x, y]) {
    const [cx, cz] = [middle(x), middle(y)];
    return new THREE.Vector3(cx, this.#posts.top(cx, cz), cz);
  }
}
