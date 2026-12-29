import { escaped } from '../game/text.js';
import { Memory, buttons, element } from './dom.js';

/**
 * Talking to the language model that plays, and reading what it has learned for later games: a plate at the right edge
 * that stays open while the battle goes on.
 */
export class Parley {
  #memory = new Memory();
  #words;
  #on;
  #talk = { lines: [], lessons: [] };
  #thinks = false;
  #isLearned = false;
  /** So many answers have been there when the player last looked. */
  #seen = 0;

  /** @param {{ say: (text: string) => void, forget: (number: number) => void, seen: () => void }} on */
  constructor(words, on) {
    this.#words = words.parley;
    this.#on = on;
    const { talk, close, send, entry } = this.#words;
    this.element = element(`<div class="at top-right"><section class="parley plate" hidden>
      <header><button data-act="talk">${talk}</button><button data-act="lessons"></button>
      <button data-act="close" title="${close}" aria-label="${close}">×</button></header>
      <div class="said" aria-live="polite"></div><p class="state"></p>
      <form><input type="text" maxlength="1000" autocomplete="off" placeholder="${entry}" aria-label="${entry}">
      <button>${send}</button></form></section></div>`);
    this.plate = this.element.firstElementChild;
    this.said = this.element.querySelector('.said');
    this.entry = this.element.querySelector('input');
    buttons(this.element, (act, button) => this.#press(act, button));
    this.element.querySelector('form').addEventListener('submit', (event) => this.#say(event));
    this.element.addEventListener('keydown', ({ key }) => key === 'Escape' && this.close());
  }

  get isOpen() {
    return !this.plate.hidden;
  }

  /** The model has said something the player has not seen yet. */
  get hasNews() {
    return !this.isOpen && this.#answers() > this.#seen;
  }

  toggle() {
    if (this.isOpen) return this.close();
    this.plate.hidden = false;
    this.#turn(false);
    this.entry.focus();
  }

  close() {
    this.plate.hidden = true;
    this.entry.blur();
  }

  /** @param {{ lines: object[], lessons: object[] }} talk as the game tells it */
  tell(talk) {
    this.#talk = talk;
    this.#draw();
  }

  /** @param watch as in Field */
  show({ talks, thinks }) {
    this.#thinks = thinks;
    if (!talks && this.isOpen) this.close();
    this.#draw();
  }

  #answers() {
    return this.#talk.lines.filter(({ kind }) => kind === 'reply').length;
  }

  #press(act, { dataset }) {
    if (act === 'close') this.close();
    else if (act === 'forget') this.#on.forget(+dataset.number);
    else this.#turn(act === 'lessons');
  }

  #turn(isLearned) {
    this.#isLearned = isLearned;
    this.#draw();
  }

  #say(event) {
    event.preventDefault();
    const text = this.entry.value.trim();
    if (text) this.#on.say(text);
    this.entry.value = '';
  }

  #draw() {
    if (!this.isOpen) return;
    const isLearned = this.#isLearned;
    const { lines, lessons } = this.#talk;
    if (!isLearned && this.#seen !== this.#answers()) {
      this.#seen = this.#answers();
      this.#on.seen();
    }
    if (!this.#memory.isNew('said', isLearned, isLearned ? lessons : lines, this.#thinks, lessons.length)) return;
    const [talk, learned] = this.element.querySelectorAll('header button');
    learned.textContent = this.#words.lessons(lessons.length);
    talk.classList.toggle('on', !isLearned);
    learned.classList.toggle('on', isLearned);
    this.element.querySelector('form').hidden = isLearned;
    this.element.querySelector('.state').textContent = this.#state();
    this.said.innerHTML = isLearned ? lessons.map((one) => this.#lesson(one)).join('') : lines.map((one) => this.#line(one)).join(''); // prettier-ignore
    if (!isLearned) this.said.scrollTop = this.said.scrollHeight;
  }

  #state() {
    const { learned, thinking, unheard, empty } = this.#words;
    if (this.#isLearned) return learned;
    if (this.#thinks) return thinking;
    if (this.#talk.lines.some(({ kind }) => kind === 'news')) return unheard;
    return this.#talk.lines.length ? '' : empty;
  }

  #line({ kind, text, when }) {
    const who = kind === 'plan' ? when : kind === 'reply' ? '' : this.#words.you;
    return `<p class="${kind}">${who && `<b>${escaped(who)}:</b> `}${escaped(text)}</p>`;
  }

  #lesson({ number, text, mission }) {
    const { always, mission: where, forget } = this.#words;
    return `<p class="lesson"><span><b>${mission ? where(mission) : always}:</b> ${escaped(text)}</span>
      <button data-act="forget" data-number="${number}" title="${forget}" aria-label="${forget}">×</button></p>`;
  }
}
