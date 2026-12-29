import { escaped, signed } from '../game/text.js';
import { element } from './dom.js';

/**
 * The frame of the battle screen, as in the original: above the two who lead with how many are left on both sides, below
 * the ground they stand on and what they fight with.
 */
export class Battle {
  #words;
  #on;
  #shown = [];

  /** @param {{ skip: () => void, face: (portrait: string) => string, figure: (figure: object) => string }} on */
  constructor(words, on) {
    this.#words = words;
    this.#on = on;
    const above = (side) =>
      `<div class="portrait ${side}"><i></i></div><div class="name ${side}"><h2></h2><p></p><b></b></div>`;
    this.element = element(`<div class="battle" hidden>
      <div class="at top-middle"><div class="scroll"></div>${above('left')}${above('right')}<i class="seal"></i></div>
      <div class="at bottom-middle"><dl class="left"></dl><dl class="right"></dl></div></div>`);
    this.element.addEventListener('click', () => on.skip());
  }

  /**
   * @param {object} left a side: { figure, leader, portrait, ground: { name, bonus }, attack, defense: [own, more] }
   * @param {object} right
   * @param {number[]} strengths
   */
  show(left, right, strengths) {
    this.element.hidden = false;
    this.#shown = [];
    this.#fill('left', left);
    this.#fill('right', right);
    this.count(strengths);
  }

  hide() {
    this.element.hidden = true;
  }

  /** How many are left. */
  count(strengths) {
    this.element.querySelectorAll('b').forEach((number, side) => {
      if (this.#shown[side] === strengths[side]) return;
      const isFirst = this.#shown[side] === undefined;
      this.#shown[side] = strengths[side];
      number.textContent = strengths[side];
      if (!isFirst) number.animate([{ transform: 'scale(1.5)' }, {}], { duration: 380, easing: 'ease-out' });
    });
  }

  #fill(side, { figure, leader, portrait, ground, attack, defense }) {
    const words = this.#words;
    const find = (what) => this.element.querySelector(`${what}.${side}`);
    const picture = portrait ? this.#on.face(portrait) : this.#on.figure(figure);
    find('.portrait').firstElementChild.style.backgroundImage = `url("${picture}")`;
    const [name, more] = find('.name').children;
    name.textContent = figure.name;
    name.classList.toggle('long', figure.name.length > 14);
    more.textContent = leader ? (portrait ? words.ledBy(leader.name) : words.outOfReach) : figure.title;
    const row = (what, value, bonus) =>
      `<div><dt>${escaped(what)}</dt><dd>${value}${bonus ? `<small>${signed(bonus)}</small>` : ''}</dd></div>`;
    find('dl').innerHTML =
      row(ground.name, signed(ground.bonus)) + row(words.attack, ...attack) + row(words.defense, ...defense);
  }
}
