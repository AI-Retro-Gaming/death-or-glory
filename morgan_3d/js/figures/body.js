import * as THREE from 'three';
import { UNHURT } from './injuries.js';
import { Half, Piece } from './piece.js';

/** How high the hips of someone lying on the ground are, metres. */
const LYING = 0.13;

/**
 * How a part flies off: along the blow, upwards, and at random, metres per second; how fast it turns, radians. What is
 * thicker than a head is as much slower.
 */
const FLIES = { along: 1.9, up: 3.1, aside: 1.1, spin: 13 };
const LIGHT = 0.11;
/** The hands by the arms that end in them; what reaches farther out of one than so many metres decides how it lies. */
const HANDS = { right: 'r', left: 'l' };
const LONG = 0.35;
const UP = new THREE.Vector3(0, 1, 0);
const spread = (width) => (Math.random() * 2 - 1) * width;

/** One man as he is seen: himself with his weapon, the animal under him, floating or walking. */
export class Body {
  #crowd;
  #copy;
  #mount;
  /** On the back of an animal, with the hips where a figure on foot has the soles. */
  #sits;
  #hover;
  #hips;
  /** How much higher than on the ground he is while he stands: whoever floats does so in his movements, too. */
  #rise = 0;
  #saddle = new THREE.Vector3();
  #place = new THREE.Vector3();
  #fall = 0;
  #wear;
  #pieces = [];

  /**
   * @param {import('./crowd.js').Crowd} crowd
   * @param {object} outfit see Wardrobe.dress
   * @param {{ size: number, tint: number[], veil: number[] }} [own] how this man differs from the others in his squad;
   *   veil: the colour in which he is seen through walls
   */
  constructor(crowd, outfit, { size = 1, tint = [1, 1, 1], veil } = {}) {
    const wear = { size: outfit.size * size, tint: outfit.tint.map((c, i) => c * tint[i]), dye: outfit.dye, veil };
    this.#crowd = crowd;
    this.#wear = wear;
    this.moves = outfit.moves;
    this.shoots = outfit.shoots;
    this.throws = outfit.throws;
    this.casts = outfit.casts;
    this.steel = outfit.steel;
    /** What his blows do to a body, see scene/wounds.js. */
    this.harm = outfit.harm;
    /** What is in him, see effects/gore.js. */
    this.blood = outfit.blood;
    this.burns = outfit.fire;
    this.family = outfit.family;
    this.size = wear.size;
    this.height = outfit.model.height * wear.size;
    /** How far what he has in his right hand reaches beyond it, metres when he is of the usual size. */
    this.weapon = outfit.model.held?.r.reach;
    /** So far to the left of the enemy he looks in a fight because of the animal under him, radians. */
    this.veer = outfit.veer ?? 0;
    /** Where blows have to reach him: 'high' above the ground, 'low' near it, or null for whoever is as tall as a man. */
    this.level = outfit.level ?? null;
    /** So far before his place his body begins, metres: a beast is long. */
    this.front = (outfit.front ?? 0) * wear.size;
    /** Whether he wards blows off with a shield. */
    this.isShielded = outfit.model.isShielded;
    this.#hover = outfit.hover;
    this.#copy = crowd.add(outfit.model, wear);
    this.#hips = outfit.model.poses.bone('hips');
    this.#sits = outfit.sits;
    if (outfit.hover) this.#rise = this.#lift(outfit.model.poses, outfit.moves.stand[0]) * wear.size;
    if (outfit.mount) this.#mount = crowd.add(outfit.mount.model, { ...wear, tint: [1, 1, 1], dye: false });
  }

  get position() {
    return this.#copy.position;
  }

  get isRider() {
    return !!this.#mount;
  }

  /** How far he gets with two steps of a way to run, metres. */
  stride({ speed, duration }) {
    return (speed || 5) * duration * this.size;
  }

  set shown(on) {
    for (const copy of [this.#copy, ...this.#pieces.map((piece) => piece.copy)]) copy.shown = on;
    if (this.#mount) this.#mount.shown = on;
  }

  place(x, y, z, yaw) {
    this.#place.set(x, y, z);
    this.#copy.yaw = yaw;
    if (this.#mount) this.#mount.yaw = yaw;
  }

  /** @param {[object, number, number][]} parts moves with time and weight; `fallen` from 0 to 1 while he dies */
  show(parts, fallen = 0) {
    this.#fall = fallen;
    this.#copy.show(parts);
    this.#copy.position.copy(this.#place);
    if (this.#mount) this.#ride(parts);
    else this.#copy.position.y += this.#hover * (1 - fallen);
    for (const piece of this.#pieces) piece.follow(parts, this.#copy);
  }

  /** Where a hand is, 'r' or 'l', the 'tip' of the weapon in the right one or the 'staff' in the left; without hands the chest. */
  source(name, out) {
    const hand = name === 'l' || name === 'staff' ? 'l' : 'r';
    const { joint, reach } = this.#copy.model.held[hand];
    if (joint === undefined) return this.chest(out);
    return this.#copy.joint(joint, out, name === hand ? 0 : reach);
  }

  /**
   * Where what he holds is at the moment of a movement: places on it, seen from his own place while he looks at the enemy,
   * x to his left, z ahead, metres; his fist when there is nothing in those hands.
   * @param {object} move one of moves
   * @param {('r' | 'l')[]} [hands]
   */
  holds(move, hands = ['r', 'l']) {
    const { poses, held } = this.#copy.model;
    const row = poses.row(move, move.at);
    const saddle = this.#mount ? this.#saddleIn(move) : new THREE.Vector3();
    const floats = new THREE.Vector3(0, this.#hover, 0);
    const find = (hand) => (place) =>
      poses
        .carry(held[hand].joint, row, place, new THREE.Vector3())
        .add(saddle)
        .multiplyScalar(this.size)
        .applyAxisAngle(UP, this.veer)
        .add(floats);
    const found = hands.flatMap((hand) => held[hand].places.map(find(hand)));
    return found.length ? found : [find(hands[0])(new THREE.Vector3())];
  }

  chest(out) {
    return out.copy(this.#copy.position).setY(this.#at(this.#sits ? 0.45 * this.size : this.height * 0.68));
  }

  /** Where he bleeds: where he was struck, see struck(), or where a part of him was; the heart if nothing is known. */
  wound(out, part = null, place = null) {
    const { parts } = this.#copy.model;
    const { joint, cut } = parts.known[part] ?? {};
    return this.#copy.spot(part ? { joint, at: cut } : (place ?? parts.heart), out);
  }

  /** What he strikes with, where it is now: places along his weapon, his fist, or the part of a beast that comes forward. */
  edges(move) {
    const { held, parts } = this.#copy.model;
    const { joint, places } = held[move.source === 'l' ? 'l' : 'r'];
    if (joint === undefined) return [this.#copy.spot(this.#foremost(parts.places, move), new THREE.Vector3())];
    const along = move.source !== 'l' && places.length ? places.map(({ y }) => y) : [0];
    return along.map((metres) => this.#copy.joint(joint, new THREE.Vector3(), metres));
  }

  /**
   * Where something that strikes him now is nearest to him.
   * @param {THREE.Vector3[]} edges see edges()
   * @returns {{ place: { joint: number, at: THREE.Vector3, region: string }, at: THREE.Vector3, edge: THREE.Vector3 }}
   *   the place of his body, where it is in the world, and what is nearest to it
   */
  struck(edges) {
    const near = { far: Infinity };
    for (const place of this.#copy.model.parts.aims) {
      const at = this.#copy.spot(place, new THREE.Vector3());
      for (const edge of edges) {
        const far = at.distanceTo(edge);
        if (far < near.far) Object.assign(near, { far, place, at, edge });
      }
    }
    return near;
  }

  /** Any place of his body. */
  anywhere(out) {
    const { places } = this.#copy.model.parts;
    return this.#copy.spot(places[Math.floor(Math.random() * places.length)], out);
  }

  /** So many life points are left to him, a leader: what he has lost is seen on him. */
  left(points) {
    this.#copy.injured = Math.max(0, UNHURT - points);
  }

  /** Blood or something else (COATS in crowd.js) covers him, what he holds, what he rides and what he has lost. */
  stain(what, much, most) {
    for (const copy of [this.#copy, ...this.#pieces.map((piece) => piece.copy)]) copy.stain(what, much, most);
    this.#mount?.stain(what, much, most);
  }

  /** What can be struck off him. */
  get parts() {
    return this.#copy.model.parts.names;
  }

  /** Nothing is left of a part of him. */
  lose(part) {
    this.#copy.lose(part);
  }

  /**
   * A part of him is struck off and flies away; his upper half falls with the rest, but beside it.
   * @param {string} part one of parts
   * @param {object} how
   * @param {{ x: number, z: number }} how.way where the blow drives it
   * @param {number} [how.force] how much harder than a blow
   * @param {(x: number, z: number) => number} how.floor
   * @param {(point: THREE.Vector3) => void} how.drips it loses blood at a place
   */
  sever(part, { way, force = 1, floor, drips }) {
    const { joint, cut, middle, radius } = this.#copy.model.parts.known[part];
    const copy = this.#crowd.add(this.#copy.model, this.#wear);
    copy.cut(part, this.#copy);
    copy.stain(this.blood, 0.6);
    copy.shown = this.#copy.shown;
    this.lose(part);
    if (part === 'upper') return void this.#pieces.push(new Half(copy, { way, cut: { joint, at: cut }, drips }));
    copy.freeze();
    const light = force * Math.min(1, LIGHT / radius);
    const speed = new THREE.Vector3(way.x * FLIES.along, FLIES.up, way.z * FLIES.along);
    speed.add(new THREE.Vector3(spread(FLIES.aside), spread(FLIES.aside), spread(FLIES.aside))).multiplyScalar(light);
    const at = copy.spot({ joint, at: middle }, new THREE.Vector3());
    const spin = (Math.random() < 0.5 ? -1 : 1) * FLIES.spin * light * (0.6 + Math.random() * 0.8);
    const ends = this.#endsOf(part, copy);
    const level = ends && copy.level(...ends);
    this.#pieces.push(new Piece(copy, { middle: at, radius: radius * this.size, level, speed, spin, floor, drips }));
  }

  /** Two points along a part, or along what its hand holds, when that is longer; null when it is as wide as long. */
  #endsOf(part, copy) {
    const { parts, held } = copy.model;
    const { joint, cut, tip } = parts.known[part];
    const thing = held[HANDS[part]];
    if (thing?.reach > LONG)
      return [0, thing.reach].map((along) => copy.joint(thing.joint, new THREE.Vector3(), along));
    return tip && [{ joint, at: cut }, tip].map((place) => copy.spot(place, new THREE.Vector3()));
  }

  /** What was struck off him goes its way; sink: how deep the ground has taken him. */
  scatter(dt, sink) {
    for (const piece of this.#pieces) piece.step(dt, sink);
  }

  /** The highest point, for badges. */
  get top() {
    return this.#at(this.#sits ? 1.05 * this.size : this.height);
  }

  leave() {
    for (const copy of [this.#copy, ...this.#pieces.map((piece) => piece.copy)]) this.#crowd.remove(copy);
    if (this.#mount) this.#crowd.remove(this.#mount);
  }

  /** A height above his soles, or above the saddle of a rider. */
  #at(height) {
    return this.#copy.position.y + this.#rise + height;
  }

  #lift(poses, stand) {
    return poses.point(this.#hips, poses.row(stand, 0), new THREE.Vector3()).y;
  }

  #ride(parts) {
    const mount = this.#mount;
    mount.position.copy(this.#place);
    mount.show(parts.map(([move, time, weight]) => [this.#below(move), this.#beneath(move, time), weight]));
    const { seat } = mount.model.poses.sockets;
    if (!this.#fall || !this.#sits) {
      mount.joint(seat, this.#saddle);
      this.#copy.position.copy(this.#saddle);
      this.#saddle.sub(this.#place);
      return;
    }
    // he falls from where he sat, and in the end his hips lie on the ground
    const hips = this.#copy.joint(this.#hips, new THREE.Vector3()).y - this.#copy.position.y;
    const y = this.#saddle.y + (LYING - hips - this.#saddle.y) * this.#fall;
    this.#copy.position.add(this.#saddle).setY(this.#place.y + y);
  }

  /** Which place of a beast strikes in a movement: it is in front then, and farther than when the beast stands. */
  #foremost(places, move) {
    const { poses } = this.#copy.model;
    const [then, still] = [poses.row(move, move.at), poses.row(this.moves.stand[0], 0)];
    const ahead = ({ joint, at }, row) => poses.carry(joint, row, at, new THREE.Vector3()).z;
    const comes = places.map((place) => 2 * ahead(place, then) - ahead(place, still));
    return places[comes.indexOf(Math.max(...comes))];
  }

  /** The saddle at the moment of a movement, seen from the animal's place. */
  #saddleIn(move) {
    const { poses } = this.#mount.model;
    return poses.point(
      poses.sockets.seat,
      poses.row(this.#below(move), this.#beneath(move, move.at)),
      new THREE.Vector3(),
    );
  }

  #below(move) {
    return { clip: move.mount, duration: move.stride, loop: move.loop };
  }

  /** How far the animal is in its movement: it goes along with a gait, and has the moment of a blow together with its rider. */
  #beneath({ duration, stride, loop, speed, at, beat }, time) {
    if (loop && !speed) return time;
    if (loop || beat === null) return (time / duration) * stride;
    return time < at ? (time / at) * beat : beat + ((time - at) / (duration - at)) * (stride - beat);
  }
}
