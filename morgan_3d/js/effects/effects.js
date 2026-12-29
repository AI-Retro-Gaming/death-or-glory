import { Scene, Vector2, Vector3, PerspectiveCamera, WebGLRenderTarget, HalfFloatType } from 'three';
import { Bursts, spread, rand } from './bursts.js';
import { turbulence } from './noise.js';
import { particles } from './particles.js';
import { models } from './models.js';
import { lights } from './light.js';
import { traces } from './traces.js';
import { stains } from './stains.js';
import { bleed, breathe, burst, pool, wound } from './gore.js';
import { cast } from './spells.js';
import { shoot } from './shots.js';
import { shimmer, aura, updateAuras } from './auras.js';
import { shoreline, splash, flood } from './water.js';

/** Transient battlefield visuals. All elapsed times are in simulation seconds. */
export class Effects {
  #stage;
  #scene = new Scene();
  #uniforms;
  #batches;
  #e;
  #casts = new Set();
  #auras = new Set();
  #speed = 1;
  #until = 0;
  #disposed = false;
  /** Eye offset in metres. Apply only once to the unshaken camera. */
  tremble = new Vector3();

  /** Prepare the materials and instance buffers. No external pictures are required. */
  static async open({ stage, base }) {
    const effects = new Effects(stage);
    await effects.#warm();
    stage.above.add(effects.#draw);
    return effects;
  }

  constructor(stage) {
    this.#stage = stage;
    const { pic } = stage;
    const u = (this.#uniforms = {
      clock: { value: 0 },
      turbulence: { value: turbulence() },
      pixel: pic.u.uPx,
      terrain: { value: pic.main.depthTexture },
      picture: { value: pic.main.texture },
      uPI: pic.u.uPI,
      uCW: pic.u.uCW,
      sunView: { value: new Vector3() },
      daylight: { value: 1 },
    });
    this.#batches = [particles(u), lights(u), traces(u), models(u), stains(u)];
    this.#e = new Bursts(...this.#batches);
    for (const batch of this.#batches) this.#scene.add(batch.mesh);
  }

  async #warm() {
    const r = this.#stage.renderer;
    const previous = r.getRenderTarget();
    const tiny = new WebGLRenderTarget(2, 2, { type: HalfFloatType, depthBuffer: false });
    const camera = new PerspectiveCamera();
    try {
      await r.compileAsync(this.#scene, camera);
      r.setRenderTarget(tiny);
      r.render(this.#scene, camera);
    } finally {
      r.setRenderTarget(previous);
      tiny.dispose();
      this.clear();
    }
  }

  #draw = (renderer, camera) => {
    const t = this.#e.time;
    let visible = false;
    for (const batch of this.#batches) if (batch.prepare(t)) visible = true;
    if (!visible) return;
    const u = this.#uniforms,
      { pic, sun, shared } = this.#stage;
    u.clock.value = t;
    u.sunView.value.copy(shared.uSun.value).transformDirection(camera.matrixWorldInverse);
    u.daylight.value = 0.36 + 0.64 * Math.min(1, sun.lights[0].intensity / 5.6);
    renderer.render(this.#scene, camera);
  };

  /** Stop previous work and attach the new ground samplers and wet-cell snapshot. */
  enter({ floor, top = floor, water, cells }) {
    this.clear();
    const e = this.#e,
      world = this.#stage.world;
    e.floor = floor;
    e.top = (x, z) => top(x, z) ?? floor(x, z);
    e.water = water?.level ?? water ?? -Infinity;
    e.closed = !!world?.closed;
    e.wet = shoreline(cells ?? world?.cells, world?.w);
  }

  #busy(seconds) {
    this.#until = Math.max(this.#until, this.#e.time + seconds);
  }

  /** Steel contact at a world-space point. */
  clash(point, { heavy = false, late = 0 } = {}) {
    this.#e.blow(point, heavy, late, true);
    this.#busy(late + 0.29);
  }

  /**
   * A landed blow: cloth, dust and wood fragments, and what is in the body it has struck.
   * @param {{ blood?: string, way?: { x: number, z: number } }} how blood: see gore.js; way: the direction of the blow
   */
  hit(point, { blood, way, heavy = false, late = 0 } = {}) {
    wound(this.#e, point, { blood, way, heavy, t: late });
    this.#busy(late + 0.42);
  }

  /** Somebody loses blood, more or less much of it. */
  bleed(blood, point, { way, much, late } = {}) {
    bleed(this.#e, blood, point, { way, much, t: late });
  }

  /** A body bursts, or a part of it. */
  burst(blood, point, { much } = {}) {
    burst(this.#e, blood, point, { much });
  }

  /** Something goes over a body: what is seen of it at one place in this moment, see BREATHS in gore.js. */
  breathe(kind, point, size) {
    breathe(this.#e, kind, point, size);
  }

  /** It spreads under somebody who has fallen, up to r metres. */
  pool(blood, x, z, r) {
    pool(this.#e, blood, x, z, r);
  }

  /** Kick up dirt at the walking surface. */
  dust(x, z, { count = 6, size = 0.5, late = 0 } = {}) {
    this.#e.dust(x, z, late, count, size);
  }

  /** Spray and a spreading ripple, centred on the supplied water height. */
  splash(x, y, z, { count = 23, power = 1 } = {}) {
    splash(this.#e, x, y, z, count, power);
  }

  /**
   * Animate through impact and return the delay to landing, including late. seconds: time in the air, else by kind;
   * blood: what is in the body it strikes.
   */
  shot(kind, from, to, { late = 0, misses = false, seconds, blood } = {}) {
    const end = shoot(this.#e, kind, from, to, { late, misses, seconds, blood });
    this.#busy(end);
    return end;
  }

  /** Resolve at the control handoff, or immediately on clear. hit(index, how) runs once per impact. */
  spell(id, options) {
    const task = cast(this.#e, id, options);
    return new Promise((resolve) => {
      task.resolve = resolve;
      this.#casts.add(task);
    });
  }

  /** Start a persistent status at figure foot positions. Returns move(points) and end(). */
  aura(kind, points) {
    return aura(this.#e, this.#auras, kind, points);
  }

  /** Warm one-second rest effect. */
  camp(points) {
    shimmer(this.#e, points, false);
    this.#busy(1);
  }

  /** Light motes for an arrival or disappearance. */
  flicker(points) {
    shimmer(this.#e, points, true);
    this.#busy(0.84);
  }

  /** Ground tremor, with intermittent debris around the camera's aim. */
  quake(seconds) {
    if (!(seconds > 0)) throw RangeError(`A quake of ${seconds} seconds`); // it would never end, nor the eye come to rest
    const e = this.#e;
    e.shake(0, seconds, 1.67);
    e.quakeEnd = e.time + seconds;
    e.nextDust = e.time;
    this.#busy(seconds);
  }

  /** Advance the previous shoreline across the changed cells, in metres. */
  flood(changes) {
    if (changes.length) this.#busy(flood(this.#e, changes, this.#stage));
  }

  /** Switch between normal and fourfold simulation time. */
  hurry(on) {
    this.#speed = on ? 4 : 1;
  }

  /** Long-lived marks, auras, ambient footfalls and particle tails do not hold play. */
  get isBusy() {
    return this.#casts.size > 0 || this.#e.time < this.#until;
  }

  #shake(camera) {
    const e = this.#e;
    let size = 0;
    for (let i = e.shocks.length - 1; i >= 0; i--) {
      const q = e.shocks[i],
        age = e.time - q.start;
      if (age >= q.life) e.shocks.splice(i, 1);
      else if (age >= 0) size += q.size * (1 - age / q.life) ** 1.5;
    }
    const t = e.time * 38;
    this.tremble
      .set(Math.sin(t), Math.sin(t * 1.31 + 1), Math.sin(t * 0.83 + 2))
      .multiplyScalar(Math.min(0.27, 0.147 * size));
    if (e.time >= e.quakeEnd) return;
    e.nextDust = Math.max(e.nextDust, e.time - 1.3);
    while (e.time >= e.nextDust) {
      const t = e.nextDust - e.time;
      e.nextDust += 0.075;
      const p = camera.position,
        dir = camera.matrixWorld.elements;
      const d = (p.y - e.floor(p.x, p.z)) / Math.max(0.3, dir[9]);
      const x = p.x - dir[8] * d + spread(12),
        z = p.z - dir[10] * d + spread(12);
      e.dust(x, z, t, 4, 0.43 + rand(0.44));
      e.dirt(x, e.top(x, z), z, t, 4, 0.51);
    }
  }

  /** Advance before stage.frame. dt may cross any number of impacts. */
  update(dt, camera) {
    const e = this.#e;
    e.time += dt * this.#speed;
    for (const task of this.#casts) {
      while (this.#casts.has(task) && task.next < task.events.length && task.events[task.next].at <= e.time + 1e-8) {
        const { i, how } = task.events[task.next++];
        task.hit?.(i, how);
      }
      if (e.time + 1e-8 >= task.end) {
        this.#casts.delete(task);
        task.resolve();
      }
    }
    updateAuras(e, this.#auras);
    if (e.surge && !e.surge.update(e.time)) e.surge = null;
    if (e.shocks.length || this.tremble.lengthSq()) this.#shake(camera);
  }

  /** Cancel pending impacts and settle all promises without detaching from Stage. */
  clear() {
    for (const task of this.#casts) task.resolve();
    this.#casts.clear();
    this.#auras.clear();
    this.#e.surge?.dispose();
    this.#e.surge = null;
    this.#e.shocks.length = 0;
    this.#e.time = this.#e.quakeEnd = this.#until = 0;
    this.tremble.setScalar(0);
    for (const batch of this.#batches) batch.clear();
  }

  /** Unregister the draw hook and free all owned GPU resources. */
  dispose() {
    if (this.#disposed) return;
    this.clear();
    this.#disposed = true;
    this.#stage.above.delete(this.#draw);
    for (const batch of this.#batches) batch.dispose();
    this.#uniforms.turbulence.value.dispose();
    this.#scene.clear();
  }
}
