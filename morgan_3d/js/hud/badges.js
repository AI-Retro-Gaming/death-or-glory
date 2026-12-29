import { DYES, badge, smallBadge } from './badge.js';
import { element } from './dom.js';
import { Places } from './places.js';

/** Below so many points for a cell only the small badge is shown; it changes back a little later. */
const SMALL = 29;
const SMALL_AGAIN = 33;
/** From so many points on leaders have their name. */
const NAMED = 38;

/**
 * @typedef {object} Spot a figure that has a badge
 * @property {number} id
 * @property {number} x over its head, in points of the picture
 * @property {number} y
 * @property {number} feet height of its feet in the picture
 * @property {number} cell points a cell covers here
 * @property {object} look what badge.js needs
 * @property {boolean} isHot the pointer is on it
 * @property {boolean} isTarget somebody may strike it now: nothing covers it
 * @property {number} faint 0 … 1, how far it steps back
 */

/** The badges over the figures. Each is a small layer: the browser moves it without drawing it anew. */
export class Badges {
  #badges = new Map();
  #scale = 1;

  /** @param {{ point: (id: number | null) => void, press: (id: number, button: number) => void }} on */
  constructor(on) {
    this.element = element(`<div class="badges">${DYES}<div class="ties"></div><div class="figures"></div></div>`);
    [, this.ties, this.figures] = this.element.children;
    const id = (event) => +(event.target.closest('.badge')?.dataset.id ?? NaN);
    const known = (event) => (Number.isNaN(id(event)) ? null : id(event));
    this.figures.addEventListener('pointerover', (event) => on.point(known(event)));
    this.figures.addEventListener('pointerout', () => on.point(null));
    for (const type of ['click', 'contextmenu']) {
      this.figures.addEventListener(type, (event) => {
        event.preventDefault();
        if (known(event) !== null) on.press(known(event), event.button);
      });
    }
  }

  size(scale) {
    this.#scale = scale;
  }

  /** @param {Spot[]} spots @param {number} dt seconds since the last picture */
  show(spots, dt) {
    const places = new Places();
    const lines = [];
    const first = (s) => (s.look.isChosen ? 4 : 0) + (s.isHot ? 2 : 0) + (s.look.leads ? 1 : 0);
    const order = [...spots].sort((a, b) => first(b) - first(a) || a.id - b.id);
    for (const { isTarget, x, y, cell, feet } of order) {
      const wide = cell * 0.42 * this.#scale;
      if (isTarget) places.keep(x - wide, y, x + wide, feet);
    }
    for (const spot of order) this.#place(this.#badge(spot), spot, places, lines, dt);
    this.#forget(new Set(spots.map((s) => s.id)));
    this.#tie(lines);
    const front = order.filter((s) => s.look.isChosen || s.isHot).reverse();
    front.forEach((s) => this.#toFront(this.#badges.get(s.id).box));
  }

  #badge({ id }) {
    let made = this.#badges.get(id);
    if (!made) {
      const box = element('<div class="badge"><svg viewBox="-70 -70 140 110"></svg></div>');
      box.dataset.id = id;
      this.figures.append(box);
      made = { box, svg: box.firstElementChild, drawn: 0, last: 0, dx: 0, dy: 0, place: 0, isSmall: false, seen: {} };
      this.#badges.set(id, made);
    }
    return made;
  }

  #place(made, spot, places, lines, dt) {
    const { x, y, cell, look, faint, isHot } = spot;
    const isSmall = cell < (made.isSmall ? SMALL_AGAIN : SMALL);
    const name = look.leads && (cell >= NAMED || isHot) ? look.name : '';
    made.isSmall = isSmall;
    this.#paint(made, isSmall, { ...look, name });
    const grown = Math.min(1.12, Math.max(0.8, cell / 78)) * (look.isChosen ? 1.08 : 1);
    const zoom = this.#scale * (isSmall ? 1 : grown);
    const up = isSmall ? 0 : look.leads ? 17 : 37;
    const above = isSmall ? 8 : look.leads ? (name ? 66 : 36) : 19;
    const size = { side: (isSmall ? 8 : 29) * zoom, above: above * zoom, below: (isSmall ? 8 : up + 2) * zoom };
    const { place, dx, dy } = places.find(x, y - up * zoom, size, zoom, made.place, isSmall);
    const follow = dt ? 1 - Math.exp(-dt * 16) : 1;
    made.place = place;
    made.dx += (dx - made.dx) * follow;
    made.dy += (dy - made.dy) * follow;
    const [left, top] = [x + made.dx, y - up * zoom + made.dy];
    if (Math.hypot(made.dx, made.dy) > 14 * zoom) lines.push([left, top + up * zoom * 0.8, x, y + 8 * zoom]);
    this.#put(made, left, top, zoom, 1 - faint);
  }

  #paint(made, isSmall, look) {
    const seen = JSON.stringify([isSmall, look]);
    if (made.seen.look === seen) return;
    made.seen.look = seen;
    made.svg.innerHTML = isSmall ? smallBadge(look) : badge(look);
    made.box.classList.toggle('chosen', look.isChosen);
    made.box.setAttribute('aria-label', `${look.name} ${look.men}`);
  }

  /** It is drawn anew only when its size has settled, and stretched until then. */
  #put(made, x, y, zoom, opacity) {
    const { box, seen } = made;
    if (made.drawn !== zoom && (zoom === made.last || Math.abs(zoom / made.drawn - 1) > 0.1)) {
      made.drawn = zoom;
      box.style.setProperty('--zoom', zoom);
    }
    made.last = zoom;
    const dots = devicePixelRatio || 1;
    const whole = (v) => Math.round(v * dots) / dots;
    const at = `translate(${whole(x)}px, ${whole(y)}px) scale(${(zoom / made.drawn).toFixed(4)})`;
    if (seen.at !== at) box.style.transform = seen.at = at;
    if (seen.opacity !== opacity) box.style.opacity = seen.opacity = opacity;
  }

  #forget(ids) {
    for (const [id, { box }] of this.#badges) {
      if (ids.has(id)) continue;
      box.remove();
      this.#badges.delete(id);
    }
  }

  /** Lines from badges that had to step aside to their figures. */
  #tie(lines) {
    while (this.ties.childElementCount < lines.length) this.ties.append(document.createElement('i'));
    [...this.ties.children].forEach((tie, i) => {
      tie.hidden = !lines[i];
      if (!lines[i]) return;
      const [x, y, toX, toY] = lines[i];
      const turn = Math.atan2(toY - y, toX - x);
      const long = Math.hypot(toX - x, toY - y) / 60;
      const half = 1.7 * this.#scale;
      tie.style.transform = `translate(${x.toFixed(1)}px, ${(y - half).toFixed(1)}px) rotate(${turn.toFixed(3)}rad) scaleX(${long.toFixed(3)})`;
    });
  }

  #toFront(box) {
    if (box !== this.figures.lastElementChild) this.figures.append(box);
  }

  /** Men lost (or healed, below 0) rise as a number from a place in the picture. */
  hurt(x, y, number) {
    const sign = number < 0 ? '+' : '−';
    const label = element(`<div class="hurt ${number < 0 ? 'good' : ''}">${sign}${Math.abs(number)}</div>`);
    label.style.setProperty('--x', `${x}px`);
    label.style.setProperty('--y', `${y}px`);
    this.element.append(label);
    label.addEventListener('animationend', () => label.remove());
  }
}
