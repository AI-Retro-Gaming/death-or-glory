/** Metres per second. */
const RUN = 10.5;
const RIDE = 13.5;
const STEP_ASIDE = 3.4;
const CLIMB = 7;
/** How fast men turn, start and stop; higher is faster. */
const TURN = 11;
const START = 13;
/** Legs do not go faster than so many times their natural speed, even if the man does. */
const FASTEST_LEGS = 1.9;
/** The dead usually lie so long before the ground takes them, seconds. */
const LIES = 3;
const FLIGHT = 2.6;

/** Seconds in which an act begins to be seen, and in which it gives way to standing. */
const COMES = 0.14;
const GOES = 0.2;
/** How fast he takes the stance for a fight, and gives it up. */
const BRACES = 8;

const any = (list) => list[Math.floor(Math.random() * list.length)];
const nearest = (angle, to) => angle - Math.round((angle - to) / 2 / Math.PI) * 2 * Math.PI;
const near = (rate, dt) => 1 - Math.exp(-dt * rate);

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
  /** How he was struck last: { way, harm, heavy }, see scene/wounds.js; heavy: it throws him through the air. */
  hurt = null;
  #body;
  #posts;
  #mover;
  #pace;
  #stand;
  #time;
  #legs;
  #going = 0;
  #braced = 0;
  #act = null;
  /** What he did before: he goes on with it until the next begins, and one flows into the other. */
  #former = null;
  #dead = 0;
  #air = 0;
  #wash = null;

  /**
   * @param {import('./body.js').Body} body
   * @param {import('./posts.js').Posts} posts
   * @param {{ mover: string, luck: (k: number) => number }} options luck: numbers of chance that belong to this man
   */
  constructor(body, posts, { mover, luck }) {
    this.#body = body;
    this.#posts = posts;
    this.#mover = mover;
    this.#pace = 0.93 + 0.14 * luck(7);
    this.#time = this.#legs = luck(6) * 9;
    const { stand } = body.moves;
    this.#stand = stand[Math.floor(luck(8) * stand.length)];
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
   * @param {object} [how] late: seconds until it starts; rate: speed; from: skips the beginning; then: what follows at once
   */
  act(move, { late = 0, rate = 1, from = 0, then = move.then ?? null } = {}) {
    if (this.isDead) return;
    if (this.#act?.time > 0) this.#former = this.#act;
    this.#act = { move, time: -late, rate, from, then };
  }

  fall(late = 0, move = any(this.moves[this.#isThrown ? 'flung' : 'death'])) {
    const { way } = this.hurt ?? {};
    this.act(move, { late, rate: 1.25 });
    // whoever is thrown flies backwards
    const look = this.#isThrown ? Math.atan2(-way.x, -way.z) : null;
    Object.assign(this, { isDead: true, held: false, way: [], look });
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
    const wanted = this.#walk(this.held ? 0 : dt) ?? this.look ?? this.place ?? face;
    this.yaw = nearest(this.yaw, wanted);
    this.yaw += (wanted - this.yaw) * near(TURN, dt);
    if (!this.held) this.#time += dt * this.#pace;
    const parts = this.#parts(dt);
    if (this.isGone) return;
    this.#body.scatter(dt, this.#sink);
    this.#body.place(this.x, this.height() - this.#sink, this.z, this.yaw);
    const shown = parts.filter(([, , weight]) => weight > 0.003);
    this.#body.show(
      shown,
      this.isDead ? Math.min(1, Math.max(0, this.#act.time + this.#act.from) / this.#act.move.duration) : 0,
    );
  }

  /** Height of his feet. */
  height() {
    if (this.#air > 0.01) return Math.max(this.#floor(), this.#posts.top(this.x, this.z)) + this.#air;
    return this.y ?? this.#floor();
  }

  leave() {
    this.isGone = true;
    this.#body.leave();
  }

  get #isThrown() {
    return !!this.hurt && (this.hurt.heavy || this.hurt.harm === 'blast');
  }

  #sink = 0;

  #floor() {
    const ground = this.#posts.floor(this.x, this.z);
    const level = this.#posts.waterLevel;
    if (this.#mover === 'aquatic') return Math.max(ground, level - 0.25);
    if (this.#mover === 'hover' || this.#mover === 'flier') return Math.max(ground, level + 0.1);
    return Math.max(ground, level - 0.75); // he wades
  }

  /** Goes on along his way; returns the direction he goes to, null when he stands or only steps aside. */
  #walk(dt) {
    let left = dt;
    let speed = 0;
    let towards = null;
    while (this.isWalking && left > 1e-6) {
      const next = this.way[0]; // several short legs may fit into one moment
      const isFlat = this.y === null && next.y === null;
      const here = this.y ?? this.#floor();
      const [dx, dz] = [next.x - this.x, next.z - this.z];
      const rise = isFlat ? 0 : (next.y ?? this.#posts.floor(next.x, next.z)) - here;
      const flat = Math.hypot(dx, dz);
      const length = Math.max(flat, flat < 0.5 ? (Math.abs(rise) * RUN) / CLIMB : 0);
      const isFar = this.way.length > 1 || flat > 1.5;
      speed = (this.haste || (isFar ? (this.#body.isRider ? RIDE : RUN) : STEP_ASIDE)) * this.#pace;
      if (length <= speed * left || length < 1e-3) {
        Object.assign(this, this.way.shift());
        left -= length / speed;
      } else {
        const share = (speed * left) / length;
        this.x += dx * share;
        this.z += dz * share;
        if (!isFlat) this.y = here + rise * share;
        left = 0;
      }
      if (flat > 0.25 && (isFar || this.haste) && this.look === null) towards = Math.atan2(dx, dz);
    }
    this.#going += ((speed > 0 ? 1 : 0) - this.#going) * near(START, dt);
    this.#legs += dt * Math.min(speed / this.#body.stride, FASTEST_LEGS);
    if (this.#mover === 'flier') this.#air += ((speed > 0 ? FLIGHT : 0) - this.#air) * near(5, dt);
    return towards;
  }

  /** What is seen: standing and running, one into the other, over them what he does with his arms. */
  #parts(dt) {
    const { moves } = this.#body;
    const still = this.dazed ? moves.dazed[0] : this.#stand;
    this.#braced += ((this.isWary && moves.ready && !this.dazed ? 1 : 0) - this.#braced) * near(BRACES, dt);
    const parts = [
      [still, this.#time, (1 - this.#going) * (1 - this.#braced)],
      [moves.ready?.[0] ?? still, this.#time, (1 - this.#going) * this.#braced],
      [moves.run[0], this.#legs, this.#going],
    ];
    for (const act of [this.#former, this.#act]) {
      if (!act) continue;
      if (!this.held) act.time += dt * act.rate;
      if (act.time <= 0) continue;
      const weight = this.#weight(act);
      parts.forEach((part) => (part[2] *= 1 - weight));
      parts.push([act.move, Math.min(act.time + act.from, act.move.duration - 0.01), weight]);
    }
    if (this.#act) this.#end(dt);
    return parts;
  }

  /** How much of an act is seen: it comes quickly, and goes unless something follows it at once. */
  #weight({ move, time, from, then, isNext }) {
    const comes = isNext ? 1 : Math.min(1, time / COMES);
    const isLast = this.isDead && move === this.#act.move;
    return isLast || then ? comes : comes * Math.min(1, Math.max(0, (move.duration - time - from) / GOES));
  }

  /** What is over gives way to what comes next. */
  #end(dt) {
    const act = this.#act;
    if (this.#former && (act.time >= COMES || this.#former.time + this.#former.from > this.#former.move.duration))
      this.#former = null;
    const left = act.move.duration - act.time - act.from;
    if (this.isDead) this.#decay(dt, -left);
    else if (left < 0)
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
