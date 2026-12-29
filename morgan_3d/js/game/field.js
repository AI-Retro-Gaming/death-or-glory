/**
 * The battlefield as the game describes it: map, terrain, figures. It only repeats what it is told and answers simple
 * questions about it; what is allowed is asked of the game (link.js).
 */

/** A cell that costs this or more cannot be entered. */
export const CLOSED = 3000;
const NOTHING = {
  name: '',
  foot: [CLOSED, 0],
  mounted: [CLOSED, 0],
  hover: [CLOSED, 0],
  flier: [CLOSED, 0],
  aquatic: [CLOSED, 0],
};

export const isLeader = (figure) => figure.kind === 'lead';
export const key = (x, y) => `${x},${y}`;

const bytes = (base64) => Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));

export class Field {
  mission = '';
  campaign = '';
  /** The place of the mission in its campaign. */
  number = 0;
  width = 0;
  height = 0;
  language = 'de';
  /** Time of day and weather as the mission says it (world/daylight.js); empty: as usual for the land. */
  light = {};
  round = 1;
  /** The round after which the battle is lost; 0 without a limit. */
  lastRound = 0;
  gold = 0;
  message = '';
  /** What the game waits for: "play" = an order of the player. */
  waitingFor = '';
  /** What happens between the end of the player's round and the next one is being shown. */
  isEnemyTurn = false;
  /**
   * Somebody else plays, the player only watches: what they do, what for and what else there is to know about them;
   * stuck: they cannot go on, the text says why.
   */
  watch = {
    on: false,
    paused: false,
    speed: 1,
    text: '',
    goal: '',
    note: '',
    stuck: false,
    talks: false,
    thinks: false,
  };
  /** Leaders of the enemy and places worth a look before the battle: { cell, name }. */
  sights = [];
  /** The figure that has walked and may still attack, or -1. */
  attackPending = -1;
  /** All figures the player sees, by id. */
  figures = new Map();
  #terrain = {};
  #tiles = new Uint8Array(0);
  #stride = 64;
  #fog = null;

  setMap({ mission, campaign, number, level, set, width, height, stride, tiles, terrain, language, light = {} }) {
    Object.assign(this, { mission, campaign, number, level, set, width, height, language, light });
    this.#stride = stride;
    this.#tiles = bytes(tiles);
    this.#terrain = terrain;
    this.figures.clear();
    this.#fog = null;
  }

  setTiles({ tiles }) {
    for (const [x, y, tile] of tiles) this.#tiles[y * this.#stride + x] = tile;
  }

  setState({ waiting_for, enemy_turn, round, last_round, gold, attack_pending, message, figures, fog, sights = [] }) {
    this.waitingFor = waiting_for;
    this.isEnemyTurn = !!enemy_turn;
    this.round = round;
    this.lastRound = last_round ?? 0;
    this.gold = gold;
    this.attackPending = attack_pending;
    this.message = message;
    this.sights = sights;
    this.#fog = fog ? bytes(fog) : null;
    this.figures = new Map(figures.map((f) => [f.id, f]));
  }

  /** Figures that come into sight while something is shown. */
  meet(figures) {
    for (const figure of figures) if (!this.figures.has(figure.id)) this.figures.set(figure.id, figure);
  }

  /** What has been shown is true from now on: the next state may be long in coming. */
  follow(event) {
    const change = (id, values) => this.figures.has(id) && Object.assign(this.figures.get(id), values);
    switch (event.type) {
      case 'spawn':
        return this.figures.set(event.entity.id, event.entity);
      case 'move': {
        const [x, y] = event.path.at(-1);
        return change(event.eid, { x, y });
      }
      case 'battle':
        for (const side of ['left', 'right']) change(event.report[side].id, { le: event.report.fight[`${side}_le`] });
        return;
      case 'rest':
        return event.healed.forEach(({ id, le }) => change(id, { le }));
      case 'spell':
        return event.affected.forEach(({ id, le }) => le !== undefined && change(id, { le }));
      case 'death':
        return this.figures.delete(event.eid);
      case 'leave':
        return event.figures.forEach(({ id }) => this.figures.delete(id));
    }
  }

  inside(x, y) {
    return x >= 1 && y >= 1 && x <= this.width && y <= this.height;
  }

  tile(x, y) {
    return this.#tiles[y * this.#stride + x] ?? 0;
  }

  /** The tiles of the map without its frame, row by row. */
  tiles() {
    const out = [];
    for (let y = 1; y <= this.height; y++) for (let x = 1; x <= this.width; x++) out.push(this.tile(x, y));
    return out;
  }

  terrain(x, y) {
    return this.#terrain[this.tile(x, y)] ?? NOTHING;
  }

  /** Cost of a step onto the cell and bonus in a fight there for a figure. */
  ground(figure, x, y) {
    return this.terrain(x, y)[this.moveClass(figure)];
  }

  moveClass(figure) {
    return figure?.move_class ?? 'foot';
  }

  /** Parts of the land may be hidden from the player. */
  get hasFog() {
    return !!this.#fog;
  }

  isFogged(x, y) {
    return !!this.#fog?.[y * this.#stride + x];
  }

  at(x, y) {
    return [...this.figures.values()].find((figure) => figure.x === x && figure.y === y) ?? null;
  }

  /** The leader of a figure: itself, or the one its squad belongs to (not there under the fog). */
  leader(figure) {
    return isLeader(figure) ? figure : (this.figures.get(figure.owner_id) ?? null);
  }

  hostile(a, b) {
    return (a.side === 'enemy') !== (b.side === 'enemy');
  }

  /** Own figures that can still do something this round. */
  ready() {
    return [...this.figures.values()].filter((f) => f.side === 'own' && !f.acted);
  }

  /** Enemies next to a figure. */
  neighbours(figure) {
    const around = [[0, -1], [1, 0], [0, 1], [-1, 0]]; // prettier-ignore
    return around.map(([x, y]) => this.at(figure.x + x, figure.y + y)).filter((f) => f && this.hostile(figure, f));
  }
}
