import { CLOSED, isLeader, key } from '../game/field.js';

/** The spell effect that strikes the whole army, wherever it is aimed. */
const HEAL_ALL = 7;
/** A second click within so many ms belongs to the first one: it chooses, it does not order. */
const DOUBLE_CLICK = 320;
export const RIGHT = 2;
/** Ids of the leaders on the keys F1 to F8: Raven, Cerano, Armitas, Berettar, Nyana, Xhor, Tscharkas, Werthas. */
const LEADERS = [9, 10, 20, 30, 40, 50, 60, 70];

/**
 * What the player points at, chooses and orders. It asks the game what a figure can do, and says with describe()
 * what the ground and the manuscript have to show; how that looks is up to board.js and hud/.
 */
export class Player {
  /** Id of the chosen figure, or null. */
  chosen = null;
  /** The piece of ground shown in the manuscript, or null. */
  place = null;
  /** browse, move, fight or spell: what a click on the map means for the chosen figure. */
  mode = 'browse';
  /** What lies open over the manuscript: tactic, spells, radius or null. */
  card = null;
  /** The cell under the pointer, or null. */
  hover = null;
  /** The spell that is aimed: { spell, strength }. */
  aimed = null;
  strength = 1;
  /** What the chosen figure can do (Link.choices), or null while it is not known. */
  choices = null;

  #field;
  #link;
  #isLocked;
  #changed;
  #refused;
  #ways = new Map();
  #chosenAt = 0;

  /**
   * @param {object} parts
   * @param {import('../game/field.js').Field} parts.field
   * @param {import('../game/link.js').Link} parts.link
   * @param {() => boolean} parts.isLocked true while the game is not waiting for an order
   * @param {() => void} parts.changed what describe() says is different now
   * @param {(reason: string) => void} parts.refused the game has not accepted an action
   */
  constructor({ field, link, isLocked, changed, refused }) {
    this.#field = field;
    this.#link = link;
    this.#isLocked = isLocked;
    this.#changed = changed;
    this.#refused = refused;
  }

  get figure() {
    return this.#field.figures.get(this.chosen) ?? null;
  }

  /** The figure is one the player may give an order to now. */
  get commands() {
    return this.figure?.side === 'own' && !this.#isLocked() && !this.#field.watch.on;
  }

  // ------------------------------------------------------------ choosing

  choose(figure) {
    this.chosen = figure?.id ?? null;
    this.place = this.card = this.aimed = null;
    this.mode = 'browse';
    this.#chosenAt = performance.now();
    return this.#look();
  }

  /** The game has a new state and waits: what was chosen may be able to do something else now, or be gone. */
  refresh() {
    const pending = this.#field.figures.get(this.#field.attackPending);
    if (pending) return this.choose(pending);
    const figure = this.figure;
    if (!figure || (figure.acted && figure.side === 'own')) return this.choose(null);
    this.card = this.aimed = null;
    this.mode = 'browse';
    return this.#look();
  }

  /** The next own figure that can still do something; `step` 1 or -1. Returns it. */
  next(step) {
    const ready = this.#field.ready();
    if (!ready.length) return null;
    const at = ready.findIndex((f) => f.id === this.chosen);
    const figure = ready[(at < 0 ? 0 : at + step + ready.length) % ready.length];
    this.choose(figure);
    return figure;
  }

  /** The leader with this number (1 to 8), if they are on the battlefield. Returns their figure. */
  leader(number) {
    const figure = this.#field.figures.get(LEADERS[number - 1]);
    if (figure) this.choose(figure);
    return figure ?? null;
  }

  /**
   * Somebody else plays: the figure they have chosen, then what they are going to do with it, as if the pointer were at
   * the target.
   * @param {{ unit: number, action?: string, cell?: number[], spell?: number, strength?: number }} intent
   */
  async intend({ unit, action, cell, spell, strength }) {
    if (unit !== this.chosen || !this.choices) await this.choose(this.#field.figures.get(unit) ?? null);
    if (!action || !this.choices) return;
    this.mode = { move: 'move', attack: 'fight', cast: 'spell' }[action] ?? 'browse';
    const known = this.choices.castable_spells?.find((s) => s.spell_id === spell);
    this.aimed = known ? { spell: known, strength } : null;
    if (this.mode === 'spell' && !known) this.mode = 'browse';
    this.hover = null;
    this.point(cell);
  }

  async #look() {
    this.choices = null;
    this.#ways.clear();
    this.#changed();
    const figure = this.figure;
    if (!figure || (figure.side !== 'own' && !isLeader(figure))) return;
    const choices = await this.#link.choices(figure.id);
    if (this.chosen !== figure.id) return;
    this.choices = choices;
    if (this.mode === 'browse' && figure.side === 'own') {
      if (choices.reachable_cells?.length) this.mode = 'move';
      else if (choices.attackable_targets?.length) this.mode = 'fight';
    }
    this.#changed();
  }

  /** A piece of ground for the manuscript; the same again puts it away. */
  show(cell) {
    this.place = cell && String(this.place) !== String(cell) ? cell : null;
    this.card = null;
    this.#changed();
  }

  point(cell) {
    if (String(cell) === String(this.hover)) return;
    this.hover = cell;
    this.#findWay(cell);
    this.#changed();
  }

  async #findWay(cell) {
    const at = cell && key(...cell);
    if (!cell || this.mode !== 'move' || this.#ways.has(at) || !this.#canReach(cell)) return;
    const { chosen, choices } = this;
    this.#ways.set(at, null);
    const { ok, path } = await this.#link.way(chosen, cell);
    if (!ok || this.choices !== choices) return;
    this.#ways.set(at, path);
    this.#changed();
  }

  // ------------------------------------------------------------ the map

  click(cell, button = 0) {
    if (!cell) return this.choose(null);
    if (button === RIGHT) return this.show(cell);
    if (performance.now() - this.#chosenAt < DOUBLE_CLICK) return;
    if (this.mode === 'spell' && this.commands) return this.#cast(cell);
    const figure = this.#field.at(...cell);
    if (this.commands) {
      if (figure && this.#canAttack(figure)) return this.#attack(figure);
      if (this.#field.attackPending >= 0) return this.#link.order('end_attack');
      if (this.mode === 'move' && this.#canReach(cell)) return this.#move(cell);
    }
    if (figure) return this.choose(figure.id === this.chosen && !this.place ? null : figure);
    this.show(cell);
  }

  /** Takes back the last step; false when there was none. */
  cancel() {
    if (this.mode === 'spell') {
      this.aimed = null;
      this.mode = 'browse';
      this.card = 'spells';
    } else if (this.card) this.card = null;
    else if (this.place) this.place = null;
    else if (this.#field.attackPending >= 0) this.#link.order('end_attack');
    else if (this.chosen !== null) this.choose(null);
    else return false;
    this.#changed();
    return true;
  }

  #canReach([x, y]) {
    return !!this.choices?.reachable_cells?.some((c) => c[0] === x && c[1] === y);
  }

  #canAttack(figure) {
    return !!this.choices?.attackable_targets?.some((t) => t.id === figure.id);
  }

  #move([x, y]) {
    return this.#act('move', { unit_id: this.chosen, x, y });
  }

  #attack(target) {
    return this.#act('attack', { attacker_id: this.chosen, defender_id: target.id });
  }

  #cast([x, y]) {
    const { spell, strength } = this.aimed;
    if (spell.target_cells && !spell.target_cells.some((c) => c[0] === x && c[1] === y)) return this.#refused('');
    const values = { caster_id: this.chosen, spell_id: spell.spell_id, st: strength };
    if (spell.target_cells) Object.assign(values, { x, y });
    return this.#act('cast', values);
  }

  async #act(action, values) {
    this.choices = null;
    this.mode = 'browse';
    this.card = this.place = this.aimed = null;
    this.#changed();
    const { ok, error } = await this.#link.act(action, values);
    if (ok) return;
    this.#refused(error);
    this.refresh();
  }

  // ------------------------------------------------------------ orders

  /** The orders for the chosen figure: { id, off }, off: why it cannot have it now (a key of words.js), or ''. */
  orders() {
    const { figure, choices } = this;
    if (!figure || !choices) return [];
    if (!isLeader(figure)) return figure.side === 'own' ? [...this.#fieldOrders(), this.#order('suspend')] : [];
    const always = [{ id: 'info', off: '' }, { id: 'radius', off: '' }]; // prettier-ignore
    if (figure.side !== 'own') return always;
    const spells = choices.castable_spells?.length ? '' : figure.max_mp ? 'no_magic' : 'no_spells';
    return [
      ...this.#fieldOrders(),
      this.#order('spells', spells),
      this.#order('rest'),
      this.#order('rest_all'),
      { id: 'tactic', off: '' },
      ...always,
    ];
  }

  #fieldOrders() {
    const { reachable_cells: cells, attackable_targets: targets } = this.choices;
    const fight = targets?.length ? '' : 'no_enemy';
    const pending = this.#field.attackPending === this.chosen;
    return [
      this.#order('move', cells?.length ? '' : 'no_way'),
      pending ? { id: 'fight', off: fight } : this.#order('fight', fight),
    ];
  }

  #order(id, off = '') {
    return { id, off: this.figure.acted ? 'has_acted' : off };
  }

  order(id) {
    if (this.#field.watch.on && !['info', 'radius'].includes(id)) return;
    if (this.#isLocked() || this.orders().find((o) => o.id === id)?.off !== '') return;
    switch (id) {
      case 'info':
        return this.#link.order('info', { unit: this.chosen });
      case 'rest':
      case 'rest_all':
        return this.#act(id, { leader_id: this.chosen });
      case 'suspend':
        return this.#act(id, { unit_id: this.chosen });
      case 'fight':
        return this.#fight();
      case 'move':
        this.mode = 'move';
        this.card = null;
        break;
      default:
        this.card = this.card === id ? null : id;
    }
    this.#changed();
  }

  #fight() {
    const targets = this.choices.attackable_targets;
    if (targets.length === 1) return this.#attack(targets[0]);
    this.mode = 'fight';
    this.card = null;
    this.#changed();
  }

  /** Something on the open card was chosen. */
  pick(id) {
    if (this.card === 'tactic') {
      this.card = null;
      this.#link.act('set_tactic', { leader_id: this.chosen, tactic: +id });
    } else if (this.card === 'spells') {
      this.#aim(this.choices.castable_spells.find((s) => s.spell_id === +id));
    }
    this.#changed();
  }

  setStrength(strength) {
    this.strength = strength;
    this.#changed();
  }

  #aim(spell) {
    const strength = this.strengthOf(spell);
    this.aimed = { spell, strength };
    this.card = null;
    this.mode = 'spell';
  }

  /** The chosen strength, or the highest one the caster knows and can pay. */
  strengthOf(spell) {
    const payable = spell.mp_cost.filter((cost) => cost <= this.figure.mp).length;
    return Math.max(1, Math.min(this.strength, spell.max_st, payable));
  }

  // ------------------------------------------------------------ what is to be seen

  /** The cells the aimed spell strikes at a place: [x, y, value]. */
  struck([x, y]) {
    const { spell, strength } = this.aimed;
    if (spell.effect === HEAL_ALL) {
      const value = spell.strikes[strength - 1][0]?.[2] ?? 0;
      return [...this.#field.figures.values()].filter((f) => f.side !== 'enemy').map((f) => [f.x, f.y, value]);
    }
    return spell.strikes[strength - 1]
      .map(([a, b, value]) => [x + a, y + b, value])
      .filter(([a, b]) => this.#field.inside(a, b));
  }

  /** Everything the marks on the ground and the manuscript depend on. */
  describe() {
    const { figure, mode, hover } = this;
    const choices = figure && this.choices;
    const radius = this.card === 'radius';
    const moving = mode === 'move' && !radius && !!choices?.area;
    const way = moving && hover ? (this.#ways.get(key(...hover)) ?? null) : null;
    const targets = mode === 'spell' || this.card ? [] : (choices?.attackable_targets ?? []);
    const under = hover && this.#field.at(...hover);
    return {
      figure,
      place: this.place,
      hover,
      under,
      mode,
      card: this.card,
      orders: this.orders(),
      command: radius ? (choices?.command ?? []) : [],
      reach: moving ? this.#reach(choices) : null,
      way,
      targets,
      foe: under && targets.some((t) => t.id === under.id) ? under : null,
      aimed: this.aimed,
      struck: this.aimed && hover ? this.struck(hover) : [],
    };
  }

  /** The cells of a move: where the figure can stop, what it only passes, and beside them what is too hard for it. */
  #reach({ area, reachable_cells: stops }) {
    const { figure } = this;
    const inside = new Set(area.map((c) => key(...c)));
    const free = new Set(stops.map((c) => key(...c)));
    const shut = new Map();
    for (const [x, y] of area) {
      for (const cell of [
        [x, y - 1],
        [x + 1, y],
        [x, y + 1],
        [x - 1, y],
      ]) {
        const [cost] = this.#field.inside(...cell) ? this.#field.ground(figure, ...cell) : [0];
        if (!inside.has(key(...cell)) && cost > Math.min(CLOSED - 1, figure.bw * 256)) shut.set(key(...cell), cell);
      }
    }
    return { stops, held: area.filter((c) => !free.has(key(...c))), shut: [...shut.values()] };
  }
}
