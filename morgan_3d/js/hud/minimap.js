import { CELL } from '../figures/posts.js';
import { FLAT } from './badge.js';
import { element } from './dom.js';

const [WIDE, HIGH] = [260, 116];
/** Points of the small map for a metre, if the whole battlefield does not fit in. */
const SCALE = 2.15;
const between = (v, low, high) => Math.max(low, Math.min(high, v));

/** The battlefield from above: figures and the part that is in view. A click takes the camera there. */
export class MiniMap {
  #part = { x: 0, z: 0, wide: 1, high: 1 };
  #picture = null;
  #fog = null;
  #size = [0, 0];
  #shown = '';

  /** @param {(x: number, z: number) => void} look wants to see this place, in metres */
  constructor(name, look) {
    this.element = element(`<div class="minimap" role="img" aria-label="${name}"><canvas></canvas></div>`);
    this.canvas = this.element.firstElementChild;
    this.element.addEventListener('pointerdown', (event) => {
      this.element.setPointerCapture(event.pointerId);
      look(...this.#place(event));
    });
    this.element.addEventListener('pointermove', (event) => event.buttons & 1 && look(...this.#place(event)));
  }

  /** A new battlefield: its size in metres and its picture from above. */
  open(width, height, picture) {
    this.#size = [width, height];
    this.#picture = picture;
    this.#shown = '';
  }

  /** Unexplored cells stay dark: how many there are each way, and which of them. */
  cover([w, h], isFogged) {
    const fog = Object.assign(document.createElement('canvas'), { width: w, height: h });
    const pen = fog.getContext('2d');
    pen.fillStyle = '#0b0d12';
    for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) if (isFogged(x, y)) pen.fillRect(x, y, 1, 1);
    this.#fog = fog;
    this.#shown = '';
  }

  #place({ clientX, clientY }) {
    const box = this.canvas.getBoundingClientRect();
    const { x, z, wide, high } = this.#part;
    return [x + ((clientX - box.left) / box.width) * wide, z + ((clientY - box.top) / box.height) * high];
  }

  /**
   * @param {{ x: number, z: number, side: string, leads: boolean, isChosen: boolean }[]} figures
   * @param {{ x: number, z: number, corners: number[][] }} view middle and corners of what is in the picture
   * @param {number} scale of the display
   */
  show(figures, view, scale) {
    const round = (v) => +v.toFixed(1);
    const seen = JSON.stringify([figures, view, scale], (_, v) => (typeof v === 'number' ? round(v) : v));
    if (seen === this.#shown || !this.#picture) return;
    this.#shown = seen;
    const pen = this.#sheet(view, scale);
    pen.drawImage(this.#picture, 0, 0, ...this.#size);
    if (this.#fog) pen.drawImage(this.#fog, 0, 0, this.#fog.width * CELL, this.#fog.height * CELL);
    this.#outline(pen, view.corners);
    for (const figure of [...figures].sort((a, b) => a.isChosen - b.isChosen || a.leads - b.leads))
      this.#dot(pen, figure);
  }

  /** The part of the battlefield around the view, or all of it when it is small. */
  #sheet({ x, z }, scale) {
    const dots = Math.min(2, devicePixelRatio) * scale;
    const [width, height] = [Math.round(WIDE * dots), Math.round(HIGH * dots)];
    const { canvas } = this;
    if (canvas.width !== width || canvas.height !== height) Object.assign(canvas, { width, height });
    const [w, h] = this.#size;
    const zoom = Math.max(SCALE, Math.min(WIDE / w, HIGH / h));
    const [wide, high] = [WIDE / zoom, HIGH / zoom];
    const start = (middle, part, all) => (part >= all ? (all - part) / 2 : between(middle - part / 2, 0, all - part));
    this.#part = { x: start(x, wide, w), z: start(z, high, h), wide, high };
    const pen = canvas.getContext('2d');
    pen.setTransform(1, 0, 0, 1, 0, 0);
    pen.fillStyle = '#1b160f';
    pen.fillRect(0, 0, width, height);
    pen.setTransform(
      width / wide,
      0,
      0,
      height / high,
      (-this.#part.x * width) / wide,
      (-this.#part.z * height) / high,
    );
    return pen;
  }

  #outline(pen, corners) {
    pen.beginPath();
    corners.forEach(([x, z], i) => (i ? pen.lineTo(x, z) : pen.moveTo(x, z)));
    pen.closePath();
    for (const [colour, wide] of [['#000a', 1.7], ['#fff0ce', 0.75]]) Object.assign(pen, { strokeStyle: colour, lineWidth: wide }).stroke(); // prettier-ignore
  }

  #dot(pen, { x, z, side, leads, isChosen }) {
    const size = leads ? 2.1 : 1.45;
    pen.beginPath();
    if (leads)
      [[0, -1.2], [1.1, 0], [0, 1.2], [-1.1, 0]].forEach(([a, b]) => pen.lineTo(x + a * size, z + b * size)); // prettier-ignore
    else pen.arc(x, z, size, 0, 7);
    pen.closePath();
    Object.assign(pen, {
      fillStyle: FLAT[side],
      strokeStyle: isChosen ? '#fff' : '#15120c',
      lineWidth: isChosen ? 1.1 : 0.6,
    });
    pen.fill();
    pen.stroke();
  }
}
