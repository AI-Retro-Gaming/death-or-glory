import * as THREE from 'three';
import { SCREEN } from '../scenery/picture.js';
import { fragment } from './boardshader.js';

/** What a cell can be, and the marks at its corners (the same numbers as in boardshader.js). */
const CELLS = { area: 1, held: 2, shut: 4, command: 8, house: 16, high: 32, spell: 64 };
const MARKS = { chosen: 1, goal: 2, hover: 4, target: 8, active: 16 };
const [START, END] = [16, 32];
const [NORTH, EAST, SOUTH, WEST] = [1, 2, 3, 4];
/** Bit of a direction in the second number of a cell. */
const BIT = [0, 1, 2, 4, 8];
const COLOURS = { uFill: 0x326db1, uEdge: 0xd8eefc, uLine: 0xc9e7ff, uWay: 0xffe197, uSpell: 0xffb060 };
/** Heights are known every half metre. */
const FINE = 2;
/** The height given to solid rock: nothing is drawn on it, as if it were far below. */
const NOWHERE = -1000;

const towards = ([x, y], [toX, toY]) => (toY < y ? NORTH : toX > x ? EAST : toY > y ? SOUTH : WEST);

/** What is drawn on the ground of the battlefield: grid, where a figure can go, its way, command, spells and marks. */
export class Board {
  #cells;
  #texture;
  #heights;
  #pass;
  #size;
  #sites = [];
  #isEmpty = true;

  /**
   * @param {object} world
   * @param {import('../figures/posts.js').Posts} posts
   * @param {object} picture the passes of the scenery (stage.pic)
   */
  constructor(world, posts, picture) {
    const [w, h] = (this.#size = world.play.map((cells) => cells + 2));
    this.#cells = new Uint8Array(w * h * 4);
    this.#texture = new THREE.DataTexture(this.#cells, w, h, THREE.RGBAFormat);
    const span = [w * 4 * FINE + 1, h * 4 * FINE + 1];
    this.#heights = new THREE.DataTexture(
      new Uint16Array(span[0] * span[1]),
      ...span,
      THREE.RedFormat,
      THREE.HalfFloatType,
    );
    this.#heights.minFilter = this.#heights.magFilter = THREE.LinearFilter;
    const { uPI, uCW, uPx, uFilled } = picture.u;
    this.uniforms = {
      tDepth: { value: picture.main.depthTexture },
      tPicture: { value: picture.main.texture },
      tHeights: { value: this.#heights },
      tCells: { value: this.#texture },
      uPI,
      uCW,
      uPx,
      uFilled,
      uEye: { value: new THREE.Vector3() },
      uSpan: { value: new THREE.Vector2(...span) },
      uCells: { value: new THREE.Vector2(w, h) },
      uScale: { value: 1 },
      uArea: { value: 1 },
      uGrid: { value: 0 },
      uWater: { value: world.water.level },
      uTime: { value: 0 },
    };
    for (const [name, colour] of Object.entries(COLOURS)) {
      this.uniforms[name] = { value: new THREE.Color().setHex(colour, THREE.LinearSRGBColorSpace) };
    }
    this.#pass = new THREE.ShaderMaterial({
      vertexShader: SCREEN,
      fragmentShader: fragment,
      uniforms: this.uniforms,
      depthTest: false,
      depthWrite: false,
      toneMapped: false,
      transparent: true,
      blending: THREE.CustomBlending,
      blendSrc: THREE.OneFactor,
      blendDst: THREE.OneMinusSrcAlphaFactor,
      blendSrcAlpha: THREE.ZeroFactor,
      blendDstAlpha: THREE.OneFactor,
    });
    this.#scene.add(new THREE.Mesh(new THREE.PlaneGeometry(2, 2), this.#pass));
    this.#scene.children[0].frustumCulled = false;
    this.survey(posts);
  }

  #scene = new THREE.Scene();
  #camera = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1);

  /** Takes the heights men stand at; again when gates, bridges or water have changed. */
  survey(posts) {
    const { width, height, data } = this.#heights.image;
    const level = posts.waterLevel;
    for (let j = 0; j < height; j++) {
      for (let i = 0; i < width; i++) {
        const [x, z] = [i / FINE, j / FINE];
        const top = posts.isSolid(x, z) ? NOWHERE : Math.max(level, posts.top(x, z));
        data[j * width + i] = THREE.DataUtils.toHalfFloat(top);
      }
    }
    this.#heights.needsUpdate = true;
    this.uniforms.uWater.value = level;
    const [w, h] = this.#size;
    this.#sites = [];
    for (let y = 1; y < h - 1; y++) {
      for (let x = 1; x < w - 1; x++) {
        const site = posts.at(x, y);
        if (site) this.#sites.push([(y * w + x) * 4, site.h ? CELLS.high : CELLS.house]);
      }
    }
  }

  /** @param {object} plan what Player.describe says, with `chosen`, `active` cells and the `colour` of a spell */
  show({ chosen, active, hover, command, reach, way, targets, struck, colour }) {
    this.#cells.fill(0);
    for (const [i, kind] of this.#sites) this.#cells[i] = kind;
    reach?.stops.forEach((cell) => this.#be(cell, CELLS.area));
    reach?.held.forEach((cell) => this.#be(cell, CELLS.area | CELLS.held));
    reach?.shut.forEach((cell) => this.#be(cell, CELLS.shut));
    command.forEach((cell) => this.#be(cell, CELLS.command));
    struck.forEach((cell) => this.#be(cell, CELLS.spell));
    targets.forEach((figure) => this.#mark([figure.x, figure.y], MARKS.target));
    if (way) this.#draw(way);
    if (chosen) this.#mark(chosen, MARKS.chosen);
    if (active) this.#mark(active, MARKS.active);
    if (hover) this.#mark(hover, way ? MARKS.goal : MARKS.hover);
    if (colour) this.uniforms.uSpell.value.setRGB(...colour, THREE.LinearSRGBColorSpace);
    this.#texture.needsUpdate = true;
    this.#isEmpty = !(reach || way || chosen || active || hover || command.length || struck.length || targets.length);
  }

  /** @param {number} scale of the picture: points for one point of a window of 1600 x 900 */
  draw(renderer, eye, scale, dt) {
    const { uniforms } = this;
    if (this.#isEmpty && !uniforms.uGrid.value) return;
    uniforms.uEye.value.copy(eye);
    uniforms.uScale.value = scale;
    uniforms.uTime.value += dt;
    renderer.render(this.#scene, this.#camera);
  }

  set grid(on) {
    this.uniforms.uGrid.value = on ? 1 : 0;
  }

  #index([x, y]) {
    const [w, h] = this.#size;
    return x >= 0 && y >= 0 && x < w && y < h ? (y * w + x) * 4 : -4;
  }

  #be(cell, kind) {
    const i = this.#index(cell);
    if (i >= 0) this.#cells[i] |= kind;
  }

  #mark(cell, mark) {
    const i = this.#index(cell);
    if (i >= 0) this.#cells[i + 3] |= mark;
  }

  #draw(path) {
    path.forEach((cell, n) => {
      const [before, after] = [path[n - 1], path[n + 1]];
      const i = this.#index(cell);
      if (i < 0) return;
      let bits = (before ? BIT[towards(cell, before)] : START) | (after ? BIT[towards(cell, after)] : END);
      this.#cells[i + 1] |= bits;
      this.#cells[i + 2] = after ? towards(cell, after) : before ? towards(before, cell) : 0;
    });
  }

  dispose() {
    this.#texture.dispose();
    this.#heights.dispose();
    this.#pass.dispose();
    this.#scene.children[0].geometry.dispose();
  }
}
