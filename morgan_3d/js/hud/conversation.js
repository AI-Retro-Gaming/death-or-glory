import { escaped, spoken } from '../game/text.js';
import { buttons, element } from './dom.js';

/** Seconds until the first word and from word to word. */
const START = 0.35;
const PACE = 0.042;

/**
 * What is being said: the picture stays, a page of parchment rises from below with the portraits of the two who speak.
 * The game gives one page after the other; who spoke before stays opposite.
 */
export class Conversation {
  #words;
  #on;
  #speakers = { left: null, right: null };
  #side = 'left';
  #text = [];
  #time = 0;
  #shown = 0;

  /** @param {{ next: () => void, skip: () => void, face: (portrait: string) => string }} on */
  constructor(words, on) {
    this.#words = words;
    this.#on = on;
    this.element = element(`<div class="talk" hidden><div class="shade"></div><div class="bars"></div>
      <div class="at bottom-middle"><div class="page"></div>
        <div class="portrait left"><i></i></div><div class="portrait right"><i></i></div>
        <div class="speech" aria-live="polite"><h2></h2><p></p></div>
        <div class="foot"><button data-act="next">${words.next}</button><button data-act="skip">${words.skip}</button></div>
      </div></div>`);
    buttons(this.element, (act) => this[act]());
    this.element.addEventListener('click', (event) => event.target.closest('button') || this.next());
  }

  get isOpen() {
    return !this.element.hidden;
  }

  /** @param {{ portrait: string, lines: string[] }} page @param {string} title of who speaks */
  show({ portrait, lines }, title, isDeath) {
    const { name, text } = spoken(lines);
    const box = this.element;
    box.hidden = false;
    box.classList.toggle('death', isDeath);
    this.#seat(portrait, name);
    box.querySelector('h2').innerHTML = `${escaped(name)}<small>${escaped(title)}</small>`;
    const words = text.split('\n').map((line) =>
      line
        .split(' ')
        .map((w) => `<span>${escaped(w)}</span>`)
        .join(' '),
    );
    box.querySelector('p').innerHTML = words.join('<br>');
    box.querySelector('.speech').classList.toggle('long', text.length > 210);
    this.#text = [...box.querySelectorAll('p span')];
    this.#time = this.#shown = 0;
  }

  /** A new speaker takes the place of the one who has not spoken just now. */
  #seat(portrait, name) {
    const speakers = this.#speakers;
    const seat = Object.keys(speakers).find((side) => speakers[side]?.name === name);
    this.#side =
      seat ?? (!speakers.left ? 'left' : !speakers.right ? 'right' : this.#side === 'left' ? 'right' : 'left');
    speakers[this.#side] = { name, portrait };
    for (const side of ['left', 'right']) {
      const box = this.element.querySelector(`.portrait.${side}`);
      const speaker = speakers[side];
      box.hidden = !speaker?.portrait;
      box.classList.toggle('quiet', side !== this.#side);
      if (speaker?.portrait) box.firstElementChild.style.backgroundImage = `url("${this.#on.face(speaker.portrait)}")`;
    }
    this.element.querySelector('.speech').classList.toggle('right', this.#side === 'right');
  }

  hide() {
    this.element.hidden = true;
  }

  /** Nobody is talking any more: the next conversation begins with empty seats. */
  close() {
    this.hide();
    this.#speakers = { left: null, right: null };
  }

  /** Shows the rest of the page, then goes on. */
  next() {
    if (this.#shown < this.#text.length) this.#time = Infinity;
    else this.#on.next();
  }

  skip() {
    this.#on.skip();
  }

  get isSpeaking() {
    return this.isOpen && this.#shown < this.#text.length;
  }

  update(dt) {
    if (!this.isSpeaking) return;
    this.#time += dt;
    const upTo = Math.min(this.#text.length, Math.floor((this.#time - START) / PACE));
    while (this.#shown < upTo) this.#text[this.#shown++].classList.add('in');
  }
}
