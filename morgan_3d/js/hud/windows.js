import { escaped, joined, signed } from '../game/text.js';
import { buttons, element, icon } from './dom.js';

const row = (name, value) => `<tr><td>${name}</td><td>${value}</td></tr>`;
/** The arrow keys go from one answer to another. */
const STEPS = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 };
const face = (address) =>
  address ? `<div class="portrait"><i style="background-image: url('${address}')"></i></div>` : '';

/** The windows of the game that ask or tell something: a page of parchment in the middle. */
export class Windows {
  #words;
  #on;

  /**
   * @param {object} words
   * @param {{ choose: (n: number) => void, promote: (leader: number, branch: number) => void, close: () => void,
   *   face: (portrait: string) => string, emblem: (n: number) => string }} on
   */
  constructor(words, on) {
    this.#words = words;
    this.#on = on;
    this.element = element(
      '<div class="window" role="dialog" hidden><div class="at centre"><div class="sheet"></div></div></div>',
    );
    this.sheet = this.element.querySelector('.sheet');
    buttons(this.element, (act, button) => this.#press(act, button));
    this.element.addEventListener('click', (event) => {
      if (this.canClose && !event.target.closest('button')) on.close();
    });
  }

  get isOpen() {
    return !this.element.hidden;
  }

  #press(act, button) {
    const n = +button.dataset.n;
    if (act === 'choose') this.#on.choose(n);
    else if (act === 'promote') this.#on.promote(this.leader, n);
    else this.#on.close();
  }

  hide() {
    this.element.hidden = true;
  }

  /** @param {object} window what the game tells; kinds: choice, info, reward, promotion */
  show(window) {
    this.canClose = window.kind === 'info' || window.kind === 'reward';
    this.kind = window.kind;
    this.leader = window.leader_id;
    this.sheet.className = `sheet ${window.kind}`;
    this.sheet.innerHTML = this[`_${window.kind}`](window);
    this.element.hidden = false;
    this.sheet.querySelector('button')?.focus({ preventScroll: true });
  }

  /**
   * The keys 1, 2, … give an answer; the arrows go from one to the next, Enter gives the one they are on; Escape
   * closes what can be closed and gives the last answer of a question, which is always the way back.
   */
  key(name) {
    const answers = [...this.sheet.querySelectorAll('button')];
    const at = answers.indexOf(document.activeElement);
    if (this.canClose && ['Escape', 'Enter', ' '].includes(name)) this.#on.close();
    else if (/^[1-9]$/.test(name)) answers[+name - 1]?.click();
    else if (name in STEPS) answers[(at + STEPS[name] + answers.length) % answers.length].focus();
    else if (name === 'Enter' || name === ' ') answers[Math.max(at, 0)].click();
    else if (name === 'Escape' && this.kind === 'choice') answers.at(-1).click();
    else return false;
    return true;
  }

  _choice({ title, answers }) {
    const list = answers.map((answer, i) => `<button data-act="choose" data-n="${i}">${escaped(answer)}</button>`);
    return `<h2>${escaped(title)}</h2><div class="answers">${list.join('')}</div>`;
  }

  _reward({ name, finder, gold, xp, item }) {
    const words = this.#words;
    const rows = [row(words.experience, signed(xp))];
    if (gold) rows.unshift(row(words.gold, signed(gold)));
    if (item) rows.push(row(words.found, escaped(item)));
    return `<h2>${words.reward}</h2><p class="under">${escaped(name ?? finder ?? '')}</p><table>${rows.join('')}</table>
      ${this.#closing()}`;
  }

  _promotion({ name, classes }) {
    const words = this.#words;
    const list = classes.map(
      (title, i) => `<button data-act="promote" data-n="${i}">${icon('rise')}${escaped(title)}</button>`,
    );
    return `<h2>${escaped(words.promotion(name))}</h2><p class="under">${words.chooseClass}</p>
      <div class="answers">${list.join('')}</div>`;
  }

  _info({ lines, values: v }) {
    const words = this.#words;
    const plus = (value, more) => value + (more ? ` <small>(${signed(more)} ${words.equipment})</small>` : '');
    const rows = [
      row(words.attack, plus(v.ap, v.equip_ap_bonus)),
      row(words.defense, plus(v.vp, v.equip_vp_bonus)),
      row(words.movement, v.bw),
      row(words.life, v.le),
      ...(v.max_mp ? [row(words.magic, `${v.mp} / ${v.max_mp}`)] : []),
      row(words.commands, `${words.attack} ${signed(v.a_plus)}, ${words.defense} ${signed(v.v_plus)}`),
      row(words.men, v.soldiers),
      row(words.rank, v.rank),
      row(words.experience, v.xp_threshold ? `${v.xp} / ${v.xp_threshold}` : v.xp),
      row(words.equipment, (v.equip_names ?? []).map(escaped).join('<br>')),
    ];
    return `${face(this.#on.face(v.portrait))}<div class="about"><h2>${escaped(v.name)}</h2>
      <p class="under">${escaped(v.title)}</p><p>${escaped(joined(lines))}</p></div><table>${rows.join('')}</table>
      ${this.#closing()}`;
  }

  #closing() {
    return `<button class="closing" data-act="close">${this.#words.close}</button>`;
  }
}
