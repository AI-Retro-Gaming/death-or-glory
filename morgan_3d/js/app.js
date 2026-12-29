import { Field } from './game/field.js';
import { Link } from './game/link.js';
import { faceAddress } from './game/text.js';
import { wordsOf } from './game/words.js';
import { Preferences } from './hud/display.js';
import { element } from './hud/dom.js';
import { Hud } from './hud/hud.js';
import { Clock } from './play/clock.js';
import { Desk } from './play/desk.js';
import { Director } from './play/director.js';
import { listen } from './play/keys.js';
import { Player } from './play/player.js';
import { Reader } from './play/reader.js';
import { Combat } from './scene/combat.js';
import { Dialogue } from './scene/dialogue.js';
import { Guide } from './scene/guide.js';
import { Screen } from './scene/screen.js';

/** The 3D view of the game: brings its parts together and hands each what the game tells. */
class App {
  #base;
  #home;
  #curtain;
  #pause;
  #preferences = new Preferences();
  field = new Field();
  #clock = new Clock();
  #link;
  screen;
  #director;
  #guide;
  #combat;
  player;
  #desk = null;
  #hud = null;
  /** What has been said to and by the language model that plays (js/hud/parley.js). */
  #talk = { lines: [], lessons: [] };
  #reader = null;
  #dialogue;
  /** Messages are taken one after the other: a map has to be there before its figures. */
  #inbox = Promise.resolve();
  #isOnStage = false;
  #isResting = false;
  #waitsForQuiet = false;
  /** The game waits to hear that the player has seen a new battlefield. */
  #isNew = false;
  #pointer = null;
  #audio = { music: true, sound: true };
  #renew;
  /** The graphics card has dropped the picture and works again: this view cannot show anything any more. */
  #isSpent = false;
  #ending = new AbortController();

  constructor({ base, send, renew }) {
    this.#base = base;
    this.#renew = renew;
    this.#link = new Link(send);
    this.#home = element(`<div class="view3d" hidden><canvas tabindex="0"></canvas>
      <div class="loading"><span></span><i></i></div><div class="resting" hidden><b></b><span></span></div></div>`);
    this.#curtain = this.#home.querySelector('.loading');
    this.#pause = this.#home.querySelector('.resting');
  }

  async open() {
    document.body.append(this.#home);
    await this.#dress();
    const { detail, resolution, rate, speed, closeups, gore } = this.#preferences;
    this.#clock.rate = speed;
    this.screen = await Screen.open({
      canvas: this.#home.querySelector('canvas'),
      base: this.#base,
      clock: this.#clock,
      quality: { detail, resolution, rate },
      numbers: (point, number) => this.#number(point, number),
      sound: (cue) => this.#link.cue(cue),
    });
    this.screen.theatre.isClose = closeups;
    this.screen.theatre.wounds.areShown = gore;
    this.#dialogue = new Dialogue(this.screen);
    const { camera, field: land, theatre } = this.screen;
    const clock = this.#clock;
    this.#guide = new Guide({
      camera,
      field: land,
      theatre,
      clock,
      hud: () => this.#hud,
      change: (tiles) => this.#change({ tiles }),
    });
    this.#combat = new Combat({ screen: this.screen, game: this.field, clock, hud: () => this.#hud });
    this.#director = new Director({
      field: this.field,
      link: this.#link,
      clock,
      theatre,
      guide: this.#guide,
      combat: this.#combat,
    });
    this.player = new Player({
      field: this.field,
      link: this.#link,
      isLocked: () => this.#desk.isLocked,
      changed: () => this.#desk.show(),
      refused: () => this.#link.sound('no'),
    });
    this.#hear();
    this.#watch();
    this.screen.onFrame = (dt, moved) => this.#frame(dt, moved);
  }

  /** Leaves the page. What it had on the graphics card is gone already. */
  close() {
    this.#ending.abort();
    this.screen.run(false);
    this.screen.camera.dispose();
    this.#home.remove();
  }

  /** Style sheets and signs of the display. */
  async #dress() {
    const sheet = (name) =>
      new Promise((resolve) => {
        const link = Object.assign(document.createElement('link'), {
          rel: 'stylesheet',
          href: `${this.#base}css/${name}.css`,
        });
        link.onload = link.onerror = resolve;
        this.#home.append(link);
      });
    const signs = fetch(`${this.#base}images/icons.svg`).then((answer) => answer.text());
    const [text] = await Promise.all([signs, sheet('hud'), sheet('pages')]);
    const drawing = element(text.slice(text.indexOf('<svg')));
    drawing.style.display = 'none';
    this.#home.prepend(drawing);
  }

  // ------------------------------------------------------------ what the game tells

  /** @param {object} message what the game tells (src/app/ViewLink.gd) */
  receive(message) {
    if (message.type === 'answer') return this.#link.receive(message); // somebody waits for it
    this.#inbox = this.#inbox
      .then(() => this.#link.receive(message))
      .catch((error) => console.error(`Could not take "${message.type}":`, error));
  }

  #hear() {
    this.#link
      .on('map', (message) => this.#open(message))
      .on('stage', ({ on }) => this.#stage(on))
      .on('state', (message) => this.#state(message))
      .on('event', (message) => this.#happen(message))
      .on('window', ({ window }) => void this.#reader.show(window))
      .on('watch', (message) => this.#follow(message))
      .on('talk', (message) => this.#overhear(message))
      .on('audio', (message) => this.#listen(message))
      .on('intent', (message) => this.#intend(message))
      .on('tiles', (message) => this.#change(message))
      .on('reset', () => this.#reset());
  }

  async #open(message) {
    const field = this.field;
    field.setMap(message);
    const words = wordsOf(field.language);
    [this.#pause.firstElementChild.textContent, this.#pause.lastElementChild.textContent] = words.resting;
    this.#cover(true);
    this.#curtain.firstElementChild.textContent = words.loading;
    this.#furnish(words);
    await this.screen.show(field, (share) => this.#curtain.style.setProperty('--done', share));
    this.#chart();
    this.screen.field.board.grid = this.#preferences.grid;
  }

  /** Lets the curtain down or up. */
  #cover(on) {
    this.#curtain.classList.toggle('over', !on);
    this.screen.stage.isCovered = on;
  }

  /** Some cells are different from now on; the small map shows it when the water has arrived. */
  #change(message) {
    this.field.setTiles(message);
    this.screen.change(message.tiles);
    void this.#clock.until(() => !this.screen.effects.isBusy).then(() => this.#chart());
  }

  /** The battlefield from above for the small map. */
  #chart() {
    const { field, photos } = this.screen;
    this.#hud.map.open(...field.size, photos.field(field.size));
  }

  /** What the player has not explored is hidden, on the battlefield and on the small map. */
  #cloud() {
    const { fog } = this.screen.field;
    const isFogged = (x, y) => this.field.isFogged(x, y);
    fog?.show(isFogged);
    if (fog) this.#hud.map.cover(fog.size, isFogged);
  }

  #stage(on) {
    this.#isOnStage = on;
    this.#home.hidden = !on;
    if (on) {
      this.#resize();
      this.#home.querySelector('canvas').focus({ preventScroll: true });
    } else {
      this.#reset(); // its windows are closed for good: the game tells what is open when the view comes back
      this.#clock.hurried = false;
      document.querySelector('canvas#canvas')?.focus({ preventScroll: true });
    }
    this.#run();
  }

  #state(message) {
    const isFirst = !this.field.figures.size;
    this.field.setState(message);
    this.#cloud();
    if (isFirst) {
      this.#lookAround();
      this.#isNew = true;
    }
    if (!this.#director.isPlaying) return this.#settle();
    this.#desk.isLocked = true;
    if (!this.#waitsForQuiet) {
      this.#waitsForQuiet = true;
      this.#director.quiet().then(() => {
        this.#waitsForQuiet = false;
        return this.#settle();
      });
    }
  }

  /**
   * Nothing moves any more: the figures are where the game has them, and the player may choose. On a new battlefield
   * the curtain goes up now.
   */
  async #settle() {
    const field = this.field;
    await this.screen.theatre.sync(field.figures).finally(() => this.#cover(false));
    this.screen.field.occupy(this.screen.theatre.occupied());
    if (this.#isNew) this.#arrive();
    this.#desk.isLocked = field.waitingFor !== 'play' || this.#director.isPlaying;
    if (this.#desk.isLocked) return this.#desk.show();
    this.screen.camera.comeBack();
    await this.player.refresh();
  }

  #happen(message) {
    this.#reader.goOn();
    void this.#director.play(message);
  }

  /** Which of them the game lets be heard. */
  #listen({ music, sound }) {
    this.#audio = { music, sound };
    for (const [name, on] of Object.entries(this.#audio)) this.#hud.press(name, on);
  }

  /** Before the first round the land is shown in a flight; everything the game tells waits until it is over. */
  #arrive() {
    this.#isNew = false;
    if (!this.#preferences.flights || this.field.round > 1) return this.#link.arrived();
    const { hasFog, sights } = this.field;
    void this.#director.await(async () => {
      await this.#guide.arrive(sights, !hasFog);
      this.#link.arrived();
    });
    void this.#director.quiet().then(() => this.#settle());
  }

  /** Somebody else plays from now on, faster or slower, or not any more. */
  #follow({ on, paused, speed, text, goal, note, stuck, talks, thinks }) {
    this.field.watch = { on, paused, speed, text, goal, note, stuck, talks, thinks };
    this.#setPace();
    this.#showWatch();
    this.#desk.show();
  }

  /** What the player and the language model that plays have said to each other, and what it has learned. */
  #overhear({ lines, lessons }) {
    this.#talk = { lines, lessons };
    this.#showWatch();
  }

  #showWatch() {
    const { spectator, parley } = this.#hud;
    parley.tell(this.#talk);
    parley.show(this.field.watch);
    spectator.show(this.field.watch, parley.hasNews);
  }

  /** What somebody else is going to do is marked, and the eye goes there. */
  #intend(intent) {
    const { unit, cell } = intent;
    const figure = this.field.figures.get(unit);
    const place = cell ?? (figure && [figure.x, figure.y]);
    if (place && !this.screen.camera.sees(...place, 0.25)) this.screen.camera.look(...place);
    return this.player.intend(intent);
  }

  #setPace() {
    this.#clock.rate = this.#preferences.speed * this.field.watch.speed;
  }

  /** At the beginning the eye looks at the own leaders. */
  #lookAround() {
    const [first] = [...this.field.figures.values()].filter((f) => f.kind === 'lead' && f.side === 'own');
    if (first) this.screen.camera.look(first.x, first.y);
  }

  /** What moves or is open in the view is void. */
  #reset() {
    this.#skip();
    this.#director.cut();
    this.#reader.reset();
  }

  /** Resolves when all messages have been taken and nothing moves any more. */
  async idle() {
    await this.#inbox;
    await this.#director.quiet();
    await this.#inbox;
  }

  // ------------------------------------------------------------ what the player does

  /** The display in the language of the game. */
  #furnish(words) {
    this.#hud?.remove();
    this.#hud = new Hud(this.#home, this.#base, words, this.#preferences, {
      badge: {
        point: (id) => (this.#desk.pointed = id),
        press: (id, button) => this.#press(this.field.figures.get(id), button),
      },
      pictures: {
        figure: (figure) => this.#picture(figure),
        ground: async (cell) => this.screen.photos.cell(cell),
      },
      manuscript: {
        order: (id) => this.player.order(id),
        ground: () => this.player.show([this.player.figure.x, this.player.figure.y]),
      },
      card: { pick: (id) => this.player.pick(id), strength: (n) => this.player.setStrength(n) },
      look: (x, z) => this.screen.camera.lookAt(x, z),
      windows: {
        choose: (answer) => this.#link.order('choose', { answer }),
        promote: (leader_id, branch) => this.#link.act('promote', { leader_id, branch }),
        close: () => this.#reader.next(),
        face: (portrait) => this.#face(portrait),
      },
      conversation: {
        next: () => this.#reader.next(),
        skip: () => this.#reader.skip(),
        face: (portrait) => this.#face(portrait),
      },
      battle: {
        skip: () => this.act('skip'),
        face: (portrait) => this.#face(portrait),
        figure: (figure) => this.#picture(figure),
      },
      watch: (name) => this.act(name),
      parley: {
        say: (text) => this.#link.order('say', { text }),
        forget: (number) => this.#link.order('forget', { number }),
        seen: () => this.#showWatch(),
      },
      preference: (name, value) => this.#prefer(name, value),
      act: (name) => this.act(name),
    });
    const parts = {
      link: this.#link,
      field: this.field,
      director: this.#director,
      clock: this.#clock,
      hud: this.#hud,
    };
    this.#reader = new Reader({ ...parts, dialogue: this.#dialogue });
    this.#desk = new Desk({ ...parts, player: this.player, screen: this.screen, words });
    this.#hud.press('grid', this.#preferences.grid);
    this.#listen(this.#audio);
    this.#showWatch();
    this.#resize(true);
  }

  #face(portrait) {
    return portrait ? faceAddress(this.#base, portrait) : '';
  }

  /** A leader has his portrait, a squad the picture of one of its men. */
  #picture(figure) {
    return figure.kind === 'lead' ? this.#face(figure.portrait) : `${this.#base}assets/men/${figure.look}.webp`;
  }

  #press(figure, button) {
    if (!figure) return;
    this.player.click([figure.x, figure.y], button);
  }

  act(name, value) {
    switch (name) {
      case 'grid':
        return this.#prefer('grid', !this.#preferences.grid);
      case 'map':
        return this.screen.camera.overview();
      case 'menu':
      case 'music':
      case 'sound':
        return this.#link.order(name);
      case 'skip':
        return this.#skip();
      case 'display':
        return this.#hud.display.toggle();
      case 'hurry':
        this.#clock.hurried = value && this.#director.isPlaying;
        return this.screen.effects.hurry(this.#clock.hurried);
      case 'next':
      case 'leader': {
        const figure = !this.#desk.isLocked && this.player[name](value);
        return figure && this.screen.camera.look(figure.x, figure.y);
      }
      case 'pause':
        return this.#link.order('pause', { on: !this.field.watch.paused });
      case 'speed':
        return this.#link.order('speed');
      case 'talk':
        if (!this.field.watch.talks) return;
        this.#hud.parley.toggle();
        return this.#showWatch();
      case 'stop':
        return this.#link.order('stop_watching');
      case 'end':
        if (!this.#desk.isLocked && !this.field.watch.on) this.#end();
    }
  }

  /** What is being shown, the land or a fight, has been seen well enough. */
  #skip() {
    this.screen.camera.land();
    this.#combat.skip();
  }

  /** The round is over, or only the attack that waits for its target. */
  #end() {
    if (this.field.attackPending >= 0) return this.#link.order('end_attack');
    this.screen.camera.wander();
    this.#link.order('end_turn');
  }

  #prefer(name, value) {
    if (this.#preferences[name] !== value) this.#preferences.set(name, value);
    if (name === 'grid') {
      this.screen.field.board.grid = value;
      this.#hud.press('grid', value);
    } else if (name === 'speed') this.#setPace();
    else if (name === 'closeups') this.screen.theatre.isClose = value;
    else if (name === 'gore') this.screen.theatre.wounds.areShown = value;
    else if (['detail', 'resolution', 'rate'].includes(name)) this.screen.stage.quality = { [name]: value };
  }

  #watch() {
    const { camera } = this.screen;
    camera.onClick = (event) =>
      camera.isFlying ? camera.land() : this.player.click(this.screen.pick(event.clientX, event.clientY), event.button);
    camera.onPoint = (event) => {
      this.#pointer = event && { x: event.clientX, y: event.clientY };
    };
    const { signal } = this.#ending;
    addEventListener('resize', () => this.#resize(), { signal });
    addEventListener('blur', () => this.#rest(true), { signal });
    addEventListener('focus', () => this.#rest(false), { signal });
    document.addEventListener('visibilitychange', () => this.#rest(document.hidden), { signal });
    const canvas = this.#home.querySelector('canvas');
    canvas.addEventListener('webglcontextlost', () => this.#link.lost(), { signal });
    canvas.addEventListener('webglcontextrestored', () => this.#wearOut(), { signal });
    listen({
      signal,
      hud: () => this.#hud,
      player: this.player,
      isAwake: () => this.#isOnStage,
      isWatching: () => this.field.watch.on,
      isShowing: () => this.screen.camera.isFlying || this.#combat.isOpen,
      act: (name, value) => this.act(name, value),
    });
  }

  /** Another window is in front: the game, its sound and the picture stand still. */
  #rest(on) {
    this.#isResting = on && (this.#preferences.rests || document.hidden);
    this.#pause.hidden = !this.#isResting;
    this.#link.rest(this.#isResting);
    this.#run();
    if (this.#isSpent && !this.#isResting) this.#renew();
  }

  #wearOut() {
    this.#isSpent = true;
    this.#rest(this.#isResting); // a game at rest hears nothing of a new view: it comes when the player is back
  }

  #run() {
    this.screen.run(this.#isOnStage && !this.#isResting);
  }

  #resize(isNew = false) {
    const { clientWidth, clientHeight } = this.#home;
    if (!clientWidth) return;
    this.screen.resize();
    if (this.#hud || isNew) this.#hud.size(clientWidth, clientHeight);
  }

  #number(point, number) {
    const { x, y, isSeen } = this.screen.project(point);
    if (isSeen) this.#hud.badges.hurt(x, y, number);
  }

  // ------------------------------------------------------------ every picture

  #frame(dt, moved) {
    this.#dialogue.update(moved);
    this.#hud.conversation.update(dt);
    this.#point();
    this.#desk.update(dt);
    const { stage } = this.screen;
    const { fps } = stage.info();
    this.#hud.display.update(dt, { fps, width: stage.pic.w, height: stage.pic.h });
  }

  #point() {
    const pointer = this.#pointer;
    const { on: isLed } = this.field.watch;
    const isFree = pointer && !isLed && !this.#reader.open && !this.#hud.display.isOpen;
    if (!isLed) this.player.point(isFree ? this.screen.pick(pointer.x, pointer.y) : null);
    this.#desk.tip(isFree ? pointer : null);
  }
}

/** @param {{ base: string, send: (message: object) => void, renew: () => void }} parts `renew`: another view is needed */
export async function makeApp(parts) {
  const app = new App(parts);
  await app.open();
  return app;
}
