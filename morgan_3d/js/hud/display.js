import { buttons, element } from './dom.js';

const RATES = [30, 60, 120];
const DETAILS = ['high', 'medium', 'low'];
const SPEEDS = [1, 1.5, 2, 3];
const KEY = 'morgan-view';
const STANDARD = {
  detail: 'high',
  resolution: 'auto',
  rate: 60,
  speed: 1,
  grid: false,
  closeups: true,
  gore: false,
  flights: true,
  rests: true,
};

/** What the player has chosen for the picture; kept by the browser. */
export class Preferences {
  constructor() {
    try {
      Object.assign(this, STANDARD, JSON.parse(localStorage.getItem(KEY) ?? '{}'));
    } catch {
      Object.assign(this, STANDARD);
    }
  }

  set(name, value) {
    this[name] = value;
    try {
      localStorage.setItem(KEY, JSON.stringify(this));
    } catch {
      // A browser without storage: the choice holds until the page is closed.
    }
  }
}

/** The page with the settings of the picture. */
export class Display {
  #words;
  #preferences;
  #due = 0;

  /** @param {(name: string, value: any) => void} changed */
  constructor(words, preferences, changed) {
    this.#words = words;
    this.#preferences = preferences;
    this.element = element(
      `<div class="window display" role="dialog" hidden><div class="at centre"><div class="sheet"></div></div></div>`,
    );
    this.sheet = this.element.querySelector('.sheet');
    const set = (name, value) => {
      preferences.set(name, value);
      this.#draw();
      changed(name, value);
    };
    buttons(this.element, (act, button) =>
      act === 'close' ? this.toggle() : set(act, JSON.parse(button.dataset.value)),
    );
    this.element.addEventListener('input', ({ target }) => {
      preferences.set('resolution', +target.value);
      this.sheet.querySelector('output').textContent = `${Math.round(target.value * 100)} %`;
      changed('resolution', +target.value);
    });
    this.element.addEventListener('click', ({ target }) => target === this.element && this.toggle());
  }

  get isOpen() {
    return !this.element.hidden;
  }

  toggle() {
    this.element.hidden = !this.element.hidden;
    if (this.isOpen) this.#draw();
  }

  #draw() {
    const words = this.#words;
    const { detail, resolution, rate, speed, closeups, gore, flights, rests } = this.#preferences;
    const answers = [[true, words.yes], [false, words.no]]; // prettier-ignore
    const choice = (name, list, chosen) =>
      list
        .map(([value, text]) => {
          const on = value === chosen ? 'class="on" aria-pressed="true"' : 'aria-pressed="false"';
          return `<button data-act="${name}" data-value='${JSON.stringify(value)}' ${on}>${text}</button>`;
        })
        .join('');
    const row = (name, inside) => `<div class="line"><span>${name}</span><div>${inside}</div></div>`;
    const auto = resolution === 'auto';
    const slider = `<input type="range" min="0.4" max="1" step="0.05" value="${resolution}" aria-label="${words.resolution}">
      <output>${Math.round(resolution * 100)} %</output>`;
    this.sheet.innerHTML = `<h2>${words.display}</h2>
      ${row(words.detail, choice('detail', DETAILS.map((d) => [d, words.details[d]]), detail))}
      ${row(words.resolution, choice('resolution', [['auto', words.automatic], [auto ? 1 : resolution, words.fixed]], resolution) + (auto ? '' : slider))}
      ${row(words.rate, choice('rate', RATES.map((r) => [r, r]), rate))}
      ${row(words.speed, choice('speed', SPEEDS.map((s) => [s, `${String(s).replace('.', words.point)}×`]), speed))}
      ${row(words.closeups, choice('closeups', answers, closeups))}
      ${row(words.gore, choice('gore', answers, gore))}
      ${row(words.flights, choice('flights', answers, flights))}
      ${row(words.rest, choice('rests', answers, rests))}
      <p class="now"></p><button class="closing" data-act="close">${words.close}</button>`; // prettier-ignore
  }

  /** How it runs now, twice a second. */
  update(dt, { fps, width, height }) {
    this.#due -= dt;
    if (!this.isOpen || this.#due > 0) return;
    this.#due = 0.5;
    this.sheet.querySelector('.now').textContent = this.#words.now(Math.round(fps), width, height);
  }
}
