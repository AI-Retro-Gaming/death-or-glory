import { escaped } from '../game/text.js';
import { Memory, buttons, element } from './dom.js';

/** Above in the middle while somebody else plays: what they are doing and what for, and pause, speed and an end to it. */
export class Spectator {
  #memory = new Memory();
  #words;

  /** @param {(act: 'pause' | 'speed' | 'talk' | 'stop') => void} act */
  constructor(words, act) {
    this.#words = words;
    this.element =
      element(`<div class="at top-middle"><div class="spectator plate" hidden><p class="goal"></p><p class="deed" aria-live="polite"></p>
      <p class="note"></p><div><button data-act="talk" title="${words.talkHint}">${words.talk}</button>
      <button data-act="pause"></button><button data-act="speed" title="${words.speed}"></button>
      <button data-act="stop">${words.playYourself}</button></div></div></div>`);
    this.plate = this.element.firstElementChild;
    buttons(this.element, act);
  }

  /** @param watch as in Field @param {boolean} hasNews who plays has said something that has not been read */
  show({ on, paused, speed, text, goal, note, stuck, talks }, hasNews = false) {
    if (!this.#memory.isNew('watch', on, paused, speed, text, goal, note, stuck, talks, hasNews)) return;
    const words = this.#words;
    const [talk, pause, pace] = this.plate.querySelectorAll('button');
    talk.hidden = !talks;
    talk.classList.toggle('news', hasNews);
    this.plate.hidden = !on;
    this.plate.querySelector('.goal').innerHTML = goal ? `<b>${words.plan}</b> ${escaped(goal)}` : '';
    this.plate.querySelector('.deed').innerHTML = escaped(paused && !stuck ? words.paused : text || words.watching);
    this.plate.querySelector('.note').textContent = note;
    pause.textContent = paused ? words.goOn : words.pause;
    pace.textContent = `× ${String(speed).replace('.', words.point)}`;
  }
}
