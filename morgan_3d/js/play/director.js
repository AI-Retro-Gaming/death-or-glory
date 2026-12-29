/**
 * Shows what happens in the battle, in the order the game tells it. The game waits after every event until it is told
 * that it has been shown. Walks and fights of different figures may overlap, so that a turn does not take forever:
 * then the game goes on early, and whoever needs one of these figures, or all of them, waits here.
 */

/** So long the next walk or fight waits, seconds. */
const BETWEEN_WALKS = 0.12;
const BETWEEN_FIGHTS = 0.45;
const MOST_FIGHTS = 4;

export class Director {
  #field;
  #link;
  #theatre;
  #guide;
  #combat;
  #clock;
  /** What a figure is doing: figure id -> promise. */
  #busy = new Map();
  #fights = new Set();
  /** The events, one after the other. */
  #last = Promise.resolve();
  #open = 0;

  /**
   * @param {object} parts
   * @param {import('../game/field.js').Field} parts.field hears of everything that has been shown
   * @param {import('../game/link.js').Link} parts.link
   * @param {import('./clock.js').Clock} parts.clock
   * @param {object} parts.theatre shows the figures (scene/theatre.js)
   * @param {object} parts.guide shows where the land changes (scene/guide.js)
   * @param {object} parts.combat shows a fight on a battle screen (scene/combat.js)
   */
  constructor({ field, link, clock, theatre, guide, combat }) {
    this.#field = field;
    this.#link = link;
    this.#clock = clock;
    this.#theatre = theatre;
    this.#guide = guide;
    this.#combat = combat;
  }

  get isPlaying() {
    return this.#open > 0 || this.#busy.size > 0;
  }

  /** An event of the game; answered when the next one may come. */
  play({ n, event }) {
    this.#open++;
    this.#last = this.#last.then(async () => {
      try {
        await this.#show(event);
      } catch (error) {
        console.error(`Could not show "${event.type}":`, error);
      }
      this.#field.follow(event);
      this.#open--;
      this.#link.shown(n);
    });
    return this.#last;
  }

  /** Something that has to be over before the next event is shown. */
  await(show) {
    this.#open++;
    this.#last = this.#last.then(async () => {
      await show();
      this.#open--;
    });
    return this.#last;
  }

  /** Resolves when nothing moves any more. */
  async quiet() {
    while (this.isPlaying) await Promise.all([this.#last, ...this.#busy.values()]);
  }

  /** The game has gone elsewhere: what still moves is over at once. */
  cut() {
    this.#clock.finish();
    this.#busy.clear();
    this.#fights.clear();
  }

  #show(event) {
    switch (event.type) {
      case 'spawn':
        return this.#theatre.enter(event.entity);
      case 'move':
        return this.#walk(event);
      case 'attack':
        return this.#aim(event);
      case 'battle':
        // the player has chosen how fights are seen: with its course comes one for the battle screen
        return event.course
          ? this.#alone(null, () => this.#combat.show(event.report, event.course))
          : this.#fight(event.report);
      case 'rest':
        return this.#rest(event);
      case 'spell':
        return this.#alone([event.tx, event.ty], () => this.#theatre.cast(event));
      case 'death':
        return this.#die(event);
      case 'view':
        return this.#alone([event.x, event.y], () => this.#clock.wait(0.6));
      case 'blink':
        return this.#alone(null, () => this.#theatre.flicker(event.ids));
      case 'leave':
        return this.#alone(null, () => this.#theatre.leave(event.figures, event.blink));
      case 'land':
        return this.#alone(null, () => this.#guide.witness(event, (x, y) => this.#isHidden(x, y)));
      case 'quake':
        this.#theatre.quake(event.duration);
    }
  }

  /** Nobody sees what happens under the fog, or at the feet of whoever has set it going. */
  #isHidden(x, y) {
    return this.#field.isFogged(x, y) || !!this.#field.at(x, y);
  }

  /** Who was hidden until now is there before he does something. */
  async #meet(figures) {
    this.#field.meet(figures);
    await this.#theatre.meet(figures);
  }

  async #walk({ eid, path, who = [] }) {
    await this.#meet(who);
    if (!this.#theatre.has(eid)) return;
    await this.#free([eid]);
    await this.#watch(path.at(-1));
    this.#start([eid], this.#theatre.walk(eid, path));
    await this.#clock.wait(BETWEEN_WALKS);
  }

  async #aim({ att_id, def_id, x, y, who = [] }) {
    await this.#meet(who);
    await this.#free([att_id, def_id]);
    await this.#watch([x, y]);
    this.#theatre.aim(att_id, def_id);
  }

  async #fight(report) {
    const { fight, left, right } = report;
    const lost = { left: fight.setup.left_le - fight.left_le, right: fight.setup.right_le - fight.right_le };
    const [attacker, defender] = fight.att_left ? ['left', 'right'] : ['right', 'left'];
    const sides = { left, right };
    const ids = [sides[attacker].id, sides[defender].id];
    await this.#free(ids);
    while (this.#fights.size >= MOST_FIGHTS) await Promise.race(this.#fights);
    this.#theatre.approach(ids);
    const fought = this.#start(
      ids,
      this.#theatre.fight({
        attacker: ids[0],
        defender: ids[1],
        lost: { attacker: lost[attacker], defender: lost[defender] },
        report,
      }),
    );
    this.#fights.add(fought);
    fought.then(() => {
      this.#fights.delete(fought);
      if (!this.#fights.size) this.#theatre.withdraw();
    });
    await this.#clock.wait(BETWEEN_FIGHTS);
  }

  async #rest({ eid, healed }) {
    const ids = healed.map((h) => h.id).filter((id) => this.#theatre.has(id));
    await this.#free(ids);
    if (ids.includes(eid)) await this.#watch(this.#theatre.cellOf(eid));
    this.#start(ids, this.#theatre.rest(eid, healed));
  }

  async #die({ eid }) {
    await this.#free([eid]);
    if (this.#theatre.has(eid)) this.#start([eid], this.#theatre.fall(eid));
  }

  /** Something everybody shall look at: nothing else moves meanwhile. */
  async #alone(cell, show) {
    await this.#free();
    if (cell) await this.#watch(cell);
    await show();
  }

  /** Brings a cell into the picture, but not away from what is still going on in it. */
  async #watch([x, y]) {
    if (this.#theatre.sees(x, y)) return;
    await this.#free();
    await this.#theatre.look(x, y);
  }

  /** These figures are busy until the action is over. */
  #start(ids, action) {
    const done = Promise.resolve(action).catch((error) => console.error(error));
    const over = done.then(() => ids.forEach((id) => this.#busy.get(id) === over && this.#busy.delete(id)));
    ids.forEach((id) => this.#busy.set(id, over));
    return over;
  }

  /** Waits for these figures, or for all. */
  async #free(ids) {
    const wanted = () => (ids ?? [...this.#busy.keys()]).filter((id) => this.#busy.has(id));
    while (wanted().length) await Promise.all(wanted().map((id) => this.#busy.get(id)));
  }
}
