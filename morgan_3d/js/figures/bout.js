import { NEAR, exchange, failing, inTime, isBusy, reachOf } from './exchange.js';

/**
 * A fight as the battle screen shows it: two parties run at each other from the sides, meet lane by lane, shoot, throw
 * and fall. The game has fought it already and tells its course (src/app/BattleCourse.gd): times are frames, places the
 * pixels of the original's battle picture. Here men get their orders at the right moment.
 */

/** Frames in a second. In the original there were seventy, but men are larger here and would have to fly. */
export const PACE = 46;
/** Metres for a pixel, and the pixel in the middle of the picture; the place of a man is his left edge, half as wide. */
const METRE = 0.056;
const MIDDLE = 200 - 8;
/** The lanes from the back of the picture to the front, and metres from one to the next. */
const LANES = [2, 5, 8, 1, 4, 7, 0, 3, 6];
const APART = 1.15;
/** Large ones need more room: so much more from lane to lane, and before each of them. */
const WIDER = 1.15;
/** Horses stand aslant beside each other: so much wider are the lanes when one party rides, and when both do. */
const RIDDEN = [1, 1.35, 1.5];
const RIDER = 0.36;
const TALL = 1.9;
const LEADER = -1;
/** Those who press round a leader stand on a ring, metres, and so far from each other, radians. */
const RING = 1.45;
const TURN = 0.39;
const TURN_OF_RIDERS = 0.5;
/** How fast blows and shots are, and what is skipped of their beginning, seconds. */
const RATE = 1.25;
const LEAD = 0.05;
/** Nobody gets anywhere in less time, seconds. */
const QUICKEST = 0.12;
/** So much later than in the lane before it a blow lands in the next one: they do not fight in step, seconds. */
const LATER = 0.045;
/** So long a spell flies at somebody who stands right before the mage, seconds. */
const FLIES = 0.16;

const any = (list) => list[Math.floor(Math.random() * list.length)];
/** How much farther than others from the enemy somebody stands: he is large, or his blows need it. */
const girth = ({ body }) => (body.isRider ? RIDER : 0) + 0.35 * Math.max(0, body.height - TALL);
const needsRoom = (man) => Math.max(girth(man), (reachOf(man) - NEAR) / 2, man.body.front);

/** One party: its men by lane. */
class Party {
  constructor({ look, sounds, tracks, face, sign }, recruit) {
    this.look = look;
    this.face = face;
    /** 1 on the left side, from where the enemy is where the numbers grow, -1 on the right one. */
    this.sign = sign;
    this.tracks = new Map(tracks.map((track) => [track.lane, track]));
    this.men = new Map(tracks.map((track, i) => [track.lane, recruit(i)]));
    for (const man of this.men.values()) Object.assign(man, { party: { look, sounds }, lies: Infinity, isWary: true });
  }

  get alive() {
    return [...this.men.values()].filter((man) => !man.isDead);
  }

  get isWalking() {
    return this.alive.some((man) => man.isWalking);
  }

  get isRiding() {
    return [...this.men.values()].some(({ body }) => body.isRider);
  }

  /** Who stands in a lane; when nobody does the leader who fights alone. */
  in(lane) {
    return this.men.get(lane) ?? this.men.get(LEADER) ?? null;
  }
}

export class Bout {
  left;
  right;
  /** How many are left on both sides now. */
  strengths;
  #course;
  #place;
  #blows;
  #frame = 0;
  /** What is to be done from which frame on, the next first: [frame, what][]. */
  #orders = [];
  #apart;

  /**
   * @param {object} parts
   * @param {object} parts.course see BattleCourse.gd
   * @param {{ x: number, z: number, yaw: number }} parts.place see scene/arena.js
   * @param {{ look: string, sounds: object, recruit: (number: number) => object }} parts.left makes the men of a side
   * @param {{ look: string, sounds: object, recruit: (number: number) => object }} parts.right
   * @param {object} parts.blows clash(man, foe, late, exchange), shot(man, foe, late, move, how), fall(man), hurt(man)
   */
  constructor({ course, place, left, right, blows }) {
    this.#course = course;
    this.#place = { ...place, yaw: (place.yaw * Math.PI) / 180 };
    this.#blows = blows;
    const { yaw } = this.#place;
    this.left = new Party({ ...left, tracks: course.left, face: yaw + Math.PI / 2, sign: 1 }, left.recruit);
    this.right = new Party({ ...right, tracks: course.right, face: yaw - Math.PI / 2, sign: -1 }, right.recruit);
    const isWide = this.men.some((man) => girth(man) > 0.2);
    const ridden = RIDDEN[this.parties.filter((party) => party.isRiding).length];
    this.#apart = APART * Math.max(isWide ? WIDER : 1, ridden);
    this.#weaken(course.strengths[0].slice(1));
    for (const party of this.parties) this.#plan(party, party === this.left ? this.right : this.left);
    course.flights.forEach((flight) => this.#planFlight(flight));
    this.#planLosses();
    this.#orders.sort(([a], [b]) => a - b);
    this.step(0);
  }

  get parties() {
    return [this.left, this.right];
  }

  get men() {
    return this.parties.flatMap(({ men }) => [...men.values()]);
  }

  get isOver() {
    return this.#frame >= this.#course.frames;
  }

  step(dt) {
    this.#frame += dt * PACE;
    while (this.#orders.length && this.#orders[0][0] <= this.#frame) this.#orders.shift()[1]();
    for (const { men, face } of this.parties) for (const man of men.values()) man.step(dt, face);
  }

  leave() {
    this.men.forEach((man) => man.leave());
  }

  /** What the eye has to see: one place for all. */
  middles() {
    const { x, z } = this.#place;
    const heights = this.men.map((man) => man.height());
    return [{ x, y: heights.reduce((sum, y) => sum + y, 0) / heights.length + 1, z, wide: this.#apart * 5 }];
  }

  // ------------------------------------------------------------ the plan

  #at(frame, what) {
    this.#orders.push([frame, what]);
  }

  #plan(party, others) {
    for (const [lane, track] of party.tracks) {
      const man = party.men.get(lane);
      man.jumpTo(this.#point(this.#where(party, man, lane, track.path[0][1])), party.face);
      this.#planWay(party, others, lane, track);
      for (const [from, to] of track.meets) this.#at(from, () => this.#meet(party, others, lane, to - from));
      if (lane !== LEADER && track.falls >= 0) this.#at(track.falls, () => this.#fall(man));
    }
  }

  #planWay(party, others, lane, { path, meets }) {
    const man = party.men.get(lane);
    for (let i = 1; i < path.length; i++) {
      const [[start, from], [end, to]] = [path[i - 1], path[i]];
      if (Math.abs(to - from) < 5) continue;
      const meet = meets.some(([frame]) => frame === end) && !others.men.has(lane) && others.men.get(LEADER);
      this.#at(start, () => {
        const goal = meet ? this.#ring(party, others, man, lane) : this.#where(party, man, lane, to);
        this.#march(man, this.#point(goal), (end - start) / PACE);
      });
    }
  }

  #planFlight(flight) {
    const { kind } = flight;
    const [party, others] = flight.left ? [this.left, this.right] : [this.right, this.left];
    const man = party.men.get(flight.by);
    if (!man) return;
    const move = any(man.moves.shoot ?? man.moves.strike);
    const before = party.throws ?? -Infinity;
    if (flight.by === LEADER) party.throws = flight.start;
    // somebody who throws again and again has to be quick
    const time = Math.min(move.at / RATE, Math.max(QUICKEST, (flight.start - before) / PACE - QUICKEST));
    const rate = Math.min(move.at / time, 2.4);
    const from = Math.max(0, move.at - time * rate);
    this.#at(flight.start - time * PACE, () => man.act(move, { rate, from }));
    this.#at(flight.start, () => {
      const foe = this.#target(others, flight.lane);
      if (!foe || man.isDead) return;
      const seconds = Math.max(QUICKEST, (flight.end - flight.start) / PACE);
      this.#blows.shot(man, foe, 0, move, {
        misses: !flight.hits,
        seconds,
        thrown: kind === 'weapon' ? man.body.throws : kind,
      });
    });
  }

  #target(others, lane) {
    const foe = others.in(lane);
    return foe && !foe.isDead ? foe : (others.alive[0] ?? foe);
  }

  /** So many are left on either side, or so much life in a leader. */
  #weaken(strengths) {
    this.strengths = strengths;
    this.parties.forEach((party, side) => party.men.get(LEADER)?.body.left(strengths[side]));
  }

  /** The numbers, and a leader who is hit and in the end falls. */
  #planLosses() {
    this.#course.strengths.forEach(([frame, ...now], i) => {
      if (!i) return;
      const before = this.#course.strengths[i - 1].slice(1);
      this.#at(frame, () => {
        this.#weaken(now);
        this.parties.forEach((party, side) => {
          const leader = party.men.get(LEADER);
          if (leader && now[side] < before[side]) now[side] ? this.#hurt(leader) : this.#fall(leader);
        });
      });
    });
  }

  // ------------------------------------------------------------ what they do

  #march(man, goal, seconds) {
    if (man.isDead) return;
    const metres = Math.hypot(goal.x - man.x, goal.z - man.z);
    Object.assign(man, { way: [{ ...goal, y: null }], look: null });
    man.haste = metres / Math.max(QUICKEST, seconds) / man.pace;
  }

  /** Two who have met exchange a blow; when nobody falls by it, one of them wards it off, and who falls has tried to. */
  #meet(party, others, lane, frames) {
    const man = party.men.get(lane);
    const foe = others.in(lane);
    if (!foe || foe.isDead || man.isDead) return;
    const isAlone = !others.men.has(lane);
    man.look = Math.atan2(foe.x - man.x, foe.z - man.z);
    const lands = frames / PACE;
    const later = (LANES.indexOf(lane) % 4) * LATER;
    if (isAlone) return this.#strike(man, foe, lands + later, false);
    const falls = ({ tracks }) => tracks.get(lane).falls >= 0 && tracks.get(lane).falls <= this.#frame + frames + 1;
    const [mine, his] = [falls(party), falls(others)];
    if (his) return this.#strike(man, foe, lands, true);
    if (!mine && party === (lane % 2 ? this.left : this.right)) this.#strike(man, foe, lands + later, false);
  }

  #strike(man, foe, lands, isDeadly) {
    const { blow, ward } = exchange(man, foe, !isDeadly && !isBusy(foe));
    const seconds = man.body.casts ? Math.min(FLIES, lands / 2) : 0; // the spell leaves when the staff points at him
    man.act(blow, { ...inTime(blow, lands - seconds, { rate: RATE, lead: LEAD }), foe });
    const tried = isDeadly && !isBusy(foe) ? failing(blow, man, foe) : { ward, late: 0 };
    if (tried?.ward) foe.act(tried.ward, inTime(tried.ward, lands + tried.late, { rate: RATE }));
    if (seconds) this.#blows.shot(man, foe, lands - seconds, blow, { misses: false, isStopped: !!ward, seconds });
    else this.#blows.clash(man, foe, lands, { blow, ward });
  }

  #hurt(leader) {
    leader.act(any(leader.moves.hit), { rate: RATE });
    this.#blows.hurt(leader);
  }

  #fall(man) {
    if (man.isDead) return;
    this.#blows.fall(man);
    man.fall();
  }

  // ------------------------------------------------------------ places: metres to the right and towards the eye

  #where({ sign }, man, lane, x) {
    const depth = lane === LEADER ? 0 : LANES.indexOf(lane) - (LANES.length - 1) / 2;
    return [(x - MIDDLE) * METRE - sign * needsRoom(man), depth * this.#apart];
  }

  /** The place of a lane in the ring round a leader. */
  #ring({ sign }, others, man, lane) {
    const leader = others.men.get(LEADER);
    const [x, depth] = this.#where(others, leader, LEADER, others.tracks.get(LEADER).path[0][1]);
    const turn = (LANES.indexOf(lane) - (LANES.length - 1) / 2) * (man.body.isRider ? TURN_OF_RIDERS : TURN);
    const wide = Math.max(RING + girth(man) + Math.max(girth(leader), leader.body.front), reachOf(man));
    return [x - sign * Math.cos(turn) * wide, depth + Math.sin(turn) * wide];
  }

  #point([right, near]) {
    const { x, z, yaw } = this.#place;
    const [sin, cos] = [Math.sin(yaw), Math.cos(yaw)];
    return { x: x + right * cos + near * sin, z: z - right * sin + near * cos, y: null };
  }
}
