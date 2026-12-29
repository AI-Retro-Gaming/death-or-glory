import * as THREE from 'three';
import { load } from './load.js';
import { furnish, prepare, receive } from './prepare.js';
import { daylight } from '../world/daylight.js';
import { patchEngine, shared, uniforms } from './gl.js';
import { picture, freeTexture } from './assets.js';
import { makeSky, SkyLight } from './sky.js';
import { makeSun } from './sun.js';
import { LIGHTS, Shadows } from './shadows.js';
import { Picture } from './picture.js';
import { shine } from './light.js';
import { Falling } from './falling.js';
import { Bolts } from './bolts.js';
import { mirror } from './mirror.js';
import { Pace } from './pace.js';
import { fire } from './fire.js';
import { Glimpse } from './glimpse.js';

const detail = {
  high: { grass: 1, shadow: 1, samples: 4, near: 1 },
  medium: { grass: 0.6, shadow: 0.625, samples: 4, near: 1.35 },
  low: { grass: 0.3, shadow: 0.5, samples: 0, near: 2 },
};
const white = new THREE.Vector3(1, 1, 1);
/** Pictures for maps: how much brighter a dark land may be made, and haze as on a clear day. */
const MOST_GAIN = 3.4;
const CLEAR_AIR = [0.00125, 45, 0.0045];
let primary;

/** Landscape renderer. The host owns the camera, frame clock and actors. */
export class Stage {
  /** Load common resources. Base is the site root. */
  static async open({ canvas, base = './', quality }) {
    patchEngine();
    const stage = new Stage();
    stage.base = new URL(String(base).replace(/\/?$/, '/') + 'assets/scenery/', document.baseURI).href;
    stage.shared = primary ? uniforms() : shared;
    primary ??= stage;
    const r = (stage.renderer = new THREE.WebGLRenderer({ canvas, powerPreference: 'high-performance' }));
    r.outputColorSpace = THREE.LinearSRGBColorSpace;
    // Some drivers show the colour a picture is cleared with in empty parts of the page: it stays black and clear.
    r.setClearColor(0x000000, 0);
    r.shadowMap.enabled = true;
    r.shadowMap.type = THREE.PCFShadowMap;
    r.shadowMap.autoUpdate = false;
    r.info.autoReset = false;
    stage.pace = new Pace(r.getContext());
    stage.sun = makeSun(stage.scene, stage.shared.uSun.value);
    for (const light of stage.sun.lights) {
      light.layers.enable(1);
      light.layers.enable(2);
      light.layers.enable(LIGHTS);
    }
    stage.shadows = new Shadows(stage.sun.lights);
    stage.skyTex = await picture(stage.base + 'sky.webp', { mip: false });
    stage.sky = makeSky(stage.scene, stage.skyTex, stage.shared.sky);
    stage.sky.layers.enable(1);
    stage.skyLight = new SkyLight(r, stage.shared.sky);
    stage.pic = new Picture(r, stage.shared);
    stage.pic.prepare();
    await furnish(r, stage.pic.screen);
    stage.glimpse = new Glimpse(r.getContext());
    stage.scene.matrixWorldAutoUpdate = false; // once for each picture is enough, see draw()
    stage.falling = new Falling({ pic: stage.pic, uTime: stage.shared.uTime });
    stage.width = canvas.clientWidth || canvas.width;
    stage.height = canvas.clientHeight || canvas.height;
    stage.quality = quality;
    return stage;
  }

  scene = new THREE.Scene();
  before = new Set();
  above = new Set();
  bolts = new Bolts();
  reflect = mirror();
  /** Where the eye was in the last picture with water. */
  mirrored = new THREE.Matrix4();
  /** All numbers of the light over the land, see world/daylight.js. */
  daylight = daylight();
  isPhoto = false;
  /** Nobody sees the pictures: how long they take while the land is being made says nothing about later ones. */
  isCovered = false;
  turn = 0;
  transient = 0;
  settings = { detail: 'high', resolution: 'auto', rate: 60 };

  /**
   * Replace the current world. Progress runs from zero to one.
   * @param {object} world
   * @param {{ light?: object, step?: (share: number) => void }} options See world/daylight.js.
   */
  async show(world, { light = {}, step = () => {} } = {}) {
    if (this.loading) throw Error('Wait for the current landscape to finish loading');
    this.clear();
    this.loading = true;
    try {
      await this.load(world, light, step);
    } catch (error) {
      this.clear();
      throw error;
    } finally {
      this.loading = false;
    }
    step(1);
  }

  /** Prepare the selected landscape and its scene resources. */
  load(world, light, step) {
    return load(this, world, light, step);
  }

  /** Everything in the land is there: what it is drawn with goes to the card before anybody sees it. */
  prepare() {
    return prepare(this);
  }

  /** The same for somebody who comes while the player looks on: his shapes, and those that throw his shadow. */
  receive(shapes, shades) {
    return receive(this, shapes, shades);
  }

  /** Another time of day, another weather: at once, over the same land. */
  shine(setting) {
    this.daylight = daylight(setting, this.world);
    shine(this, this.daylight);
    this.falling.set(this.daylight);
    this.stale = true;
  }

  /** Use the flame sockets from town.lights, or the generator's light records. */
  lights(sources) {
    this.fire?.dispose();
    this.fire = fire(this, this.world, this.land, this.light, sources);
  }

  /** Apply the generator's in-place edit result. */
  change(world, delta) {
    if (world !== this.world) throw Error('Edit belongs to a different world');
    if (!delta.parts.length) return;
    this.land.change(delta, this.renderer);
    if (delta.parts.includes('light')) this.lights();
    this.plants?.change(delta);
    this.sun.invalidate();
    this.stale = true;
  }

  /** Sample the generator's continuous ground, excluding bridges and floors on structures. */
  floor(x, z) {
    return this.land?.floor(x, z) ?? 0;
  }

  get quality() {
    return { ...this.settings };
  }
  set quality(value) {
    const next = { ...this.settings, ...value };
    if (
      !detail[next.detail] ||
      ![30, 60, 120].includes(next.rate) ||
      !(next.resolution === 'auto' || (next.resolution >= 0.4 && next.resolution <= 1))
    ) {
      throw RangeError('Invalid landscape quality');
    }
    this.settings = next;
    this.level = detail[next.detail];
    this.configureBuffers();
    this.pace.reset();
    this.size(this.width, this.height);
  }

  /** Underground only the contact shadows on the floor need the cascades. */
  configureBuffers() {
    const cave = this.world?.closed && this.world.kind === 'cave';
    this.sun.resize(this.level.shadow * (cave ? 0.5 : 1));
    const samples = cave && this.settings.detail !== 'high' ? 0 : this.level.samples;
    if (this.pic.main.samples !== samples) {
      this.pic.main.dispose();
      this.pic.main.samples = samples;
    }
  }

  /** Resize in CSS pixels. The host updates camera aspect. */
  size(width, height) {
    this.width = width;
    this.height = height;
    const d = Math.min(2.25, globalThis.devicePixelRatio || 1);
    const W = Math.max(2, Math.round(width * d)),
      H = Math.max(2, Math.round(height * d));
    const { resolution, detail } = this.settings;
    const isAuto = resolution === 'auto';
    const part = (share) => [W, H].map((length) => Math.max(2, Math.round(length * share)));
    this.scale = isAuto ? this.pace.share : resolution;
    const canvas = this.renderer.domElement;
    if (canvas.width !== W || canvas.height !== H) this.renderer.setSize(W, H, false);
    const isDim = this.world?.closed && this.world.kind === 'cave' && detail === 'low';
    this.pic.size(part(this.scale), isAuto ? [W, H] : part(resolution), [W, H], isDim ? 2 : 1);
    this.stale = true;
  }

  /** Brief tint, exposure and camera impulse. Shake is in metres. */
  mood({ dark = 0, tint = 0xffffff, flash = 0, shake = 0 } = {}) {
    const c = new THREE.Color();
    if (Array.isArray(tint)) c.fromArray(tint);
    else c.set(tint);
    this.pic.u.uGrade.value.set(c.r, c.g, c.b).multiplyScalar(1 - dark);
    this.pic.u.uFlash.value = flash;
    this.transient = shake;
  }

  /** Poll before animating on uncapped displays to keep at most three pictures in flight. */
  canDraw() {
    return !this.loading && this.pace.available();
  }

  /** Render one frame. dt is in seconds. */
  frame(camera, dt) {
    if (this.loading || !this.world || !this.water) return;
    const { pace, settings, shared, pic, level } = this;
    const now = performance.now();
    const elapsed = (now - (this.previous ?? now)) * 0.001;
    this.previous = now;
    if (this.turn > 2 && !this.isPhoto) pace.begin();
    const pos = camera.position.clone();
    const time = (shared.uTime.value += dt);
    this.turn++;
    camera.position.x += Math.sin(time * 93) * this.transient;
    camera.position.y += Math.cos(time * 72) * this.transient;
    camera.updateWorldMatrix(true, false);
    const eye = shared.uEye.value.setFromMatrixPosition(camera.matrixWorld);
    const zoom = 1 / (camera.projectionMatrix.elements[5] * Math.tan(Math.PI / 9));
    // A long lens brings everything behind a face near: nothing is drawn finer than through the usual one.
    shared.uZoom.value = (this.isPhoto ? zoom : Math.max(1, zoom)) * level.near;
    this.sun.fit(camera, this.turn);
    this.fire.update(camera, eye);
    for (const fn of this.before) fn(camera, eye, shared.uZoom.value, dt);
    this.plants?.update(camera, eye, shared.uZoom.value, level.grass, this.isPhoto);
    pic.camera(camera, zoom);
    pic.u.uBolt.value = this.bolts.update(dt, this.daylight.bolts);
    this.draw(camera, eye);
    pace.end();
    pace.submitted();
    camera.position.copy(pos);
    camera.updateMatrixWorld();
    const fade = Math.exp(-6 * dt);
    this.transient *= fade;
    pic.u.uFlash.value *= fade;
    pic.u.uGrade.value.lerp(white, 1 - fade);
    if (this.isPhoto) return;
    const isFree = settings.resolution === 'auto' && !this.isCovered;
    if (pace.tick(elapsed, isFree ? settings.rate : 0)) this.size(this.width, this.height);
  }

  /** One picture as a map shows the land: by night as bright as by day, clear air and nothing that falls. */
  photo(camera) {
    const { uGain } = this.pic.u;
    const { uAir } = this.shared.sky;
    const air = uAir.value.clone();
    this.isPhoto = this.stale = true;
    uGain.value = Math.min(MOST_GAIN, this.daylight.level ** -0.8);
    uAir.value.set(...CLEAR_AIR);
    this.frame(camera, 0);
    uGain.value = 1;
    uAir.value.copy(air);
    this.isPhoto = false;
    this.stale = true;
  }

  draw(camera, eye) {
    const { renderer: r, pic, scene } = this;
    r.info.reset();
    const mask = camera.layers.mask;
    camera.layers.set(0);
    scene.updateMatrixWorld();
    this.land.beforeDraw?.(this, camera, eye);
    this.shadows.draw(r, scene);
    this.land.focus?.(eye);
    r.setRenderTarget(pic.main);
    r.render(scene, camera);
    pic.pass(pic.mCopy, pic.comp);
    if (this.water.mesh.visible) this.drawWater(camera, eye);
    camera.layers.mask = mask;
    r.autoClear = false;
    for (const fn of this.above) fn(r, camera);
    if (!this.isPhoto) this.falling.draw(r, camera, pic);
    r.autoClear = true;
    pic.finish();
  }

  drawWater(camera, eye) {
    const { water, pic, renderer: r, scene } = this;
    if (this.stale || (this.glimpse.isSeen && this.isTurnOfMirror(camera, eye))) {
      this.stale = false;
      this.reflect(camera, eye, water, r, scene, pic);
    }
    water.U.tScene.value = pic.main.texture;
    water.U.tDepth.value = pic.main.depthTexture;
    water.U.tRefl.value = pic.refl.texture;
    camera.layers.set(2);
    r.autoClear = false;
    r.setRenderTarget(pic.comp);
    const wasSeen = this.glimpse.isSeen;
    this.glimpse.watch(() => r.render(scene, camera));
    this.stale ||= this.glimpse.isSeen && !wasSeen;
  }

  /** What the water mirrors is drawn in the pictures between two shadow maps of the distance (sun.js). */
  isTurnOfMirror(camera, eye) {
    const isStill = this.mirrored.equals(camera.matrixWorld);
    this.mirrored.copy(camera.matrixWorld);
    return this.turn % (isStill || eye.y > 70 ? 4 : 2) === 0;
  }

  /** Totals include shadow, reflection and post-processing passes. */
  info() {
    const { render, memory } = this.renderer.info;
    return {
      calls: render.calls,
      triangles: render.triangles,
      scale: this.scale,
      fps: this.pace.fps,
      gpuMs: this.pace.card,
      memory: { ...memory },
    };
  }

  /** Trees between the eye and these points are left out: { x, y, z, wide }[], the point and how much around it. */
  reveal(points) {
    this.plants?.reveal(points);
  }

  clear() {
    this.plants?.dispose();
    this.fire?.dispose();
    this.fire = null;
    this.light?.dispose();
    this.land?.dispose();
    this.water?.dispose();
    this.renderer.renderLists.dispose();
    this.world = this.plants = this.light = this.land = this.water = null;
  }

  freeLayers() {
    this.layers?.col.dispose();
    this.layers?.nor.dispose();
    this.layers = null;
  }

  /** Free map and shared resources. Externally attached objects remain host-owned. */
  dispose() {
    this.clear();
    this.freeLayers();
    this.data?.dispose();
    if (this.rip) freeTexture(this.rip);
    this.skyLight.dispose();
    this.falling.dispose();
    this.sky.geometry.dispose();
    this.sky.material.dispose();
    freeTexture(this.skyTex);
    this.pic.dispose();
    this.pace.dispose();
    this.glimpse.dispose();
    this.shadows.dispose();
    this.sun.lights.forEach((l) => l.dispose());
    this.before.clear();
    this.above.clear();
    this.renderer.dispose();
    if (primary === this) primary = null;
  }
}
