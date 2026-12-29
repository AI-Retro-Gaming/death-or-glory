import * as THREE from 'three';
import { CELL, middle } from '../figures/posts.js';
import { Flight } from './flight.js';

const { degToRad, clamp } = THREE.MathUtils;
/** The lens all distances of detail are meant for. */
const NORMAL_LENS = Math.tan(degToRad(20));
const LENS = 38;
const HOME = { distance: 52, yaw: 0, tilt: 46 };
const NEAREST = 14;
/** So near a fight is watched, and how quickly the eye goes there and elsewhere. */
const CLOSE = 30;
const PACE = { usual: 7.5, close: 3 };
const EDGE = 2;
/** A press that moves less is a click, points. */
const STILL = 5;
const UP = new THREE.Vector3(0, 1, 0);
const KEYS = {
  KeyW: [0, -1], ArrowUp: [0, -1], KeyS: [0, 1], ArrowDown: [0, 1],
  KeyA: [-1, 0], ArrowLeft: [-1, 0], KeyD: [1, 0], ArrowRight: [1, 0],
}; // prettier-ignore

/** Direction from the target to the eye. */
const direction = ({ yaw, tilt }) => {
  const [a, b] = [degToRad(yaw), degToRad(tilt)];
  return new THREE.Vector3(Math.sin(a) * Math.cos(b), Math.sin(b), Math.cos(a) * Math.cos(b));
};
const copy = (view) => ({ ...view, target: view.target.clone() });

/**
 * The eye over the battlefield: moves with mouse, fingers and keys, glides to where something happens, and takes the
 * shots of a conversation.
 */
export class Camera {
  camera = new THREE.PerspectiveCamera(LENS, 1, 0.1, 4200);
  #nearest;
  /** While something else leads the eye the player does not. */
  isLed = false;
  onClick = () => {};
  onPoint = () => {};
  #element;
  #floor;
  #keys = new Set();
  #fingers = new Map();
  #press = null;
  #pinch = 0;
  #size = { width: 128, depth: 128, farthest: 130 };
  #now = { ...HOME, lens: LENS, target: new THREE.Vector3() };
  #to = copy(this.#now);
  #before = null;
  /** The distance before the eye came closer to a fight. */
  #wide = 0;
  /** Where the player looked before the enemy's turn. */
  #place = null;
  #flight = null;
  /** How much faster than normal the flight goes. */
  #pace = 1;
  /** Called when the flight is over. */
  #landed = () => {};
  #ending = new AbortController();

  /**
   * @param {HTMLElement} element takes the mouse and the fingers
   * @param {(x: number, z: number) => number} floor height of the ground
   */
  constructor(element, floor, nearest = NEAREST) {
    this.#nearest = nearest;
    this.#element = element;
    this.#floor = floor;
    element.addEventListener('contextmenu', (event) => event.preventDefault());
    element.addEventListener('pointerdown', (event) => this.#down(event));
    element.addEventListener('pointermove', (event) => this.#move(event));
    element.addEventListener('pointerup', (event) => this.#up(event));
    element.addEventListener('pointercancel', (event) => this.#fingers.delete(event.pointerId));
    element.addEventListener('wheel', (event) => this.#wheel(event), { passive: false });
    const { signal } = this.#ending;
    const press = (event) => {
      if (!event.defaultPrevented && event.target.tagName !== 'INPUT') this.#keys.add(event.code);
    };
    addEventListener('keydown', press, { signal });
    addEventListener('keyup', (event) => this.#keys.delete(event.code), { signal });
    addEventListener('blur', () => this.#keys.clear(), { signal });
  }

  dispose() {
    this.#ending.abort();
  }

  /** How much nearer or further things look than through the normal lens. */
  get zoom() {
    return Math.tan(degToRad(this.#now.lens / 2)) / NORMAL_LENS;
  }

  /** What the eye sees now, and where it is going to be when nobody moves it. */
  get view() {
    return copy(this.#now);
  }

  get aim() {
    return copy(this.#to);
  }

  /** A new battlefield of so many cells. */
  open(width, height, [x, y]) {
    const depth = (height + 2) * CELL;
    const wide = (width + 2) * CELL;
    this.#size = { width: wide, depth, farthest: clamp(Math.max(depth, wide * 0.7) * 1.05, 60, 190) };
    this.#to = { ...HOME, lens: LENS, target: this.#ground(middle(x), middle(y)) };
    this.#now = copy(this.#to);
    this.#before = null;
    this.#place = null;
    this.#wide = 0;
    this.land();
    this.isLed = false;
  }

  /** Glides to a cell. */
  look(x, y) {
    this.#to.target.copy(this.#ground(middle(x), middle(y)));
    this.#clamp();
  }

  lookAt(x, z) {
    this.#to.target.copy(this.#ground(x, z));
    this.#clamp();
  }

  /** Glides before a cell: { cell, height above the ground, distance, tilt, yaw }; `cut`: is there at once. */
  stand({ cell: [x, y], height = 0, distance, tilt, yaw = 0 }, cut = false) {
    this.#to = { ...this.#to, distance, tilt, yaw, target: this.#ground(middle(x), middle(y)) };
    this.#to.target.y += height;
    if (cut) this.#now = copy(this.#to);
  }

  /** Goes around what is in the middle of the picture. */
  spin(angle) {
    this.#to.yaw += angle;
  }

  /** Comes closer to a fight at this point; what the player does with the eye meanwhile counts. */
  approach(x, z) {
    const to = this.#to;
    if (this.isLed || (!this.#wide && to.distance <= CLOSE)) return;
    this.#wide ||= to.distance;
    to.distance = Math.min(to.distance, CLOSE);
    this.lookAt(x, z);
  }

  /** As far away as before the fight. */
  withdraw() {
    if (this.#wide) this.#to.distance = this.#wide;
    this.#wide = 0;
  }

  /**
   * Flies over the land to where the eye is meant to stand.
   * @param {object} route see routes.js
   * @param {(x: number, z: number) => number} top height of ground, roofs and trees
   * @param {number} [pace] how much faster than normal
   * @returns {Promise<void>} resolves when the eye is there
   */
  fly(route, top, pace = 1) {
    this.#flight = new Flight(route, top);
    this.#pace = pace;
    this.#now = this.#flight.step(0);
    this.isLed = true;
    return new Promise((resolve) => (this.#landed = resolve));
  }

  get isFlying() {
    return !!this.#flight;
  }

  /** The flight is over; from where it has come the eye glides to its end. */
  land() {
    const flight = this.#flight;
    if (!flight) return;
    this.#flight = null;
    this.isLed = false;
    flight.finish();
    this.#landed();
  }

  /** Notes where the player is looking; the eye follows the enemy now. */
  wander() {
    this.#place = this.#to.target.clone();
  }

  /** Back to that place. */
  comeBack() {
    if (this.#place) this.#to.target.copy(this.#place);
    this.#place = null;
  }

  /** The whole field from above, and back. */
  overview() {
    this.#wide = 0;
    if (this.#to.distance > this.#size.farthest * 0.95) return this.#restore({ ...HOME });
    this.#to = {
      ...this.#to,
      yaw: 0,
      tilt: 78,
      distance: this.#size.farthest,
      target: this.#ground(this.#size.width / 2, this.#size.depth / 2),
    };
  }

  /** Whether a cell lies well inside the picture; `edge` is the share left out at the borders. */
  sees(x, y, edge = 0.12) {
    const point = this.#ground(middle(x), middle(y)).project(this.camera);
    const inside = 1 - edge * 2;
    return point.z < 1 && Math.abs(point.x) < inside && point.y < inside && point.y > -inside + 0.25;
  }

  get isResting() {
    const { target, distance } = this.#now;
    return target.distanceTo(this.#to.target) < 1.2 && Math.abs(Math.log(distance / this.#to.distance)) < 0.05;
  }

  /** Leads the eye: { target, distance, yaw, tilt, lens, near }; `near`: what is nearer is not seen; `cut` without a way. */
  shoot(view, cut = false) {
    this.#before ??= copy(this.#to);
    this.isLed = true;
    this.#to = copy(view);
    this.#now.yaw = this.#to.yaw - this.#near(this.#to.yaw - this.#now.yaw);
    if (cut) this.#cut();
  }

  /** Back to where the player was looking; `cut` without a way. */
  release(cut = false) {
    if (!this.#before) return;
    this.#restore(this.#before);
    if (cut) this.#cut();
    this.#before = null;
    this.isLed = false;
  }

  /** Is there without a way, at once and not only in the next picture. */
  #cut() {
    this.#now = copy(this.#to);
    this.#stand();
  }

  update(dt, tremble = null) {
    if (this.#flight) this.#follow(dt);
    else this.#glide(dt);
    return this.#stand(tremble);
  }

  #follow(dt) {
    this.#now = this.#flight.step(dt * this.#pace);
    if (this.#flight.isOver) this.land();
  }

  #glide(dt) {
    if (!this.isLed) this.#travel(dt);
    const share = 1 - Math.exp(-dt * (this.#wide ? PACE.close : PACE.usual));
    const [now, to] = [this.#now, this.#to];
    now.target.lerp(to.target, share);
    for (const name of ['yaw', 'tilt', 'lens']) now[name] += (to[name] - now[name]) * share;
    now.distance *= (to.distance / now.distance) ** share;
  }

  #stand(tremble) {
    const now = this.#now;
    const eye = now.target.clone().addScaledVector(direction(now), now.distance);
    if (now.near === undefined) eye.y = Math.max(eye.y, this.#floor(eye.x, eye.z) + 0.8);
    if (tremble) eye.add(tremble);
    const { camera } = this;
    camera.position.copy(eye);
    camera.up.copy(UP);
    camera.lookAt(now.target);
    camera.fov = now.lens;
    camera.near = now.near ?? clamp(now.distance * 0.03, 0.08, 0.5);
    camera.updateProjectionMatrix();
    camera.updateMatrixWorld();
    return camera;
  }

  size(width, height) {
    this.camera.aspect = width / height;
  }

  /** The ray through a point of the window. */
  ray(clientX, clientY) {
    const box = this.#element.getBoundingClientRect();
    const point = new THREE.Vector2(
      ((clientX - box.left) / box.width) * 2 - 1,
      1 - ((clientY - box.top) / box.height) * 2,
    );
    const caster = new THREE.Raycaster();
    caster.setFromCamera(point, this.camera);
    return caster.ray;
  }

  /** Middle and corners of the land in the picture, for the small map: { x, z, corners }. */
  outline() {
    const { x, y, z } = this.#now.target;
    const corners = [
      [-1, 1],
      [1, 1],
      [1, -1],
      [-1, -1],
    ].map(([a, b]) => {
      const point = new THREE.Vector3(a, b, 0.5).unproject(this.camera).sub(this.camera.position).normalize();
      const away = Math.min(600, (this.camera.position.y - y) / Math.max(0.02, -point.y));
      return [this.camera.position.x + point.x * away, this.camera.position.z + point.z * away];
    });
    return { x, z, corners };
  }

  #ground(x, z) {
    return new THREE.Vector3(x, this.#floor(x, z) * 0.5, z);
  }

  #near(angle) {
    return angle - Math.round(angle / 360) * 360;
  }

  #restore(view) {
    const target = view.target ?? this.#to.target;
    this.#to = { lens: LENS, ...view, target: target.clone() };
    this.#now.yaw = this.#to.yaw - this.#near(this.#to.yaw - this.#now.yaw);
  }

  #clamp() {
    const { target } = this.#to;
    target.x = clamp(target.x, EDGE, this.#size.width - EDGE);
    target.z = clamp(target.z, EDGE, this.#size.depth - EDGE);
  }

  #travel(dt) {
    const step = new THREE.Vector3();
    for (const key of this.#keys) if (KEYS[key]) step.add(new THREE.Vector3(KEYS[key][0], 0, KEYS[key][1]));
    if (!step.lengthSq()) return;
    const quick = this.#keys.has('ShiftLeft') || this.#keys.has('ShiftRight') ? 2.5 : 1;
    const speed = Math.max(6, this.#to.distance * 0.55) * quick;
    step.normalize().applyAxisAngle(UP, degToRad(this.#to.yaw));
    this.#to.target.addScaledVector(step, speed * dt);
    this.#clamp();
  }

  #pan(dx, dy) {
    const { distance, yaw, tilt, lens, target } = this.#to;
    const perPoint = (distance * Math.tan(degToRad(lens / 2)) * 2) / this.#element.clientHeight;
    const [sin, cos] = [Math.sin(degToRad(yaw)), Math.cos(degToRad(yaw))];
    const down = dy / Math.max(0.35, Math.sin(degToRad(tilt)));
    target.x -= (dx * cos + down * sin) * perPoint;
    target.z -= (down * cos - dx * sin) * perPoint;
    this.#clamp();
  }

  #turn(dx, dy) {
    this.#to.yaw -= dx * 0.24;
    this.#to.tilt = clamp(this.#to.tilt + dy * 0.2, 24, 80);
  }

  #nearer(factor) {
    this.#wide = 0;
    this.#to.distance = clamp(this.#to.distance * factor, this.#nearest, this.#size.farthest);
  }

  #wheel(event) {
    event.preventDefault();
    if (!this.isLed) this.#nearer(Math.exp(event.deltaY * 0.0011));
  }

  #down(event) {
    this.#element.setPointerCapture(event.pointerId);
    this.#fingers.set(event.pointerId, [event.clientX, event.clientY]);
    this.#press = { button: event.button, x: event.clientX, y: event.clientY, isDrag: false };
    this.#pinch = 0;
  }

  #move(event) {
    const finger = this.#fingers.get(event.pointerId);
    if (!finger) return this.onPoint(event);
    const [dx, dy] = [event.clientX - finger[0], event.clientY - finger[1]];
    this.#fingers.set(event.pointerId, [event.clientX, event.clientY]);
    const press = this.#press;
    if (!press || this.isLed) return;
    press.isDrag ||= Math.hypot(event.clientX - press.x, event.clientY - press.y) >= STILL;
    if (this.#fingers.size === 2) return this.#pinched(dx, dy);
    if (!press.isDrag) return;
    if (press.button === 0) this.#pan(dx, dy);
    else this.#turn(dx, dy);
  }

  #pinched(dx, dy) {
    const [a, b] = [...this.#fingers.values()];
    const apart = Math.hypot(a[0] - b[0], a[1] - b[1]);
    if (this.#pinch) this.#nearer(this.#pinch / apart);
    this.#pinch = apart;
    this.#press.isDrag = true;
    this.#pan(dx / 2, dy / 2);
  }

  #up(event) {
    this.#fingers.delete(event.pointerId);
    if (this.#press && !this.#press.isDrag) this.onClick(event);
    if (!this.#fingers.size) this.#press = null;
  }
}
