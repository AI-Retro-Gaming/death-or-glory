import { escaped, signed, summed } from '../game/text.js';
import { Memory, element, icon } from './dom.js';

/** Short texts that come and go: calls in the middle, a tip at the pointer, the prospects of a fight. */
export class Notes {
  #memory = new Memory();
  #words;
  #timer = 0;
  #scale = 1;
  #size = [1600, 900];

  constructor(words) {
    this.#words = words;
    this.element = element(`<div class="notes"><div class="at centre">
      <div class="call" aria-live="polite"></div><div class="duel plate" hidden></div></div><div class="tip plate" hidden></div></div>`);
    this.call_ = this.element.querySelector('.call');
    this.duel_ = this.element.querySelector('.duel');
    this.tip_ = this.element.querySelector('.tip');
  }

  size(width, height, scale) {
    this.#size = [width, height];
    this.#scale = scale;
  }

  call(text, below = '') {
    this.call_.innerHTML = `${escaped(text)}<small>${escaped(below)}</small>`;
    this.call_.classList.add('on');
    clearTimeout(this.#timer);
    this.#timer = setTimeout(() => this.call_.classList.remove('on'), 1700);
  }

  /** @param {{ x: number, y: number, name: string, value?: string, refusal?: string, lines: string[] } | null} tip */
  tip(tip) {
    const box = this.tip_;
    box.hidden = !tip;
    if (!tip) return;
    const { x, y, name, value = '', refusal, lines } = tip;
    if (this.#memory.isNew('tip', name, value, refusal, lines)) {
      const right = refusal ? `<i class="no">${escaped(refusal)}</i>` : `<i>${escaped(value)}</i>`;
      const below = lines.map((line) => `<span>${escaped(line)}</span>`).join('');
      box.innerHTML = `<div><b>${escaped(name)}</b>${right}</div><div class="more">${below}</div>`;
    }
    const s = this.#scale;
    const [width, height] = this.#size;
    const wide = 246 * s;
    const left = x + 50 * s + wide > width - 12 ? x - 50 * s - wide : x + 50 * s;
    const top = Math.max(12, Math.min(y - 88 * s, height - 234 * s));
    box.style.transform = `translate(${Math.round(left)}px, ${Math.round(top)}px) scale(${s})`;
  }

  /** Attack against defense, each { name, value, bonus, ground }. */
  duel(attack, defense) {
    this.duel_.hidden = !attack;
    if (!attack || !this.#memory.isNew('duel', attack, defense)) return;
    const { attack: strikes, defense: guards, ground: land } = this.#words;
    const side = ({ name, value, bonus, ground }, word, look) => {
      const terrain = ground ? `, ${land} ${signed(ground)}` : '';
      return `<div class="${look}"><b>${escaped(name)}</b>${word} <i>${value + bonus}</i>
        <em>${summed(value, bonus)}${terrain}</em></div>`;
    };
    this.duel_.innerHTML = `${side(attack, strikes, '')}<div class="versus">${icon('fight')}</div>${side(defense, guards, 'right')}`;
  }
}
