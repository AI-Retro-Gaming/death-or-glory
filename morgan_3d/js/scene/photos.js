import * as THREE from 'three';
import { CELL, middle } from '../figures/posts.js';

const { degToRad } = THREE.MathUtils;
/** Through a long lens the land looks flat, and there is no haze before it. */
const LONG_LENS = 7;
const POINTS_PER_METRE = 4;
const CELL_VIEW = { lens: 26, distance: 13.5, tilt: 40 };
const CELL_SIZE = 320;

/** Pictures of the land without figures and marks: the whole battlefield for the small map, a cell for the manuscript. */
export class Photos {
  #take;
  #canvas;
  #floor;
  #cells = new Map();

  /**
   * @param {HTMLCanvasElement} canvas the picture is drawn on
   * @param {(camera: THREE.Camera) => void} take draws one picture of the bare land
   * @param {(x: number, z: number) => number} floor
   */
  constructor(canvas, take, floor) {
    this.#canvas = canvas;
    this.#take = take;
    this.#floor = floor;
  }

  /** The land has changed. */
  forget() {
    this.#cells.clear();
  }

  /** The battlefield from above, as a canvas. */
  field([wide, deep]) {
    const { width, height } = this.#canvas;
    const share = width / height;
    const seen = Math.max(deep, wide / share);
    const camera = this.#camera(LONG_LENS, share, seen / 2 / Math.tan(degToRad(LONG_LENS / 2)) + 400);
    camera.position.set(wide / 2, camera.far - 400, deep / 2);
    camera.up.set(0, 0, -1);
    camera.lookAt(wide / 2, 0, deep / 2);
    const dots = height / seen;
    const part = [width / 2 - (wide / 2) * dots, height / 2 - (deep / 2) * dots, wide * dots, deep * dots];
    return this.#shoot(camera, part, [wide * POINTS_PER_METRE, deep * POINTS_PER_METRE]);
  }

  /** The address of a picture of one cell. */
  cell([x, y]) {
    const key = `${x},${y}`;
    if (!this.#cells.has(key)) {
      const { width, height } = this.#canvas;
      const { lens, distance, tilt } = CELL_VIEW;
      const camera = this.#camera(lens, width / height, 900);
      const [cx, cz] = [middle(x), middle(y)];
      const ground = this.#floor(cx, cz);
      const [up, back] = [Math.sin(degToRad(tilt)) * distance, Math.cos(degToRad(tilt)) * distance];
      camera.position.set(cx - back * 0.38, ground + up, cz + back * 0.92);
      camera.lookAt(cx, ground + CELL * 0.18, cz);
      const part = [(width - height) / 2, 0, height, height];
      this.#cells.set(key, this.#shoot(camera, part, [CELL_SIZE, CELL_SIZE]).toDataURL('image/webp', 0.86));
    }
    return this.#cells.get(key);
  }

  #camera(lens, share, far) {
    return new THREE.PerspectiveCamera(lens, share, 0.5, far);
  }

  #shoot(camera, part, [width, height]) {
    camera.updateProjectionMatrix();
    camera.updateMatrixWorld();
    this.#take(camera);
    const sheet = Object.assign(document.createElement('canvas'), {
      width: Math.round(width),
      height: Math.round(height),
    });
    const pen = sheet.getContext('2d');
    pen.imageSmoothingQuality = 'high';
    pen.drawImage(this.#canvas, ...part, 0, 0, sheet.width, sheet.height);
    return sheet;
  }
}
