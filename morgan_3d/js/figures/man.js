import { fallOf, lungeOf } from './exchange.js';

/** Metres per second. */
const RUN = 10.5;
const RIDE = 13.5;
const STEP_ASIDE = 3.4;
const CLIMB = 7;
/** How fast men turn, and how fast their legs find another pace; higher is faster. */
const TURN = 11;
const SHIFTS = 15;
/** How fast they get faster and slower, metres per second in a second, and how slow they arrive. */
const START = 42;
const BRAKE = 46;
const CREEP = 2.2;
/** From standing to trotting, and from trotting to running, metres per second. */
const TROTS = [0.2, 2.4];
const RUNS = [4.2, 7.4];
/** Nobody takes more steps than that, pairs in a second. */
const QUICKEST_STEPS = 2.6;
/** The dead usually lie so long before the ground takes them, seconds. */
const LIES = 3;
const FLIGHT = 2.6;
/** How fast they fall when the movement does not say it. */
const FALLS = 1.25;

/** Seconds in which an act begins to be seen, and in which it gives way to standing. */
const COMES = 0.14;
const GOES = 0.2;
/** Whoever stands for what he does goes on so long after its moment, seconds of the movement, and leaves the rest of it. */
const FOLLOWS = 0.26;
/** How fast he takes the stance for a fight, and gives it up. */
const BRACES = 8;
/**
 * From when to when round the moment of a blow he goes nearer or farther for it, and when he goes back to his place,
 * at once if the blow is stopped, seconds of the movement; and how fast he does it.
 */
const STEPS_IN = [-0.45, -0.12];
const STEPS_BACK = { landed: [0.25, 0.6], stopped: [0.04, 0.34] };
const STEPS = 20;

const nearest = (angle, to) => angle - Math.round((angle - to) / 2 / Math.PI) * 2 * Math.PI;
const near = (rate, dt) => 1 - Math.exp(-dt * rate);
const share = (x, [from, to]) => Math.min(1, Math.max(0, (x - from) / (to - from)));
const smooth = (x) => x * x * (3 - 2 * x);

/** One man of a troop: walks his way, does what he is told, falls. */
export class Man {
  x = 0;
  z = 0;
  /** Height he stands on, null on the ground. */
  y = null;
  yaw = 0;
  /** Where he is going: { x, z, y }[]. */
  way = [];
  /** Speed for this way, or 0 for the usual one. */
  haste = 0;
  /** Directions to look to: what he does now, what his place asks for. */
  look = null;
  place = null;
  /** Frozen: nothing about him moves. */
  held = false;
  /** Instead of standing: blinded. */
  dazed = false;
  /** In a fight he stands as his weapon asks. */
  isWary = false;
  isDead = false;
  isGone = false;
  isLeader = false;
  /** Somebody the player leads. */
  isHero = false;
  /** So long he lies there when he is dead, seconds. */
  lies = LIES;
  /**
   * How he was struck last: { way, harm, heavy, line, place }, see scene/wounds.js; heavy: it throws him; line: see
   * exchange.js; place: where, see Body.struck.
   */
  hurt = null;
  #body;
  #posts;
  #mover;
  #pace;
  #stand;
  #time;
  /** How many pairs of steps he has made; how fast he is, and how fast his legs believe he is, metres per second. */
  #steps;
  #speed = 0;
  #gait = 0;
  #braced = 0;
  #act = null;
  /** What he did before: he goes on with it until the next begins, and one flows into the other. */
  #former = null;
  #dead = 0;
  /** So far he looks past the enemy in a fight, radians. */
  #veer = 0;
  #air = 0;
  #wash = null;
  /** How far he is from his place for a blow, metres. */
  #aside = { x: 0, y: 0, z: 0 };

  /**
   * @param {import('./body.js').Body} body
   * @param {import('./posts.js').Posts} posts
   * @param {{ mover: string, luck: (k: number) => number, turn?: number }} options luck: numbers of chance that belong to
   *   this man; turn: the ways of standing are dealt out, and this is his place in the row
   */
  constructor(body, posts, { mover, luck, turn = 0 }) {
    this.#body = body;
    this.#posts = posts;
    this.#mover = mover;
    this.#pace = 0.93 + 0.14 * luck(7);
    this.#time = this.#steps = luck(6) * 9;
    const { stand } = body.moves;
    this.#stand = stand[turn % stand.length];
    /** So that a block does not stand like a fence. */
    this.scatter = [(luck(9) - 0.5) * 0.16, (luck(10) - 0.5) * 0.16];
  }

  get body() {
    return this.#body;
  }

  get moves() {
    return this.#body.moves;
  }

  /** How much faster than others he walks. */
  get pace() {
    return this.#pace;
  }

  get isWalking() {
    return this.way.length > 0;
  }

  /** What he does with his arms, and for how long already; negative: not yet. */
  get acting() {
    return this.#act;
  }

  jumpTo({ x, z, y }, yaw = this.yaw) {
    Object.assign(this, { x, z, y, yaw, way: [] });
  }

  /** At once to where he is going. */
  arrive() {
    if (this.isWalking) this.jumpTo(this.way.at(-1));
  }

  /**
   * @param {object} move one of body.moves
   * @param {object} [how] late: seconds until it starts; rate: speed; from: skips the beginning; then: what follows at once;
   *   isPlanted: he stands until its moment has come, and when he has to go on then he does not end it; foe: whom it has
   *   to reach, he goes as near as that takes, see lungeOf in exchange.js
   */
  act(move, { late = 0, rate = 1, from = 0, then = move.then ?? null, isPlanted = false, foe = null } = {}) {
    if (this.isDead) return;
    if (this.#act?.time > 0) this.#former = this.#act;
    this.#act = { move, time: -late, rate, from, then, isPlanted, foe, lunge: null, left: 0 };
  }

  fall(late = 0, move = fallOf(this.moves[this.#isThrown ? 'flung' : 'death'], this.hurt, this.yaw - this.#veer)) {
    const { way } = this.hurt ?? {};
    this.act(move, { late, rate: move.rate ?? FALLS });
    // whoever is thrown flies backwards
    const look = this.#isThrown ? Math.atan2(-way.x, -way.z) : null;
    Object.assign(this, { isDead: true, held: false, way: [], look });
    Object.assign(this, { x: this.x + this.#aside.x, z: this.z + this.#aside.z });
    Object.assign(this.#aside, { x: 0, z: 0 });
    this.#dead = 0;
  }

  /** The water takes him; flow(x, z) → [dx, dz, height of the surface]. */
  sweep(flow, splash) {
    this.isDead = true;
    this.way = [];
    this.#wash = { flow, splash, time: -Math.random() * 0.5 };
  }

  step(dt, face) {
    if (this.isGone) return;
    if (this.#wash && (this.#wash.time += dt) > 0) return this.#drift(dt);
    if (!this.isDead) this.#veer = this.isWary ? (this.#body.veer ?? 0) : 0;
    const wanted = this.#walk(this.held || this.#isPlanted ? 0 : dt) ?? (this.look ?? this.place ?? face) + this.#veer;
    this.yaw = nearest(this.yaw, wanted);
    this.yaw += (wanted - this.yaw) * near(TURN, dt);
    if (!this.held) this.#time += dt * this.#pace;
    const parts = this.#parts(dt);
    if (this.isGone) return;
    this.#body.scatter(dt, this.#sink);
    if (!this.held) this.#lunge(dt);
    const [x, z] = [this.x + this.#aside.x, this.z + this.#aside.z];
    this.#body.place(x, this.#heightAt(x, z) + this.#aside.y - this.#sink, z, this.yaw);
    const shown = parts.filter(([, , weight]) => weight > 0.003);
    this.#body.show(
      shown,
      this.isDead ? Math.min(1, Math.max(0, this.#act.time + this.#act.from) / this.#act.move.duration) : 0,
    );
  }

  /** Height of his feet. */
  height() {
    return this.#heightAt(this.x, this.z);
  }

  leave() {
    this.isGone = true;
    this.#body.leave();
  }

  /** In the middle of something for which he has to stand. */
  get #isPlanted() {
    const { isPlanted, move, time, from } = this.#act ?? {};
    return !this.isDead && !!isPlanted && time > 0 && time + from < move.at + FOLLOWS;
  }

  get #isThrown() {
    return !!this.hurt && (this.hurt.heavy || this.hurt.harm === 'blast');
  }

  #sink = 0;

  #heightAt(x, z) {
    if (this.#air > 0.01) return Math.max(this.#floor(x, z), this.#posts.top(x, z)) + this.#air;
    return this.y ?? this.#floor(x, z);
  }

  #floor(x = this.x, z = this.z) {
    const ground = this.#posts.floor(x, z);
    const level = this.#posts.waterLevel;
    if (this.#mover === 'aquatic') return Math.max(ground, level - 0.25);
    if (this.#mover === 'hover' || this.#mover === 'flier') return Math.max(ground, level + 0.1);
    return Math.max(ground, level - 0.75); // he wades
  }

  /** Goes on along his way; returns the direction he goes to, null when he stands or only steps aside. */
  #walk(dt) {
    let left = dt;
    let towards = null;
    this.#hurry(dt);
    while (this.isWalking && left > 1e-6) {
      const next = this.way[0]; // several short legs may fit into one moment
      const isFlat = this.y === null && next.y === null;
      const here = this.y ?? this.#floor();
      const [dx, dz] = [next.x - this.x, next.z - this.z];
      const rise = isFlat ? 0 : (next.y ?? this.#posts.floor(next.x, next.z)) - here;
      const flat = Math.hypot(dx, dz);
      const length = Math.max(flat, flat < 0.5 ? (Math.abs(rise) * RUN) / CLIMB : 0);
      const isFar = this.way.length > 1 || flat > 1.5;
      if (length <= this.#speed * left || length < 1e-3) {
        Object.assign(this, this.way.shift());
        left -= length / this.#speed;
      } else {
        const part = (this.#speed * left) / length;
        this.x += dx * part;
        this.z += dz * part;
        if (!isFlat) this.y = here + rise * part;
        left = 0;
      }
      if (flat > 0.25 && (isFar || this.haste) && this.look === null) towards = Math.atan2(dx, dz);
    }
    if (this.#mover === 'flier') this.#air += ((this.#speed > 0 ? FLIGHT : 0) - this.#air) * near(5, dt);
    return towards;
  }

  /** For a blow he goes to where it reaches, and back to his place. */
  #lunge(dt) {
    const { foe, move, time, from } = this.#act ?? {};
    const at = foe && !this.isDead ? time + from - move.at : Infinity;
    if (at < 0) this.#act.lunge = lungeOf(move, this, foe); // one of them may still be on his way
    const { lunge } = this.#act ?? {};
    const back = STEPS_BACK[move?.meets ? 'stopped' : 'landed'];
    const part = smooth(share(at, STEPS_IN)) - smooth(share(at, back));
    for (const axis of ['x', 'y', 'z'])
      this.#aside[axis] += ((lunge ? lunge[axis] * part : 0) - this.#aside[axis]) * near(STEPS, dt);
  }

  /** He gets faster, and slower again before he is there. */
  #hurry(dt) {
    if (!dt) return;
    let rest = 0;
    let at = this;
    for (const next of this.way) {
      rest += Math.hypot(next.x - at.x, next.z - at.z);
      at = next;
    }
    const isFar = this.way.length > 1 || rest > 1.5;
    const most = (this.haste || (isFar ? (this.#body.isRider ? RIDE : RUN) : STEP_ASIDE)) * this.#pace;
    const now = Math.max(this.#speed, CREEP) + START * dt;
    this.#speed = this.isWalking ? Math.min(most, now, Math.hypot(CREEP, Math.sqrt(2 * BRAKE * rest))) : 0;
    this.#gait += (this.#speed - this.#gait) * near(SHIFTS, dt);
    const { run, trot = run } = this.#body.moves;
    const long = this.#body.stride(trot[0]);
    const stride = long + (this.#body.stride(run[0]) - long) * share(this.#gait, RUNS);
    this.#steps += dt * Math.min(this.#speed / stride, QUICKEST_STEPS);
  }

  /** What is seen: standing and running, one into the other, over them what he does with his arms. */
  #parts(dt) {
    const { moves } = this.#body;
    const still = this.dazed ? moves.dazed[0] : this.#stand;
    this.#braced += ((this.isWary && moves.ready && !this.dazed ? 1 : 0) - this.#braced) * near(BRACES, dt);
    const going = share(this.#gait, TROTS);
    const fast = moves.trot ? share(this.#gait, RUNS) : 1;
    const legs = ([move], weight) => [move, this.#steps * move.duration, weight];
    const parts = [
      [still, this.#time, (1 - going) * (1 - this.#braced)],
      [moves.ready?.[0] ?? still, this.#time, (1 - going) * this.#braced],
      legs(moves.run, going * fast),
      legs(moves.trot ?? moves.run, going * (1 - fast)),
    ];
    for (const act of [this.#former, this.#act]) {
      if (!act) continue;
      if (!this.held) act.time += dt * act.rate;
      if (act.time <= 0) continue;
      if (act.isPlanted && this.isWalking && !this.#isPlanted) act.left += dt / GOES;
      const weight = this.#weight(act);
      parts.forEach((part) => (part[2] *= 1 - weight));
      parts.push([act.move, Math.min(act.time + act.from, act.move.duration - 0.01), weight]);
    }
    if (this.#act) this.#end(dt);
    return parts;
  }

  /** How much of an act is seen: it comes quickly, and goes unless something follows it at once. */
  #weight({ move, time, from, then, isNext, left = 0 }) {
    const comes = isNext ? 1 : Math.min(1, time / COMES);
    const isLast = this.isDead && move === this.#act.move;
    if (isLast || then) return comes;
    return comes * Math.min(1, Math.max(0, (move.duration - time - from) / GOES)) * Math.max(0, 1 - left);
  }

  /** What is over gives way to what comes next. */
  #end(dt) {
    const act = this.#act;
    if (this.#former && (act.time >= COMES || this.#former.time + this.#former.from > this.#former.move.duration))
      this.#former = null;
    const left = act.move.duration - act.time - act.from;
    if (this.isDead) this.#decay(dt, -left);
    else if (left < 0 || act.left >= 1)
      this.#act = act.then && { move: act.then, time: 1e-3, rate: act.rate, from: 0, then: null, isNext: true };
  }

  #decay(dt, lain) {
    this.#dead += dt;
    if (lain < this.lies) return;
    this.#sink = (lain - this.lies) * 0.2;
    if (this.#sink > 0.5) this.leave();
  }

  #drift(dt) {
    const { flow, splash, time } = this.#wash;
    const [dx, dz, surface] = flow(this.x, this.z);
    const into = Math.min(1, time / 0.7);
    const ground = this.#posts.floor(this.x, this.z);
    this.x += dx * dt * into * this.#pace;
    this.z += dz * dt * into * this.#pace;
    this.yaw += dt * (this.#pace - 1) * 9;
    this.#time += dt;
    if (time - dt <= 0 || Math.random() < dt * 1.6) splash(this.x, surface, this.z);
    const sink = Math.max(0, time - 4.5) * 0.5;
    const swims = surface - 1.12 * into + 0.07 * Math.sin(this.#time * 3);
    this.#body.place(this.x, Math.max(ground - 0.3, swims) - sink, this.z, this.yaw);
    this.#body.show([[this.#body.moves.swept[0], this.#time, 1]]);
    if (sink > 1.4 || (surface - ground < 0.1 && time > 6)) this.leave();
  }
}
