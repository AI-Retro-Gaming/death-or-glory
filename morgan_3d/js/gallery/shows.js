import { bearer, isLeader } from './catalogue.js';
import { MIDDLE, area, battle, figure, ground, land, plainTile, round } from './showground.js';

const [X, Y] = MIDDLE;
const HERO = { id: 1, cell: MIDDLE };
const FOE = { id: 2, cell: [X + 1, Y], look: 'ea0' };
const CASTER = { id: 1, cell: [X - 5, Y], look: 'ol9', isLeader: true };
const WHOLE = 9;
/** From here one sees somebody walk around, and two who fight. */
const AROUND = { cell: [X + 1, Y + 1], height: 0.5, distance: 24, tilt: 24 };
const AT_BOTH = { cell: [X + 0.5, Y], height: 0.9, distance: 14, tilt: 17 };
/** After something has happened everybody is there again, seconds. */
const PAUSE = 1.2;
/** Spells for one's own men. */
const KIND = new Set([1, 9, 11]);
const HOLDS = { 7: 'stunned', 11: 'shielded', 14: 'stunned' };

/** Figures alone, with the weapon they carry. */
export class FigureShow {
  acts = ['walk', 'fight', 'rest', 'fall'];
  isOnOpenGround = true;

  constructor(stage, item, choice) {
    Object.assign(this, { stage, choice });
    this.look = item.id;
    if (item.kind === 'weapon') {
      this.look = `weapon ${item.id}`;
      stage.wardrobe.looks.looks[this.look] = bearer(item.id);
    }
    this.isLeader = item.kind === 'weapon' || isLeader(item.id);
  }

  get #hero() {
    const { side, men, life } = this.choice;
    return figure({ ...HERO, look: this.look, side, isLeader: this.isLeader, strength: this.isLeader ? life : men });
  }

  async open(step) {
    const { stage, choice } = this;
    await stage.land(ground(choice.set, plainTile(choice.tiles)), step);
    await stage.people([this.#hero]);
    this.#face(0.35);
    stage.screen.camera.stand(this.#view, true);
  }

  get #view() {
    return { cell: MIDDLE, height: 0.9, distance: this.isLeader ? 6 : 9, tilt: 14 };
  }

  /** Who stands turns to the one who looks. */
  #face(angle) {
    this.stage.screen.theatre.troop(HERO.id).face = angle;
  }

  async act(name) {
    const { stage } = this;
    const { camera } = stage.screen;
    const hero = this.#hero;
    if (name === 'walk') {
      camera.stand(AROUND);
      await stage.play({ type: 'move', eid: hero.id, path: round(MIDDLE) });
      return camera.stand(this.#view);
    }
    if (name === 'rest') return stage.play({ type: 'rest', eid: hero.id, healed: [{ id: hero.id, le: hero.le }] });
    if (name === 'fight') {
      camera.stand(AT_BOTH);
      const foe = figure({ ...FOE, side: hero.side === 'enemy' ? 'own' : 'enemy' });
      await stage.people([hero, foe]);
      await stage.play(battle(hero, foe, { attacker: Math.min(2, hero.le - 1), defender: 5 }));
    } else await stage.play({ type: 'death', eid: hero.id });
    await stage.wait(PAUSE);
    await stage.people([hero]);
    this.#face(0.35);
    camera.stand(this.#view);
  }
}

/** A spell on a troop and those around it. */
export class SpellShow {
  acts = ['cast'];
  isOnOpenGround = true;

  constructor(stage, item, choice, { spells }) {
    Object.assign(this, { stage, choice });
    this.spell = spells.find(({ id }) => id === +item.id);
  }

  get strengths() {
    return this.spell.rings.length;
  }

  get #cells() {
    return area(MIDDLE, this.spell.rings[Math.min(this.choice.strength, this.strengths) - 1]);
  }

  #targets() {
    const isKind = KIND.has(this.spell.id);
    return this.#cells
      .filter(([x, y]) => (x + y) % 2 === (X + Y) % 2)
      .map((cell, i) =>
        figure({ id: 10 + i, look: 'ea0', side: isKind ? 'own' : 'enemy', cell, strength: isKind ? 4 : WHOLE }),
      );
  }

  async open(step) {
    const { stage, choice } = this;
    await stage.land(ground(choice.set, plainTile(choice.tiles)), step);
    await stage.people([figure(CASTER), ...this.#targets()]);
    stage.screen.camera.stand({ cell: [X - 1, Y], height: 1, distance: 34, tilt: 30 }, true);
  }

  async act() {
    const { stage, spell, choice } = this;
    const people = [figure(CASTER), ...this.#targets()];
    await stage.people(people);
    const status = HOLDS[spell.id];
    const after = KIND.has(spell.id) ? WHOLE : 3;
    const affected = people.slice(1).map(({ id }) => (status ? { id, status } : { id, le: after }));
    const [tx, ty] = MIDDLE;
    const st = Math.min(choice.strength, this.strengths);
    await stage.play({ type: 'spell', caster_id: CASTER.id, spell_id: spell.id, st, tx, ty, cells: this.#cells, affected }); // prettier-ignore
    await stage.wait(PAUSE);
    await stage.people(people);
  }
}

/** A whole battlefield, with those who stand on it; seen from above, or from near the cell `at`. */
export class LandShow {
  acts = ['above'];

  /** @param {object} land { set, width, height, tiles, light?, figures?, at? } */
  constructor(stage, land) {
    Object.assign(this, { stage, land });
  }

  async open(step) {
    const isNew = await this.stage.land(land(this.land), step);
    await this.stage.people((this.land.figures ?? []).map(figure));
    if (!isNew) return;
    const { camera } = this.stage.screen;
    if (this.land.at) camera.stand({ cell: this.land.at, height: 1, distance: 30, tilt: 34 }, true);
    else camera.overview();
  }

  act() {
    this.stage.screen.camera.overview();
  }
}

/** Something that stands on a land, where the missions have it. */
export class ThingShow {
  #at = 0;

  constructor(stage, item, choice, { things, lands }) {
    Object.assign(this, { stage, lands });
    this.places = things.find(({ id }) => id === item.id).places;
    this.acts = this.places.length > 1 ? ['other'] : [];
  }

  async open(step) {
    const { stage, lands } = this;
    const [level, ...cell] = this.places[this.#at];
    const found = lands.find((each) => each.level === level);
    await stage.land(land({ ...found, id: level }), step);
    await stage.people([]);
    stage.screen.camera.stand({ cell, height: 1, distance: 28, tilt: 26, yaw: 0.3 }, true);
  }

  act() {
    this.#at = (this.#at + 1) % this.places.length;
  }
}
