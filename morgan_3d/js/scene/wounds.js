import * as THREE from 'three';

/**
 * What a blow, a shot or a spell does to a body depends on the kind of harm: `cut` by an edge, `cleave` by a great one or
 * by claws, `crush`, `pierce`, `blast`; and `burn`, `shock`, `frost`, `acid`, which cover a body instead of opening it.
 */

/** How the dead may end by a kind of harm, and how many of them, wherever it was done; the others only bleed. */
const ENDS = {
  cut: { head: 0.28, limb: 0.2, half: 0.06 },
  cleave: { head: 0.24, limb: 0.16, half: 0.28 },
  crush: { skull: 0.34 },
  blast: { pieces: 0.85 },
};
const LIMBS = ['right', 'left', 'right leg', 'left leg'];
/** Which of the limbs are near a wound (the regions of figures/parts.js). */
const NEAR = { head: ['right', 'left'], body: ['right', 'left'], leg: ['right leg', 'left leg'] };
/**
 * What each end takes off a body, `where` it has to be struck for that, and how hard it flies; nothing is left of what
 * does not fly.
 */
const LOSSES = {
  head: { parts: () => ['head'], where: ['head'], force: 1 },
  limb: { parts: (region) => [any(NEAR[region] ?? LIMBS)], where: ['body', 'leg'], force: 1 },
  half: { parts: () => ['upper'], where: ['body'], force: 1.3 },
  skull: { parts: () => ['head'], where: ['head'], force: 0 },
  pieces: { parts: () => ['head', ...LIMBS], where: ['head', 'body', 'leg'], force: 1.7 },
};
/**
 * What covers a body (COATS in figures/crowd.js), how much of it in the end and after how many seconds; what is seen of
 * it meanwhile (BREATHS in effects/gore.js), how often in a second, and what stays.
 */
const COVERS = {
  burn: { coat: 'embers', most: 1, seconds: 2.6, breath: 'flames', often: 26, stays: 'soot' },
  shock: { coat: 'embers', most: 0.6, seconds: 1, breath: 'arcs', often: 22, stays: 'soot' },
  frost: { coat: 'frost', most: 0.95, seconds: 0.8, breath: 'rime', often: 14, stays: 'frost' },
  acid: { coat: 'acid', most: 0.9, seconds: 2.2, breath: 'fumes', often: 12, stays: 'acid' },
};
/** Seconds in which smoke rises from who has burnt, and from one puff to the next. */
const [SMOKES, PUFF] = [3.5, 0.3];

/** The heart still beats: so often blood comes, and seconds from one time to the next. */
const [BEATS, BEAT] = [5, 0.19];
/** Seconds until the dead lies and a pool begins to spread, and how wide it gets, metres for a man of two. */
const [LIES, POOL] = [0.55, 0.32];
/** How much sticks to who strikes, who is struck and who dies; no more than so much to somebody who lives. */
const STAINS = { strikes: 0.1, struck: 0.18, dies: 0.5, most: 0.5 };
const NOWHERE = { x: 0, z: 0 };
const spread = (width) => (Math.random() - 0.5) * width;
const any = (list) => list[Math.floor(Math.random() * list.length)];

/** One of several with their shares, or null. */
function draw(shares) {
  let luck = Math.random();
  return Object.keys(shares).find((name) => (luck -= shares[name]) < 0) ?? null;
}

/** The shares of the ends that are possible where somebody was struck: as many end so as anywhere else. */
function endsAt(region, shares = {}) {
  const all = Object.entries(shares);
  const possible = region ? all.filter(([end]) => LOSSES[end].where.includes(region)) : all;
  const sum = (some) => some.reduce((total, [, share]) => total + share, 0);
  return Object.fromEntries(possible.map(([end, share]) => [end, (share * sum(all)) / sum(possible)]));
}

/** The direction from one to another, of the length 1. */
export function direction(from, to) {
  const [x, z] = [to.x - from.x, to.z - from.z];
  const away = Math.hypot(x, z) || 1;
  return { x: x / away, z: z / away };
}

/** Wounds and what the dead look like, if the player wants to see it. */
export class Wounds {
  /** Without it blows raise dust, and whoever dies falls. */
  areShown = false;
  #clock;
  #effects;
  #posts;

  /**
   * @param {object} parts
   * @param {import('../play/clock.js').Clock} parts.clock
   * @param {import('../effects/effects.js').Effects} parts.effects
   * @param {() => import('../figures/posts.js').Posts} parts.posts
   */
  constructor({ clock, effects, posts }) {
    this.#clock = clock;
    this.#effects = effects;
    this.#posts = posts;
  }

  /** What leaves a body when it is struck, null for nothing. */
  flow(man, harm) {
    return this.areShown && !COVERS[harm] ? man.body.blood : null;
  }

  /** A blow lands on somebody at a point, and it is seen on both. */
  strike(man, foe, at, { harm, way, heavy }) {
    const blood = this.flow(foe, harm);
    this.#effects.hit(at, { blood, way, heavy });
    void this.mark(foe, harm);
    if (blood) void this.#stain(man, blood, STAINS.strikes);
  }

  /** Harm of a kind is seen on somebody who lives. */
  async mark(man, harm, late = 0) {
    const cover = COVERS[harm];
    await this.#stain(man, cover?.stays ?? man.body.blood, STAINS.struck, late);
    if (cover && this.areShown) this.#breathe(man, cover.breath);
  }

  /** Somebody who fights on has been hurt badly. */
  hurt(man) {
    const { harm, way, place } = man.hurt ?? {};
    const blood = this.flow(man, harm);
    if (blood) this.#effects.bleed(blood, man.body.wound(new THREE.Vector3(), null, place), { way, much: 1 });
    void this.mark(man, harm);
  }

  /** Somebody dies of how he was struck last (`hurt`): { way: where it drives him, harm, place: where }. */
  async die(man, late = 0) {
    if (late) await this.#clock.wait(late);
    if (!this.areShown) return;
    const { way = NOWHERE, harm, place } = man.hurt ?? {};
    if (COVERS[harm]) return this.#cover(man, COVERS[harm]);
    const part = this.#lose(man, draw(endsAt(place?.region, ENDS[harm])), way, place);
    await this.#bleed(man, part, way, place);
  }

  /** Takes off him what this end costs, if he has it; a hero stays whole. Returns where he bleeds. */
  #lose({ body, isHero }, end, way, place) {
    if (!end || isHero) return null;
    const { parts, force } = LOSSES[end];
    const lost = parts(place?.region).filter((part) => body.parts.includes(part));
    const drips = (at) => this.#effects.bleed(body.blood, at, { much: 0 });
    const floor = (x, z) => this.#posts().floor(x, z);
    if (force) lost.forEach((part) => body.sever(part, { way, force, floor, drips }));
    else lost.forEach((part) => body.lose(part));
    if (force !== 1) this.#effects.burst(body.blood, body.wound(new THREE.Vector3(), lost[0]), { much: force || 0.6 });
    return lost[0] ?? null;
  }

  async #bleed(man, part, way, place) {
    const { body } = man;
    const wound = () => body.wound(new THREE.Vector3(), part, place);
    this.#effects.bleed(body.blood, wound(), { way, much: 1.5 });
    body.stain(body.blood, STAINS.dies);
    for (let i = 1; i <= BEATS && !man.isGone; i++) {
      await this.#clock.wait(BEAT);
      if (i * BEAT >= LIES && (i - 1) * BEAT < LIES) this.#pool(body);
      this.#effects.bleed(body.blood, wound(), { much: 0.5 / i });
    }
  }

  #pool(body) {
    const { x, z } = body.wound(new THREE.Vector3());
    this.#effects.pool(body.blood, x, z, POOL * Math.max(1, body.height / 1.4) * (0.8 + spread(0.5)));
  }

  /** Fire, lightning, frost or acid goes over him until it is done with him. */
  async #cover(man, { coat, most, seconds, breath, often, stays }) {
    const { body } = man;
    const steps = Math.round(seconds * often);
    for (let i = 1; i <= steps && !man.isGone; i++) {
      body.stain(coat, 1, (most * i) / steps);
      this.#breathe(man, breath);
      await this.#clock.wait(1 / often);
    }
    body.stain(stays, 0);
    if (stays !== 'soot') return;
    for (let time = 0; time < SMOKES && !man.isGone; time += PUFF) {
      this.#breathe(man, 'smoke');
      await this.#clock.wait(PUFF);
    }
  }

  /** What is seen of it at one place of his body. */
  #breathe({ body }, kind) {
    this.#effects.breathe(kind, body.anywhere(new THREE.Vector3()), body.height / 1.8);
  }

  async #stain(man, what, much, late) {
    if (!this.areShown) return;
    if (late) await this.#clock.wait(late);
    man.body.stain(what, much, STAINS.most);
  }
}
