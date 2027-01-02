import { Field } from '../game/field.js';
import { Preferences } from '../hud/display.js';
import { Clock } from '../play/clock.js';
import { Director } from '../play/director.js';
import { Screen } from '../scene/screen.js';
import { isSameLand } from './showground.js';

/** One may go much nearer than in a battle, metres. */
const NEAREST = 2.2;
const TURNS = 0.35;

/** The stage of the gallery: a battlefield without a game behind it. */
export class Stage {
  field = new Field();
  isTurning = false;
  #clock = new Clock();
  #map = {};
  /** Counts what has been shown. */
  #shows = 0;

  static async open(canvas, base) {
    const stage = new Stage();
    const { detail, resolution, rate, gore } = new Preferences();
    stage.screen = await Screen.open({
      canvas,
      base,
      clock: stage.#clock,
      quality: { detail, resolution, rate },
      numbers: () => {},
      sound: () => {},
      nearest: NEAREST,
    });
    stage.screen.theatre.isClose = false;
    stage.screen.gore = gore;
    const { screen, field } = stage;
    stage.director = new Director({ field, link: { shown() {} }, clock: stage.#clock, theatre: screen.theatre });
    stage.screen.onFrame = (dt) => stage.isTurning && stage.screen.camera.spin(dt * TURNS);
    new ResizeObserver(() => stage.screen.resize()).observe(canvas);
    return stage;
  }

  get wardrobe() {
    return this.screen.wardrobe;
  }

  /** Another land. If it is there already, only its light changes. Tells whether it is a new one. */
  async land(map, step) {
    this.#shows++;
    this.director.cut();
    const isNew = !isSameLand(map, this.#map);
    this.#map = map;
    this.field.setMap(map);
    if (isNew) await this.screen.show(this.field, step);
    else this.screen.effects.clear();
    // the light may have changed while the land was being made
    this.screen.field.shine(this.field.light);
    this.screen.run(true);
    return isNew;
  }

  /** These figures are there, and nobody else. */
  async people(figures) {
    this.field.setState({ waiting_for: 'play', round: 1, gold: 0, attack_pending: -1, message: '', figures });
    await this.screen.theatre.sync(this.field.figures);
    this.screen.field.occupy(this.screen.theatre.occupied());
  }

  /** Something happens; resolves when it is over. */
  play(event) {
    this.director.play({ n: 0, event });
    return this.#while(this.director.quiet());
  }

  wait(seconds) {
    return this.#while(this.#clock.wait(seconds));
  }

  /** What was to follow does not, when something else is shown by then. */
  async #while(work) {
    const show = this.#shows;
    await work;
    if (show !== this.#shows) await new Promise(() => {});
  }
}
