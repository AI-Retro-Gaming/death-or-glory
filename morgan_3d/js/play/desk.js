import * as THREE from 'three';
import { CLOSED, isLeader, key } from '../game/field.js';
import { colourOf, signOf } from '../game/spells.js';
import { initials, points, signed } from '../game/text.js';
import { markOf } from '../hud/marks.js';

/** Badges further away than so many metres step back. */
const FAR = 150;

/** Lays before the player what he has chosen and what the game says: fills display and marks, never decides anything. */
export class Desk {
  #field;
  #player;
  #screen;
  #hud;
  #words;
  /** A figure whose badge the pointer is on. */
  pointed = null;
  /** Orders are not taken now. */
  isLocked = true;

  constructor({ field, player, screen, hud, words }) {
    this.#field = field;
    this.#player = player;
    this.#screen = screen;
    this.#hud = hud;
    this.#words = words;
  }

  /** Something has changed: all parts say what is true now. */
  show() {
    const plan = this.#player.describe();
    this.#banner();
    this.#manuscript(plan);
    this.#card(plan);
    this.#marks(plan);
    this.#duel(plan);
  }

  #banner() {
    const field = this.#field;
    const words = this.#words;
    const { round, lastRound, gold, isEnemyTurn } = field;
    this.#hud.banner.show({ round, lastRound, gold, isEnemyTurn, title: `${words.mission} ${field.number}` });
    const isPending = field.attackPending >= 0;
    this.#hud.showEnd({ text: isPending ? words.endAttack : words.endTurn, off: this.isLocked || field.watch.on });
  }

  #manuscript({ figure, place, mode, orders, card }) {
    const { manuscript } = this.#hud;
    const { hints } = this.#words;
    const { watch, isEnemyTurn, campaign } = this.#field;
    if (place) return manuscript.showGround(place, this.#field, figure, this.#note(place, figure));
    if (!figure) {
      const hint = isEnemyTurn ? hints.enemy : watch.on ? watch.text : hints.browse;
      return manuscript.showNothing({ title: campaign, hint });
    }
    manuscript.showFigure(figure, this.#field);
    const hint = mode === 'spell' ? hints.spell : figure.side === 'own' ? '' : hints.foreign;
    const on = card ?? { move: 'move', fight: 'fight', spell: 'spells' }[mode];
    manuscript.showOrders(this.isLocked || watch.on ? [] : orders, on, hint);
  }

  /** What else there is to say about a piece of ground. */
  #note(cell, figure) {
    const field = this.#field;
    const words = this.#words;
    if (field.isFogged(...cell)) return words.fogged;
    const there = field.at(...cell);
    if (there && there !== figure) return words.standsHere(there.name);
    if (!figure || there) return words.free;
    if (field.ground(figure, ...cell)[0] >= CLOSED) return words.noWay(figure.name);
    if (figure.side !== 'own' || !this.#player.choices) return words.free;
    const isNear = this.#player.choices.reachable_cells?.some((c) => key(...c) === key(...cell));
    return (isNear ? words.canReach : words.cannotReach)(figure.name);
  }

  #card({ figure, card }) {
    const player = this.#player;
    const box = this.#hud.card;
    if (card === 'tactic') return box.showTactics(figure.tactic);
    if (card !== 'spells') return box.hide();
    const spells = player.choices.castable_spells.map((spell) => ({ ...spell, icon: signOf(spell.spell_id) }));
    box.showSpells(spells, player.strength, (spell) => player.strengthOf(spell));
  }

  #marks(plan) {
    const { board } = this.#screen.field;
    const { figure, place, hover, aimed } = plan;
    const active = this.#field.attackPending >= 0 && figure ? [figure.x, figure.y] : null;
    const chosen = place ?? (figure && [figure.x, figure.y]);
    board?.show({ ...plan, chosen, active, hover, colour: aimed && colourOf(aimed.spell.spell_id) });
  }

  #duel({ figure, foe }) {
    const { notes } = this.#hud;
    if (!foe) return notes.duel(null);
    const side = (who, value, i) => ({
      name: who.name,
      value: who[value],
      bonus: who.bonus[i],
      ground: this.#field.ground(who, who.x, who.y)[1],
    });
    notes.duel(side(figure, 'ap', 0), side(foe, 'vp', 1));
  }

  /** The tip beside the pointer: what a step onto this cell costs. */
  tip(pointer) {
    const { hover, figure, mode, way, under } = this.#player.describe();
    const isAsked = pointer && hover && mode === 'move' && !under && !this.isLocked;
    if (!isAsked) return this.#hud.notes.tip(null);
    const field = this.#field;
    const words = this.#words;
    const land = field.terrain(...hover);
    const [cost, cover] = field.ground(figure, ...hover);
    const sum = way?.slice(1).reduce((total, cell) => total + field.ground(figure, ...cell)[0], 0);
    this.#hud.notes.tip({
      ...pointer,
      name: land.name,
      value: way ? `${points(sum)} / ${figure.bw}` : '',
      refusal: cost >= CLOSED ? words.closed : way === null && !this.#canReach(hover) ? words.tooFar : '',
      lines: [`${words.movement} ${cost >= CLOSED ? '–' : points(cost)}`, `${words.defense} ${signed(cover)}`],
    });
  }

  #canReach(cell) {
    return this.#player.choices?.reachable_cells?.some((c) => key(...c) === key(...cell));
  }

  /** Badges and small map; once per picture. */
  update(dt) {
    this.#hud.badges.show(this.#spots(), dt);
    this.#map();
  }

  #spots() {
    const screen = this.#screen;
    const { targets, struck } = this.#player.describe();
    const aimedAt = new Set(targets.map((figure) => figure.id));
    const head = new THREE.Vector3();
    const spots = [];
    for (const troop of screen.theatre.troops) {
      const figure = this.#field.figures.get(troop.id);
      if (!figure || !troop.alive.length) continue;
      const { x, y, away, isSeen } = screen.project(troop.head(head));
      if (!isSeen || x < -60 || y < -60 || x > innerWidth + 60 || y > innerHeight + 60) continue;
      const cell = screen.cellAt(away);
      const isStruck = struck.some(([a, b]) => a === troop.cell[0] && b === troop.cell[1]);
      const isTarget = aimedAt.has(troop.id) || isStruck;
      spots.push({
        id: troop.id,
        x,
        y: y - 12 * this.#hud.scale,
        feet: y + cell * 0.45,
        cell,
        look: this.#look(figure, troop),
        isHot: this.pointed === troop.id,
        isTarget,
        faint: away > FAR && !isTarget ? 0.15 : 0,
      });
    }
    return spots;
  }

  #look(figure, troop) {
    const leads = isLeader(figure);
    const leader = this.#field.leader(figure);
    return {
      side: figure.side,
      leads,
      initials: leader ? initials(leader.name) : '',
      weapon: markOf(this.#screen.wardrobe.manner(figure.look)),
      isLed: leads || !!figure.in_command,
      isSpent: !!figure.acted && figure.side === 'own' && !this.#field.isEnemyTurn,
      isChosen: figure.id === this.#player.chosen,
      men: Math.max(0, troop.strength),
      name: figure.name,
    };
  }

  #map() {
    const { theatre, camera } = this.#screen;
    const figures = theatre.troops.map((troop) => {
      const [man] = troop.alive;
      const [x, z] = man ? [man.x, man.z] : troop.cell.map((c) => c * 4 + 2);
      return { x, z, side: troop.side, leads: troop.isLeader, isChosen: troop.id === this.#player.chosen };
    });
    this.#hud.map.show(figures, camera.outline(), this.#hud.scale);
  }
}
