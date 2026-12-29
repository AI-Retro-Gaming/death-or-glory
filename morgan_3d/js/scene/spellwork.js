import * as THREE from 'three';
import { direction } from './wounds.js';

/** Spells whose caster lifts the staff high, and so takes longer. */
const GREAT = new Set([0, 3, 4, 6, 9, 10, 15, 16, 17]);
/** The caster is seen to act so much faster than the movement was made. */
const HASTE = 1.2;
/** Longest time until a spell is over, seconds. */
const LONGEST = 6;
/** A spell with more force than this, of 1, throws men through the air. */
const THROWN = 0.5;

/** A spell as it is seen: the caster's gesture, the effect, and what it does to those it strikes. */
export class Spellwork {
  #theatre;
  #clock;
  #effects;
  #sounds;

  constructor(theatre, { clock, effects, sounds }) {
    this.#theatre = theatre;
    this.#clock = clock;
    this.#effects = effects;
    this.#sounds = sounds;
  }

  /** @param {object} event the event "spell" of the game */
  async cast({ caster_id, spell_id, spell, st = 1, tx, ty, cells, affected }) {
    const theatre = this.#theatre;
    const caster = theatre.troop(caster_id);
    const to = theatre.spot([tx, ty]);
    const from = caster ? await this.#gesture(caster, to, GREAT.has(spell_id)) : to.clone().setY(to.y + 6);
    void this.#sounds.make('spell', to, { spell: spell_id, own: spell?.sound || undefined });
    const waiting = new Map(affected.map((change) => [change.id, change]));
    const struck = cells.map((cell) => theatre.spot(cell));
    const hit = (index, how) => this.#strike(cells[index], struck[index], waiting, how ?? {});
    const over = this.#effects.spell(spell_id, { strength: st, from, to, cells: struck, hit });
    let isOver = false;
    over.then(() => (isOver = true));
    await this.#clock.until(() => isOver, LONGEST);
    for (const change of waiting.values()) this.#change(theatre.troop(change.id), change); // whom no hit was told for
  }

  /** The caster turns to the place and lets the spell go; returns from where. */
  async #gesture(caster, to, isGreat) {
    const [man] = caster.alive;
    if (!man) return to;
    if (Math.hypot(to.x - man.x, to.z - man.z) > 0.5) man.look = Math.atan2(to.x - man.x, to.z - man.z);
    const [move] = man.moves[isGreat ? 'great' : 'cast'];
    man.act(move, { rate: HASTE });
    await this.#clock.wait(move.at / HASTE);
    this.#clock.wait(0.8).then(() => (man.look = null));
    return man.body.source(move.source, new THREE.Vector3());
  }

  #strike([x, y], point, waiting, { from, throws = 0, harm = null }) {
    const troop = this.#theatre.at(x, y);
    const change = troop && waiting.get(troop.id);
    if (!change) return;
    waiting.delete(troop.id);
    const isThrown = throws > THROWN;
    for (const man of troop.alive) man.hurt = { harm, way: direction(from ?? point, man), heavy: isThrown };
    this.#change(troop, change, isThrown);
  }

  #change(troop, change, isThrown = false) {
    if (!troop) return;
    if ('le' in change) {
      const isHurt = change.le < troop.strength;
      this.#theatre.strengthen(troop, change.le);
      if (!isHurt) return;
      troop.act(isThrown ? 'blown' : 'hit', { spread: 0.12 });
      for (const man of troop.alive) void this.#theatre.wounds.mark(man, man.hurt?.harm);
    } else if ('status' in change) {
      for (const man of troop.alive) man.dazed = true;
    }
  }
}
