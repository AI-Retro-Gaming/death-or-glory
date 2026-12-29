import { CLOSED, isLeader } from '../game/field.js';
import { escaped, points, signed } from '../game/text.js';
import { Memory, buttons, element, icon } from './dom.js';

const ICONS = { spells: 'spell', rest_all: 'rest' };
const WAYS = ['foot', 'mounted', 'hover', 'flier', 'aquatic'];
const MANY = 5;

const row = (name, value) => `<div><dt>${name}</dt><dd>${value}</dd></div>`;
const cost = (words, [price]) => (price >= CLOSED ? words.closed : points(price));

/** The lower edge: portrait, what is known of a figure or a piece of ground, and the orders. */
export class Manuscript {
  #memory = new Memory();
  #words;
  #pictures;

  /**
   * @param {object} words
   * @param {{ figure: (figure: object) => string, ground: (cell: number[]) => Promise<string> }} pictures addresses
   * @param {{ order: (id: string) => void, ground: () => void }} on
   */
  constructor(words, pictures, on) {
    this.#words = words;
    this.#pictures = pictures;
    this.element = element(`<div class="at bottom-left">
      <div class="face"><i></i></div><div class="who"></div><div class="orders"></div><div class="land"></div></div>`);
    [this.face, this.who, this.orders, this.land] = this.element.children;
    buttons(this.orders, on.order);
    buttons(this.who, on.ground);
  }

  /** Nothing is chosen: the name of the mission and what one can do. */
  showNothing({ title, hint }) {
    this.#side(false);
    this.#picture(null);
    if (this.#memory.isNew('who', title)) this.who.innerHTML = `<h2>${escaped(title)}</h2>`;
    this.showOrders([], null, hint);
  }

  showFigure(figure, field) {
    const words = this.#words;
    this.#side(false);
    this.#picture(this.#pictures.figure(figure));
    const { name, title, le, max_le, ap, vp, bonus, bw, mp, max_mp, in_command: isLed } = figure;
    const leader = field.leader(figure);
    const land = field.terrain(figure.x, figure.y);
    const [, cover] = field.ground(figure, figure.x, figure.y);
    if (!this.#memory.isNew('who', figure, land.name, cover, leader?.name)) return;
    const led = leader ? words.ledBy(leader.name) + (isLed ? '' : `, ${words.outOfReach}`) : words.nobody;
    const plus = (value, more) => value + (more ? `<u>${signed(more)}</u>` : '');
    this.who.innerHTML = `<h2>${escaped(name)}</h2><p>${escaped(isLeader(figure) ? title || words.leader : led)}</p><dl>
      ${row(words.attack, plus(ap, bonus[0]))}${row(words.defense, plus(vp, bonus[1]))}
      ${row(words.movement, bw)}${row(isLeader(figure) ? words.life : words.men, `${le}<small>/${max_le}</small>`)}
      ${max_mp ? row(words.magic, `${mp}<small>/${max_mp}</small>`) : '<div></div>'}
      <div><button data-act="ground"><dt>${escaped(land.name)}</dt><dd>${signed(cover)}</dd></button></div></dl>`;
  }

  /** @param {{ id: string, off: string }[]} orders `on`: the one that is being carried out; `hint` when there are none */
  showOrders(orders, on, hint) {
    if (!this.#memory.isNew('orders', orders, on, hint)) return;
    const { orders: names, reasons } = this.#words;
    this.orders.dataset.hint = hint ?? '';
    this.orders.classList.toggle('many', orders.length > MANY);
    this.orders.innerHTML = orders
      .map(({ id, off }, i) => {
        const title = off ? reasons[off] : `${names[id]} (${i + 1})`;
        const state = `${id === on ? 'class="on"' : ''} ${off ? 'disabled' : ''}`;
        return `<button data-act="${id}" ${state} title="${title}">${icon(ICONS[id] ?? id)}<span>${names[id]}</span></button>`;
      })
      .join('');
  }

  /**
   * A piece of ground.
   * @param {number[]} cell
   * @param {object} field
   * @param {object | null} figure who might go there
   * @param {string} note what else there is to say
   */
  showGround(cell, field, figure, note) {
    const words = this.#words;
    const land = field.terrain(...cell);
    this.#side(true);
    this.#groundPicture(cell);
    if (!this.#memory.isNew('land', cell, land, figure?.id, note)) return;
    this.#memory.isNew('who', cell);
    const mine = land[field.moveClass(figure)];
    this.who.innerHTML = `<h2>${escaped(land.name)}</h2><p>${words[field.moveClass(figure)]}</p><dl class="big">
      ${row(words.defense, signed(mine[1]))}${row(words.movement, cost(words, mine))}</dl>`;
    const cells = (value, look) =>
      WAYS.map((way) => `<td class="${look(land[way])}">${value(land[way])}</td>`).join('');
    const closed = ([price]) => (price >= CLOSED ? 'closed' : '');
    const bonus = ([price, more]) => (price >= CLOSED ? 'closed' : more > 0 ? 'up' : more < 0 ? 'down' : '');
    this.land.innerHTML = `<table><tr><th></th>${WAYS.map((way) => `<th>${words[way]}</th>`).join('')}</tr>
      <tr><td>${words.movement}</td>${cells((way) => cost(words, way), closed)}</tr>
      <tr><td>${words.defense}</td>${cells((way) => (way[0] >= CLOSED ? '–' : signed(way[1])), bonus)}</tr></table>
      <p>${escaped(note)}</p>`;
  }

  #side(isGround) {
    this.orders.hidden = isGround;
    this.land.hidden = !isGround;
  }

  #picture(address) {
    if (!this.#memory.isNew('picture', address)) return;
    this.face.hidden = !address;
    if (address) this.face.firstElementChild.style.backgroundImage = `url("${address}")`;
  }

  async #groundPicture(cell) {
    const wanted = String(cell);
    if (this.wanted === wanted) return;
    this.wanted = wanted;
    const address = await this.#pictures.ground(cell);
    if (this.wanted === wanted && !this.land.hidden) this.#picture(address);
    if (this.wanted === wanted) this.wanted = null;
  }
}
