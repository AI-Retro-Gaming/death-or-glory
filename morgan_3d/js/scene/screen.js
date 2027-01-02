import * as THREE from 'three';
import { Crowd } from '../figures/crowd.js';
import { Wardrobe } from '../figures/wardrobe.js';
import { Effects } from '../effects/effects.js';
import { makeKit } from '../kit/index.js';
import { VIS } from '../scenery/gl.js';
import { Stage } from '../scenery/stage.js';
import { Battlefield } from './battlefield.js';
import { Beat } from './beat.js';
import { Camera } from './camera.js';
import { Photos } from './photos.js';
import { Theatre } from './theatre.js';

/** No picture lasts longer, however slow the machine: figures do not jump. */
const LONGEST_FRAME = 0.1;
const START_LOOK = 3;

/** Everything that is seen in three dimensions, and the loop that draws it. */
export class Screen {
  /** Called before every picture with the seconds that have passed. */
  onFrame = () => {};
  #canvas;
  #running = 0;
  #last = 0;
  #isBare = false;
  #size = [0, 0];
  #beat = new Beat();

  /**
   * @param {object} parts
   * @param {HTMLCanvasElement} parts.canvas
   * @param {string} parts.base address of the view
   * @param {import('../play/clock.js').Clock} parts.clock
   * @param {object} parts.quality { detail, resolution, rate }
   * @param {(point: THREE.Vector3, number: number) => void} parts.numbers
   * @param {(cue: object) => void} parts.sound something is to be heard (sounds.js)
   * @param {number} [parts.nearest] so near the eye may come, metres
   */
  static async open({ canvas, base, clock, quality, numbers, sound, nearest }) {
    const screen = new Screen();
    const stage = await Stage.open({ canvas, base, quality });
    const group = new THREE.Group();
    stage.scene.add(group);
    const light = { shared: stage.shared, VIS };
    const wardrobe = new Wardrobe({
      base,
      group,
      light,
      movers: stage.shadows.movers,
      receive: (shapes, shades) => stage.receive(shapes, shades),
    });
    const [kit, effects] = await Promise.all([
      makeKit({ base, renderer: stage.renderer, stage }),
      Effects.open({ stage, base }),
      wardrobe.open(),
    ]);
    Object.assign(screen, { stage, wardrobe, effects, clock });
    screen.#canvas = canvas;
    screen.crowd = new Crowd(stage.sun.lights);
    screen.field = new Battlefield({ base, stage, kit });
    screen.camera = new Camera(canvas, (x, z) => screen.field.posts?.floor(x, z) ?? 0, nearest);
    screen.photos = new Photos(canvas, (camera) => screen.#shoot(camera), (x, z) => screen.field.posts.top(x, z)); // prettier-ignore
    const { crowd, camera } = screen;
    screen.theatre = new Theatre({ wardrobe, crowd, camera, clock, effects, numbers, sound });
    screen.#join(group);
    return screen;
  }

  /** What is drawn besides the land: the figures in it, fog and marks over it. */
  #join(group) {
    const { stage } = this;
    stage.before.add((camera, eye, zoom, dt) => {
      group.visible = !this.#isAlone;
      stage.shadows.movers.forEach((movers) => (movers.visible = group.visible));
      if (group.visible) {
        const waterLevel = this.field.world.water.level;
        const unveils = !this.camera.isLed; // a conversation is a picture of who speaks
        this.crowd.draw(this.wardrobe.models, { camera, eye, zoom, waterLevel, dt, unveils });
      }
    });
    stage.above.add((renderer, camera) => {
      if (this.#isAlone || !this.field.isMarked) return;
      const scale = (this.#size[1] / 900) * stage.scale * devicePixelRatio;
      this.field.board.draw(renderer, camera.position, Math.max(0.7, scale), this.passed);
      this.field.fog.draw(renderer, this.passed);
    });
  }

  /** Whether the land is drawn without anybody in it: for a map, or before it is open. */
  get #isAlone() {
    return this.#isBare || !this.field.world;
  }

  /** Seconds of the last picture. */
  passed = 0;

  /**
   * A new battlefield.
   * @param {import('../game/field.js').Field} field
   * @param {(share: number) => void} step
   */
  async show(field, step) {
    this.theatre.clear();
    this.effects.clear();
    await this.field.open(field, step);
    const { posts, world } = this.field;
    this.theatre.open(posts);
    this.effects.enter({
      floor: (x, z) => posts.floor(x, z),
      top: (x, z) => posts.top(x, z),
      water: world.water.level,
      cells: this.field.waters(),
      closed: !!world.closed,
    });
    this.photos.forget();
    const [w, h] = world.play;
    this.camera.open(w, h, [w / 2, h - START_LOOK]);
    this.resize();
  }

  /** The tiles of some cells are different now: [x, y, tile][]. */
  change(tiles) {
    this.effects.flood(this.field.change(tiles));
    this.photos.forget();
  }

  /** Whether blood is seen, on the ground and on the wounded. */
  get gore() {
    return this.theatre.wounds.areShown;
  }

  set gore(isSeen) {
    this.theatre.wounds.areShown = isSeen;
    this.stage.shared.uGore.value = +isSeen;
  }

  resize() {
    const [width, height] = [this.#canvas.clientWidth, this.#canvas.clientHeight];
    if (!width || !height || (width === this.#size[0] && height === this.#size[1])) return;
    this.#size = [width, height];
    this.stage.size(width, height);
    this.camera.size(width, height);
  }

  get isRunning() {
    return this.#running > 0;
  }

  /** Nothing is drawn while nobody looks. */
  run(on) {
    if (on === this.isRunning) return;
    cancelAnimationFrame(this.#running);
    this.#running = 0;
    if (!on) return;
    this.#last = performance.now();
    const next = (now) => {
      this.#running = requestAnimationFrame(next);
      if (!this.#beat.takes(now, this.stage.quality.rate)) return;
      const dt = Math.min(LONGEST_FRAME, Math.max(0, (now - this.#last) / 1000));
      this.#last = now;
      if (this.field.world) this.#frame(dt);
    };
    this.#running = requestAnimationFrame(next);
  }

  #frame(dt) {
    this.passed = dt;
    const moved = this.clock.tick(dt);
    this.onFrame(dt, moved);
    this.theatre.update(moved);
    this.stage.reveal(this.theatre.middles());
    this.effects.update(moved, this.camera.camera);
    const camera = this.camera.update(dt, this.effects.tremble);
    this.stage.frame(camera, dt);
  }

  /** One picture of the bare land; the next one is an ordinary one again. */
  #shoot(camera) {
    this.#isBare = true;
    this.stage.photo(camera);
    this.#isBare = false;
  }

  /** Where a point of the land is in the window: [x, y, metres away, is before the camera]. */
  project(point) {
    const [width, height] = this.#size;
    const { camera } = this.camera;
    const away = point.distanceTo(camera.position);
    const at = point.clone().project(camera);
    return { x: ((at.x + 1) / 2) * width, y: ((1 - at.y) / 2) * height, away, isSeen: at.z < 1 };
  }

  /** Points of the window that a cell covers at this distance. */
  cellAt(away) {
    const { camera } = this.camera;
    return (4 / away) * (this.#size[1] / 2 / Math.tan(THREE.MathUtils.degToRad(camera.fov / 2)));
  }

  /** The cell under a point of the window, or null. */
  pick(clientX, clientY) {
    const { posts, world } = this.field;
    if (!world) return null;
    const { origin, direction } = this.camera.ray(clientX, clientY);
    const point = new THREE.Vector3();
    for (let away = 1, step = 0.8; away < 700; away += step) {
      point.copy(origin).addScaledVector(direction, away);
      const above = point.y - posts.top(point.x, point.z);
      if (above <= 0.05) {
        const [x, y] = [Math.floor(point.x / 4), Math.floor(point.z / 4)];
        const [w, h] = world.play;
        return x >= 1 && y >= 1 && x <= w && y <= h ? [x, y] : null;
      }
      step = Math.max(0.25, Math.min(8, above * 0.6));
    }
    return null;
  }

  dispose() {
    this.run(false);
    this.theatre.clear();
    this.camera.dispose();
    this.effects.dispose();
    this.stage.dispose();
  }
}
