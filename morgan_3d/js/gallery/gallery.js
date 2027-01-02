import { element, icon } from '../hud/dom.js';
import { escaped } from '../game/text.js';
import { catalogue } from './catalogue.js';
import { FigureShow, LandShow, SpellShow, ThingShow } from './shows.js';
import { Stage } from './stage.js';
import { languageOf, wordsOf } from './words.js';

const BASE = new URL('../..', import.meta.url).href;
const KINDS = ['figure', 'weapon', 'spell', 'thing', 'land'];
const SHOWS = { figure: FigureShow, weapon: FigureShow, spell: SpellShow, thing: ThingShow };
const SIDES = ['own', 'ally', 'enemy'];

const json = (path) => fetch(BASE + path).then((answer) => answer.json());
const button = (act, text, isOn) =>
  `<button data-act="${act}" ${isOn === undefined ? '' : `aria-pressed="${isOn}"`}>${escaped(text)}</button>`;

/**
 * The page with everything the 3D view can show: figures, weapons, spells and lands. The address says what is seen,
 * #figure/ol0. Morgan Studio has the page inside: it is told what is seen ({ type: 'gallery', address }) and sends
 * lands of its own ({ type: 'land', land }); for those the page opens without its list, ?only=land.
 */
class Gallery {
  #language = languageOf(location.search);
  #words = wordsOf(this.#language);
  #page = document.querySelector('.gallery');
  #kind = 'figure';
  #show = null;
  #item = null;
  #turn = 0;
  #isForLand = new URLSearchParams(location.search).get('only') === 'land';
  #choice = { side: 'own', men: 9, life: 9, strength: 1, set: 1, tiles: null };

  async open() {
    document.documentElement.lang = this.#language;
    this.#page.classList.toggle('bare', this.#isForLand);
    this.#find('.loading span').textContent = this.#words.loading;
    const [names, looks, sprites] = await Promise.all([
      json('data/names.json'),
      json('data/looks.json'),
      fetch(`${BASE}images/icons.svg`).then((answer) => answer.text()),
    ]);
    const drawing = element(sprites.slice(sprites.indexOf('<svg')));
    drawing.style.display = 'none';
    this.#page.prepend(drawing);
    this.names = names;
    this.items = catalogue(names, looks, this.#language);
    this.stage = await Stage.open(this.#find('canvas'), BASE);
    this.#listen();
    if (this.#isForLand) this.#tell('');
    else await this.#goTo(this.#address() ?? this.items.figure[0]);
  }

  /** Whoever has the page inside knows what it shows, or that it can be sent something. */
  #tell(address) {
    if (parent !== window) parent.postMessage({ type: 'gallery', address }, location.origin);
  }

  #find(selector) {
    return this.#page.querySelector(selector);
  }

  #listen() {
    const press = (selector, act) =>
      this.#find(selector).addEventListener('click', ({ target }) => {
        const pressed = target.closest('button');
        if (pressed) act(pressed.dataset);
      });
    press('.kinds', ({ kind }) => {
      this.#kind = kind;
      this.#list();
    });
    press('ul', ({ id }) => (location.hash = `${this.#kind}/${id}`));
    press('footer', ({ act }) => void this.#act(act));
    this.#find('footer').addEventListener('input', ({ target }) => this.#choose(target.name, +target.value));
    const search = this.#find('input');
    search.placeholder = this.#words.search;
    search.addEventListener('input', () => this.#list());
    addEventListener('hashchange', () => this.#address() && this.#goTo(this.#address()));
    addEventListener('message', ({ origin, data }) => {
      if (origin === location.origin && data?.type === 'land') void this.#present(new LandShow(this.stage, data.land), data.land); // prettier-ignore
    });
    this.#find('canvas').addEventListener('click', ({ clientX, clientY }) => this.#point(clientX, clientY));
  }

  /** What the address asks for. */
  #address() {
    const [kind, id] = decodeURIComponent(location.hash.slice(1)).split('/');
    return this.items[kind]?.find((item) => item.id === id);
  }

  async #goTo(item) {
    this.#kind = item.kind;
    this.#tell(`${item.kind}/${item.id}`);
    this.#choice.tiles = await json(`data/tiles/${this.#choice.set}.json`);
    const { stage, names } = this;
    if (item.kind === 'land') {
      const found = names.lands.find(({ level }) => `${level}` === item.id);
      return this.#present(new LandShow(stage, { ...found, id: item.id }), item);
    }
    return this.#present(new SHOWS[item.kind](stage, item, this.#choice, names), item);
  }

  async #present(show, item) {
    const turn = ++this.#turn;
    this.#show = show;
    this.#item = item;
    this.#list();
    this.#controls();
    this.#title();
    const curtain = this.#find('.loading');
    curtain.classList.remove('over');
    await show.open((share) => curtain.style.setProperty('--done', share));
    if (turn === this.#turn) curtain.classList.add('over');
  }

  async #act(act) {
    if (act === 'turn') this.stage.isTurning = !this.stage.isTurning;
    else if (act === 'gore') this.stage.screen.gore = !this.stage.screen.gore;
    else if (SIDES.includes(act)) return this.#choose('side', act);
    else {
      await this.#show.act(act);
      if (act === 'other') await this.#present(this.#show, this.#item);
      return;
    }
    this.#controls();
  }

  /** Something else is to be seen of the same thing. */
  #choose(name, value) {
    this.#choice[name] = value;
    return this.#goTo(this.#item);
  }

  #title(note = this.#words.hint) {
    this.#find('header').innerHTML = `${escaped(this.#item?.name ?? '')}<small>${escaped(note)}</small>`;
  }

  /** Which tile a cell has, for whoever makes maps. */
  async #point(x, y) {
    if (!(this.#show instanceof LandShow || this.#show instanceof ThingShow)) return;
    const { left, top } = this.#find('canvas').getBoundingClientRect();
    const cell = this.stage.screen.pick(x - left, y - top);
    if (!cell) return this.#title();
    const { field } = this.stage;
    const tile = field.tile(...cell);
    const { tiles } = await json(`data/tiles/${field.set}.json`);
    const { ground, thing } = tiles[tile] ?? {};
    this.#title(this.#words.cell(...cell, tile, [ground, thing].filter(Boolean).join(', ')));
  }

  #list() {
    const { kinds } = this.#words;
    const wanted = this.#find('input').value.trim().toLowerCase();
    this.#find('.kinds').innerHTML = KINDS.map(
      (kind) => `<button data-kind="${kind}" aria-pressed="${kind === this.#kind}">${kinds[kind]}</button>`,
    ).join('');
    this.#find('ul').innerHTML = this.items[this.#kind]
      .filter(({ name }) => name.toLowerCase().includes(wanted))
      .map(({ id, name, picture, sign }) => {
        const before = picture ? `<img loading="lazy" alt="" src="${BASE}${picture}" />` : sign ? icon(sign) : '';
        const isNow = this.#item?.kind === this.#kind && this.#item.id === id;
        return `<li><button data-id="${id}" aria-current="${isNow}">${before}${escaped(name)}</button></li>`;
      })
      .join('');
    this.#find('[aria-current="true"]')?.scrollIntoView({ block: 'nearest' });
  }

  #controls() {
    const { acts, sides, turn, strength, men, life, gore, ground, grounds } = this.#words;
    const show = this.#show;
    const choice = this.#choice;
    const select = (name, text, options) =>
      `<label>${text} <select name="${name}">${options.map(([value, word]) => `<option value="${value}" ${value === choice[name] ? 'selected' : ''}>${word}</option>`).join('')}</select></label>`;
    const range = (name, text, most) => select(name, text, Array.from({ length: most }, (_, i) => [i + 1, i + 1])); // prettier-ignore
    const parts = show.acts.map((act) => button(act, acts[act]));
    if (show instanceof FigureShow) parts.push(...SIDES.map((side) => button(side, sides[side], side === choice.side)));
    if (show instanceof FigureShow) parts.push(show.isLeader ? range('life', life, 9) : range('men', men, 9));
    if (show.strengths > 1) parts.push(range('strength', strength, show.strengths));
    if (show.isOnOpenGround) parts.push(select('set', ground, Object.entries(grounds).map(([set, word]) => [+set, word]))); // prettier-ignore
    if (show instanceof FigureShow) parts.push(button('gore', gore, this.stage.screen.gore));
    parts.push(button('turn', turn, this.stage.isTurning));
    this.#find('footer').innerHTML = parts.join('');
  }
}

const gallery = new Gallery();
window.gallery = gallery;
gallery.open().catch((error) => console.error('The gallery could not start:', error));
