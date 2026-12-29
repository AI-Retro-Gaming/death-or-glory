import * as THREE from 'three';

const { degToRad, radToDeg, lerp, smoothstep } = THREE.MathUtils;
/** The eye never comes nearer to roofs and tree tops than this, metres, unless a place of the way says otherwise. */
const ROOM = 7;
/** The way is measured so often, seconds, and the eye begins to climb so many of these measures before a tower. */
const MEASURE = 0.22;
const REACH = 6;
const NAMES = ['x', 'y', 'z', 'distance', 'yaw', 'tilt', 'lens', 'room'];

/** Direction from what the eye looks at to the eye. */
const direction = ({ yaw, tilt }) => {
  const [a, b] = [degToRad(yaw), degToRad(tilt)];
  return new THREE.Vector3(Math.sin(a) * Math.cos(b), Math.sin(b), Math.cos(a) * Math.cos(b));
};

/** Where the eye of a view is. */
export const eyeOf = (view) => direction(view).multiplyScalar(view.distance).add(view.target);

/**
 * A smooth curve through values at given times that never swings beyond them (Fritsch and Carlson): what stays the same
 * between two places stands still there.
 */
class Curve {
  #times;
  #values;
  #slopes;

  constructor(times, values, [first, last]) {
    this.#times = times;
    this.#values = values;
    const rise = values.slice(1).map((value, i) => (value - values[i]) / (times[i + 1] - times[i]));
    this.#slopes = values.map((_, i) => {
      if (i === 0) return first ? 0 : rise[0];
      if (i === values.length - 1) return last ? 0 : rise[i - 1];
      const [a, b] = [rise[i - 1], rise[i]];
      return a * b <= 0 ? 0 : (2 * a * b) / (a + b);
    });
  }

  at(time) {
    const times = this.#times;
    let i = 0;
    while (i < times.length - 2 && time > times[i + 1]) i++;
    const long = times[i + 1] - times[i];
    const t = Math.min(1, Math.max(0, (time - times[i]) / long));
    const [a, b] = [this.#values[i], this.#values[i + 1]];
    const [m, n] = [this.#slopes[i] * long, this.#slopes[i + 1] * long];
    const [t2, t3] = [t * t, t * t * t];
    return (2 * t3 - 3 * t2 + 1) * a + (t3 - 2 * t2 + t) * m + (3 * t2 - 2 * t3) * b + (t3 - t2) * n;
  }
}

/** A way of the eye through the air: past given views at given times, always above what stands in between. */
export class Flight {
  #time = 0;
  #seconds;
  #curves;
  #heights;
  #marks;

  /**
   * @param {object} route see routes.js
   * @param {{ at: number, view: object, room?: number }[]} route.keys the views { target, distance, yaw, tilt, lens } and
   *   when the eye is there, seconds
   * @param {boolean} [route.isMoving] it is on its way already when it begins
   * @param {{ at: number, happens: () => void }[]} [route.marks] what happens on the way
   * @param {(x: number, z: number) => number} top height of ground, roofs and trees
   */
  constructor({ keys, isMoving = false, marks = [] }, top) {
    this.#seconds = keys.at(-1).at;
    const times = keys.map(({ at }) => at);
    const values = keys.map(({ view, room = ROOM }) => ({ ...view, ...pick(view.target), room }));
    this.#curves = NAMES.map((name) => new Curve(times, values.map((value) => value[name]), [!isMoving, true])); // prettier-ignore
    this.#marks = [...marks];
    this.#heights = this.#climb(top);
  }

  get seconds() {
    return this.#seconds;
  }

  get isOver() {
    return this.#time >= this.#seconds;
  }

  /** The view after `dt` more seconds. */
  step(dt) {
    this.#time = Math.min(this.#seconds, this.#time + dt);
    while (this.#marks[0]?.at <= this.#time) this.#marks.shift().happens();
    return this.at(this.#time);
  }

  /** The rest of the way is left out: what was to happen on it happens now. */
  finish() {
    this.#time = this.#seconds;
    for (const { happens } of this.#marks.splice(0)) happens();
  }

  /** The view after so many seconds. */
  at(time) {
    const at = (time / this.#seconds) * (this.#heights.length - 1);
    const i = Math.min(Math.floor(at), this.#heights.length - 2);
    return this.#lifted(this.#view(time), lerp(this.#heights[i], this.#heights[i + 1], at - i));
  }

  #view(time) {
    const [x, y, z, distance, yaw, tilt, lens, room] = this.#curves.map((curve) => curve.at(time));
    return { target: new THREE.Vector3(x, y, z), distance, yaw, tilt, lens, room };
  }

  /** How much higher the eye has to be at each place of the way: it rises before a tower and sinks behind it. */
  #climb(top) {
    const count = Math.max(8, Math.ceil(this.#seconds / MEASURE));
    const places = Array.from({ length: count }, (_, i) => {
      const view = this.#view((i / (count - 1)) * this.#seconds);
      const eye = eyeOf(view);
      return Math.max(0, top(eye.x, eye.z) + view.room - eye.y);
    });
    const near = (i, k) => (places[i + k] ?? 0) * (1 - smoothstep(Math.abs(k), 0, REACH + 1));
    const widest = places.map((_, i) =>
      Math.max(...Array.from({ length: 2 * REACH + 1 }, (_, k) => near(i, k - REACH))),
    );
    const out = widest.map((_, i) => {
      const part = widest.slice(Math.max(0, i - 2), i + 3);
      return Math.max(places[i], part.reduce((a, b) => a + b) / part.length);
    });
    out[count - 1] = 0;
    return out;
  }

  #lifted({ room: _, ...view }, height) {
    if (height <= 0) return view;
    const line = direction(view).multiplyScalar(view.distance);
    line.y += height;
    const distance = line.length();
    return { ...view, distance, tilt: radToDeg(Math.asin(line.y / distance)) };
  }
}

const pick = ({ x, y, z }) => ({ x, y, z });
