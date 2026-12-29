import * as THREE from 'three';

const FALLS = 9.8;
/** What is left of its speed when it hits the ground: upwards, along it; and of its turning. */
const [SPRINGS, SLIDES, SPINS] = [0.32, 0.62, 0.55];
/** Slower than this it lies still, metres per second. */
const STILL = 0.5;
/** How fast it topples over once it has touched the ground, a second. */
const TOPPLES = 11;
/** Seconds from drop to drop while it flies. */
const DRIPS = 0.045;

/** The upper half slides off the lower one: how fast, upwards and along the blow, metres per second, and how far. */
const SLIPS = { up: 1.3, along: 2.6, brakes: 3.4 };
/** So long blood runs from it, seconds. */
const RUNS = 0.7;

/** Half of a body: it falls as the other half does, but away from it. */
export class Half {
  #copy;
  #way;
  #cut;
  #drips;
  #time = 0;
  #next = 0;
  #aside = new THREE.Vector3();

  /**
   * @param {object} copy the copy of the body that shows nothing but this half, see crowd.js
   * @param {object} how
   * @param {{ x: number, z: number }} how.way where the blow drives it
   * @param {{ joint: number, at: THREE.Vector3 }} how.cut the place where it bleeds
   * @param {(point: THREE.Vector3) => void} how.drips it loses blood at a place
   */
  constructor(copy, { way, cut, drips }) {
    this.#copy = copy;
    this.#way = way;
    this.#cut = cut;
    this.#drips = drips;
  }

  get copy() {
    return this.#copy;
  }

  step(dt) {
    const time = (this.#time += dt);
    const far = (SLIPS.along / SLIPS.brakes) * (1 - Math.exp(-SLIPS.brakes * time));
    const high = Math.max(0, SLIPS.up * time - (FALLS / 2) * time ** 2);
    this.#aside.set(this.#way.x * far, high, this.#way.z * far);
    if (time > RUNS || (this.#next -= dt) > 0) return;
    this.#next = DRIPS;
    this.#drips(this.#copy.spot(this.#cut, new THREE.Vector3()));
  }

  /** Does what the rest of the body does. */
  follow(parts, { position, yaw }) {
    this.#copy.show(parts);
    this.#copy.position.copy(position).add(this.#aside);
    this.#copy.yaw = yaw;
  }
}

/** A part of a body that was struck off: it flies, bounces and lies there. */
export class Piece {
  #copy;
  #floor;
  #drips;
  #start = new THREE.Vector3();
  #middle;
  #at;
  #speed;
  #spin;
  #radius;
  #level;
  #touched = false;
  #lies = false;
  #next = 0;

  /**
   * @param {object} copy the copy of the body that shows nothing but the part, see crowd.js
   * @param {object} how
   * @param {THREE.Vector3} how.middle of the part, in the world: it turns about it
   * @param {number} how.radius how high its middle is when it lies on the ground
   * @param {number | null} how.level how far it has turned over when it lies flat, radians; null: it lies any way round
   * @param {THREE.Vector3} how.speed
   * @param {number} how.spin radians per second
   * @param {(x: number, z: number) => number} how.floor
   * @param {(point: THREE.Vector3) => void} how.drips it loses blood at a place
   */
  constructor(copy, { middle, radius, level = null, speed, spin, floor, drips }) {
    this.#copy = copy;
    this.#start.copy(copy.position);
    this.#middle = middle.clone();
    this.#at = middle.clone();
    this.#speed = speed.clone();
    this.#spin = spin;
    this.#radius = radius;
    this.#level = level;
    this.#floor = floor;
    this.#drips = drips;
  }

  get copy() {
    return this.#copy;
  }

  /** Nothing moves it but the blow. */
  follow() {}

  /** @param {number} sink how deep the ground has taken it */
  step(dt, sink) {
    if (!this.#lies) this.#fly(dt);
    if (this.#touched && this.#level !== null) this.#topple(dt);
    this.#copy.position.copy(this.#start).add(this.#at).sub(this.#middle);
    this.#copy.position.y -= sink;
  }

  #fly(dt) {
    const [at, speed] = [this.#at, this.#speed];
    speed.y -= FALLS * dt;
    at.addScaledVector(speed, dt);
    this.#copy.turn += this.#spin * dt;
    if ((this.#next -= dt) < 0) {
      this.#next = DRIPS;
      this.#drips(at);
    }
    const ground = this.#floor(at.x, at.z) + this.#radius;
    if (at.y > ground) return;
    at.y = ground;
    this.#touched = true;
    speed.set(speed.x * SLIDES, Math.abs(speed.y) * SPRINGS, speed.z * SLIDES);
    this.#spin *= SPINS;
    if (speed.y < STILL) this.#lies = true;
  }

  /** Neither an arm nor what its hand holds stands upright on the ground: it falls to the nearer side. */
  #topple(dt) {
    const left = this.#level - this.#copy.turn;
    const nearest = left - Math.PI * Math.round(left / Math.PI);
    this.#copy.turn += nearest * (1 - Math.exp(-TOPPLES * dt));
  }
}
