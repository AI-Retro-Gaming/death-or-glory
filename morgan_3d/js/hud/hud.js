import { Badges } from './badges.js';
import { Banner } from './banner.js';
import { Battle } from './battle.js';
import { Card } from './card.js';
import { Conversation } from './conversation.js';
import { Display } from './display.js';
import { Memory, buttons, element, icon } from './dom.js';
import { Manuscript } from './manuscript.js';
import { MiniMap } from './minimap.js';
import { Notes } from './notes.js';
import { Parley } from './parley.js';
import { Spectator } from './spectator.js';
import { Windows } from './windows.js';

/** All measures of the display are for a window of this size and grow and shrink together. */
const [WIDE, HIGH] = [1600, 900];
const LEAST = 0.5;

/**
 * Everything flat over the picture. The parts show what they are told and call `on` for what the player wants; what
 * that means is up to app.js.
 */
export class Hud {
  scale = 1;
  #memory = new Memory();

  /**
   * @param {HTMLElement} home
   * @param {string} base address of the view
   * @param {object} words
   * @param {import('./display.js').Preferences} preferences
   * @param {object} on see the parts; besides `act(name)` for the buttons above and `look(x, z)` for the small map
   */
  constructor(home, base, words, preferences, on) {
    this.badges = new Badges(on.badge);
    this.banner = new Banner(base, words);
    this.manuscript = new Manuscript(words, on.pictures, on.manuscript);
    this.card = new Card(words, on.card);
    this.notes = new Notes(words);
    this.map = new MiniMap(words.map, on.look);
    this.windows = new Windows(words, on.windows);
    this.conversation = new Conversation(words, on.conversation);
    this.battle = new Battle(words, on.battle);
    this.display = new Display(words, preferences, on.preference);
    this.spectator = new Spectator(words, on.watch);
    this.parley = new Parley(words, on.parley);
    this.bar =
      element(`<div class="at top-right"><div class="bar">${this.#button('grid', words)}${this.#button('map', words)}
      ${this.#button('menu', words)}${this.#button('display', words)}
      ${this.#sign('music', words)}${this.#sign('sound', words)}</div></div>`);
    this.end = element(`<button class="end"><i></i><span></span></button>`);
    this.words = words;
    buttons(this.bar, on.act);
    this.end.addEventListener('click', () => on.act('end'));
    const corner = element('<div class="at bottom-right"></div>');
    corner.append(this.end, this.map.element);
    this.flat = element('<div class="flat"></div>');
    this.flat.append(this.badges.element, element('<div class="strip"></div>'));
    this.flat.append(
      this.banner.element,
      this.bar,
      this.manuscript.element,
      this.card.element,
      corner,
      this.notes.element,
    );
    this.element = element('<div class="hud"></div>');
    this.veil_ = element('<div class="veil"></div>');
    this.element.append(
      this.flat,
      this.battle.element,
      this.veil_,
      this.parley.element,
      this.conversation.element,
      this.windows.element,
      this.display.element,
    );
    const below = element('<div class="at bottom-middle"><p class="caption" aria-live="polite"></p></div>');
    this.caption_ = below.firstElementChild;
    this.element.append(this.spectator.element, below);
    home.append(this.element);
  }

  #button(name, words) {
    const hint = words[`${name}Hint`];
    return `<button class="plate" data-act="${name}" title="${hint}">${icon(name)}${words[name]}</button>`;
  }

  /** A button without words. */
  #sign(name, words) {
    const hint = words[`${name}Hint`];
    return `<button class="plate sign" data-act="${name}" title="${hint}" aria-label="${hint}">${icon(name)}</button>`;
  }

  size(width, height) {
    this.scale = Math.max(LEAST, Math.min(width / WIDE, height / HIGH));
    this.element.style.setProperty('--scale', this.scale);
    this.badges.size(this.scale);
    this.notes.size(width, height, this.scale);
  }

  /** During a conversation nothing else is to be seen. */
  hush(on) {
    this.flat.classList.toggle('hushed', on);
  }

  /** Darkness between two pictures. */
  veil(on) {
    this.veil_.classList.toggle('on', on);
  }

  /** Who or what the eye is being shown; nothing with "". */
  caption(text) {
    if (text) this.caption_.textContent = text;
    this.caption_.classList.toggle('on', !!text);
  }

  press(name, on) {
    const button = this.bar.querySelector(`[data-act=${name}]`);
    button.classList.toggle('on', on);
    button.setAttribute('aria-pressed', on);
  }

  /** @param {{ text: string, off: boolean }} seal the button that ends the turn */
  showEnd({ text, off }) {
    if (!this.#memory.isNew('end', text, off)) return;
    this.end.disabled = off;
    this.end.lastElementChild.textContent = text;
  }

  remove() {
    this.element.remove();
  }
}
