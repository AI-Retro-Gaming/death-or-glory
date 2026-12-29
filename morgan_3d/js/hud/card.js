import { escaped } from '../game/text.js';
import { Memory, buttons, element, icon } from './dom.js';

const TACTICS = ['wait', 'move', 'attack'];
const NUMERALS = ['I', 'II', 'III', 'IV'];

/** What opens over the orders: tactics or spells. */
export class Card {
  #memory = new Memory();
  #words;

  /** @param {{ pick: (id: string) => void, strength: (n: number) => void }} on */
  constructor(words, on) {
    this.#words = words;
    this.element = element('<div class="at bottom-left"><div class="card plate" hidden></div></div>');
    this.box = this.element.firstElementChild;
    buttons(this.box, (act) => (act.startsWith('strength') ? on.strength(+act.slice(8)) : on.pick(act)));
  }

  hide() {
    this.box.hidden = true;
  }

  showTactics(chosen) {
    this.box.hidden = false;
    if (!this.#memory.isNew('card', 'tactics', chosen)) return;
    this.box.classList.remove('wide');
    this.box.innerHTML = this.#words.tactics
      .map(
        (name, i) =>
          `<button data-act="${i}" class="${i === chosen ? 'on' : ''}">${icon(TACTICS[i])}<span>${name}</span></button>`,
      )
      .join('');
  }

  /**
   * @param {object[]} spells what the caster can pay
   * @param {number} strength the strength the player wants
   * @param {(spell: object) => number} strengthOf the strength a spell can have
   */
  showSpells(spells, strength, strengthOf) {
    this.box.hidden = false;
    if (!this.#memory.isNew('card', spells, strength)) return;
    const most = Math.max(...spells.map((spell) => spell.max_st));
    const heads = Array.from({ length: most }, (_, i) => {
      const on = i + 1 === strength ? 'class="on"' : '';
      return `<button data-act="strength${i + 1}" ${on}>${NUMERALS[i] ?? i + 1}</button>`;
    });
    const list = spells.map((spell) => {
      const at = strengthOf(spell);
      const note = `${NUMERALS[at - 1] ?? at} · ${spell.mp_cost[at - 1]}`;
      return `<button data-act="${spell.spell_id}">${icon(spell.icon)}<span>${escaped(spell.name)}</span><small>${note}</small></button>`;
    });
    this.box.classList.add('wide');
    this.box.innerHTML = `<div class="heads"><i>${this.#words.strength}</i>${heads.join('')}<i>${this.#words.magicPoints}</i></div>${list.join('')}`;
  }
}
