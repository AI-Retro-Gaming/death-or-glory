import { blowsAt, exchange, inTime, isBusy, painOf, reachOf } from './exchange.js';
import { middle } from './posts.js';

/**
 * A fight as it is seen: the attackers run into the other cell and close round the defenders, blows are exchanged, men
 * fall, the rest go back. Who wins has been decided by the game.
 */

const TAU = Math.PI * 2;
const HASTE = 8.6;
/** Seconds between two blows of a man, and of one who fights against many. */
const PACE = 0.8;
/** From one ring to the other and between two who fight alone, metres: as far as their weapons reach, if there is room. */
const REACH = [1.3, 1.9];
const DUEL = [1.6, 2.4];
/** Large ones need more room round them: so much for each metre above a man, and for each metre of a long body. */
const TALL = 1.9;
const GIRTH = 0.32;
const LENGTH = 0.6;
const SHOT_RATE = 1.35;
/** Seconds of the beginning of a blow that are skipped. */
const LEAD = 0.05;

/** How many blows are answered, and how many of these warded off; the others are felt. */
const ANSWERED = 0.8;
const WARDED = 0.62;
/** A spell strikes so many of a squad at once. */
const RAYS = 3;

const wrap = (angle) => angle - Math.round(angle / TAU) * TAU;
const any = (list) => list[Math.floor(Math.random() * list.length)];
const towards = (a, b) => Math.atan2(b.x - a.x, b.z - a.z);
const hurry = (man, way, look = null) => {
  if (!man.held) Object.assign(man, { way: way.map(({ x, z, y = null }) => ({ x, z, y })), haste: HASTE, look });
};

const reach = (men, [least, most]) => Math.min(most, Math.max(least, ...men.map(reachOf)));

const isBeside = ({ cell: [x, y] }, { cell: [u, v] }) => Math.max(Math.abs(x - u), Math.abs(y - v)) === 1;

function nearest(man, others) {
  const distance = (other) => Math.hypot(other.x - man.x, other.z - man.z) + (other.y === man.y ? 0 : 9);
  return others.reduce((best, other) => (!best || distance(other) < distance(best) ? other : best), null);
}

/** n angles round a middle: all the way when there are enough men, else an arc on the side they come from. */
function angles(n, from) {
  if (n === 1) return [from];
  if (n > 4) return Array.from({ length: n }, (_, i) => from + ((i + 0.5) / n) * TAU - Math.PI);
  const width = Math.min(TAU, n * 1.15);
  return Array.from({ length: n }, (_, i) => from + (i / (n - 1)) * width - width / 2);
}

export class Melee {
  /**
   * @param {object} parts
   * @param {import('./posts.js').Posts} parts.posts
   * @param {import('../play/clock.js').Clock} parts.clock
   * @param {object} parts.effects clash(man, foe, delay, exchange), shot(man, foe, delay, move), fall(man, delay, by), lost(troop, number)
   */
  constructor({ posts, clock, effects }) {
    this.posts = posts;
    this.clock = clock;
    this.effects = effects;
  }

  /**
   * Shows a fight. The troops know already how strong they are afterwards (troop.strength).
   * @param {{ attacker: number, defender: number }} lost what the numbers over their heads say
   */
  async fight(attackers, defenders, lost) {
    const [ax, ay] = attackers.cell;
    const [dx, dy] = defenders.cell;
    const from = Math.atan2(ax - dx, ay - dy);
    if (attackers.shoots) return this.#volley(attackers, defenders, from, lost);
    attackers.face = from + Math.PI;
    if (defenders.shoots) this.#shoot(defenders, attackers.alive, 0.1); // once while the others come
    return this.#storm(attackers, defenders, from, lost);
  }

  /** Man against man in the cell of the defenders. */
  async #storm(attackers, defenders, from, lost) {
    this.#close(attackers, defenders, from);
    const there = () => {
      const men = attackers.alive;
      this.#settle(attackers, defenders);
      return men.filter((man) => !man.isWalking).length >= Math.ceil(men.length * 0.7);
    };
    await this.clock.until(there, 1.9);
    await this.#blows(attackers, defenders, lost);
    this.#part(attackers, defenders);
    await this.clock.wait(0.15);
  }

  /** Everybody takes his place for the fight. */
  #close(attackers, defenders, from) {
    for (const man of [...attackers.men, ...defenders.men]) man.isWary = true;
    const site = this.posts.at(...defenders.cell);
    const [x, y] = defenders.cell;
    const centre = { x: middle(x), z: site?.kind === 'throne' ? site.z : middle(y) };
    const [men, foes] = [attackers.alive, defenders.alive];
    const wide = Math.max(0, ...foes.map(({ body }) => Math.max(GIRTH * (body.height - TALL), LENGTH * body.front)));
    if (site?.kind === 'tower') return this.#stormTower(attackers, defenders, site, from);
    if (site?.kind === 'wall') return this.#stormWall(attackers, defenders, site, from);
    const at = (r) => ({ x: centre.x + Math.sin(from) * r, z: centre.z + Math.cos(from) * r });
    if (men.length === 1 && foes.length === 1) {
      this.#send(men[0], [at(reach([...men, ...foes], DUEL) - 0.5 + wide)], from + Math.PI);
      this.#send(foes[0], [at(-0.5)], from);
    } else if (men.length === 1) {
      // one against many: he breaks in and they close round him
      const middleOfAll = at(0.9);
      this.#send(men[0], [middleOfAll], from + Math.PI);
      this.#ring(foes, middleOfAll, (foes.length > 6 ? 1.9 : 1.7) + wide, from + Math.PI, 'in');
    } else if (foes.length === 1) {
      this.#send(foes[0], [centre], from);
      this.#ring(men, centre, (men.length > 6 ? 1.9 : 1.65) + wide, from, 'in');
    } else {
      const inner = Math.max(0.5, (foes.length * 0.74) / TAU);
      this.#ring(foes, centre, inner, from, 'out');
      this.#ring(men, centre, inner + reach(men, REACH) + wide, from, 'in');
    }
  }

  #send(man, way, after) {
    hurry(man, way);
    man.after = after;
  }

  /** Men take places on a ring; those from the left go round the left side, so that no two ways cross. */
  #ring(men, centre, radius, from, look) {
    const side = (man) => wrap(Math.atan2(man.x - centre.x, man.z - centre.z) - from);
    const order = [...men].sort((a, b) => side(a) - side(b));
    const goals = angles(order.length, from).sort((a, b) => wrap(a - from) - wrap(b - from));
    order.forEach((man, i) => {
      const start = from + side(man);
      const turn = wrap(goals[i] - from) - side(man);
      const steps = Math.floor(Math.abs(turn) / 0.55);
      const wide = Math.hypot(man.x - centre.x, man.z - centre.z);
      const outside = Math.max(radius + 0.75, Math.min(radius + 1.5, wide));
      const on = (angle, r) => ({ x: centre.x + Math.sin(angle) * r, z: centre.z + Math.cos(angle) * r });
      const way = Array.from({ length: steps }, (_, k) => on(start + (turn * (k + 1)) / (steps + 1), outside));
      this.#send(man, [...way, on(goals[i], radius)], look === 'out' ? goals[i] : goals[i] + Math.PI);
    });
  }

  /** Four climb up, the others press round the foot. */
  #stormTower(attackers, defenders, site, from) {
    const men = attackers.alive;
    const spots = [[0.95, 0.3], [0.95, -0.3], [0.35, 1.05], [0.35, -1.05]]; // prettier-ignore
    this.#climb(attackers, men.slice(0, 4), site, from, spots, from);
    this.#ring(men.slice(4), site, 2.75, from, 'in');
    const foes = defenders.alive;
    foes.forEach((foe, i) => {
      const angle = from + (i / foes.length) * TAU;
      const r = foes.length === 1 ? 0 : i % 3 === 2 ? 0.28 : 0.62;
      const place = { x: site.x + Math.sin(angle) * r, z: site.z + Math.cos(angle) * r, y: site.h };
      this.#send(foe, [place], angle);
    });
  }

  /** On a wall there is room only before and behind the defenders. */
  #stormWall(attackers, defenders, site, from) {
    const men = attackers.alive;
    const direction = site.along === 'x' ? Math.PI / 2 : 0;
    const spots = [1.44, -1.44, 1.9, -1.9].map((u) => [u, 0]);
    this.#climb(attackers, men.slice(0, 4), site, from, spots, direction);
    this.#ring(men.slice(4), site, 2.3, from, 'in');
    defenders.alive.forEach((foe, i, { length }) => {
      const u = (i - (length - 1) / 2) * Math.min(0.42, 1.9 / length);
      const v = i % 2 ? 0.26 : -0.26;
      const place = { x: site.x + (site.along === 'x' ? u : v), z: site.z + (site.along === 'x' ? v : u), y: site.h };
      this.#send(foe, [place], direction + (u >= 0 ? 0 : Math.PI));
    });
  }

  #climb(attackers, men, site, from, spots, direction) {
    const [sin, cos] = [Math.sin(direction), Math.cos(direction)];
    const start = this.posts.at(...attackers.cell);
    men.forEach((man, i) => {
      const [u, v] = spots[i];
      const goal = { x: site.x + u * sin + v * cos, z: site.z + u * cos - v * sin, y: site.h };
      const level = start?.h && Math.min(start.h, site.h);
      const way = level
        ? [{ x: start.x, z: start.z, y: level }, { x: site.x, z: site.z, y: level }] // prettier-ignore
        : [{ x: site.x + Math.sin(from) * 0.3, z: site.z + Math.cos(from) * 0.3 }];
      this.#send(man, [...way, { x: site.x, z: site.z, y: site.h }, goal], towards(goal, site));
    });
  }

  /** Whoever has arrived turns to where the enemy is. */
  #settle(...troops) {
    for (const man of troops.flatMap((troop) => troop.alive))
      if (!man.isWalking && man.after !== undefined) man.look = man.after;
  }

  /** Blows are exchanged; the dead of both sides are spread over them. */
  async #blows(attackers, defenders, lost) {
    const deaths = this.#plan(attackers, defenders);
    const end = Math.max(1.75, (deaths.at(-1)?.time ?? 0) + 0.3);
    const shown = new Set();
    const tick = 0.08;
    let next = 0.02;
    for (let time = 0; time < end; time += tick) {
      this.#settle(attackers, defenders);
      const lone = [defenders, attackers].find((troop) => troop.alive.length === 1);
      if (time >= next && time < end - 0.5) {
        next = time + PACE * (0.8 + 0.25 * Math.random());
        this.#round(attackers, defenders, lone);
      }
      if (lone) this.#alone(lone.alive[0], (lone === defenders ? attackers : defenders).alive);
      while (deaths.length && deaths[0].time <= time) {
        const { troop } = deaths.shift();
        const isAttacker = troop === attackers;
        this.#kill(troop, isAttacker ? defenders : attackers);
        const number = isAttacker ? lost.attacker : lost.defender;
        if (number && !shown.has(troop)) this.effects.lost(troop, number);
        shown.add(troop);
      }
      await this.clock.wait(tick);
    }
    for (const [troop, number] of [
      [attackers, lost.attacker],
      [defenders, lost.defender],
    ])
      if (number && !shown.has(troop)) this.effects.lost(troop, number); // wounded, but nobody has fallen
  }

  #plan(attackers, defenders) {
    const of = (troop, later) =>
      Array.from({ length: troop.surplus }, (_, i) => ({
        troop,
        time: 0.36 + later + ((i + 0.6 * Math.random()) / troop.surplus) * 1.4,
      }));
    return [...of(defenders, 0), ...of(attackers, 0.2)].sort((a, b) => a.time - b.time);
  }

  #round(attackers, defenders, lone) {
    for (const troop of [attackers, defenders]) {
      if (troop === lone) continue;
      const foes = (troop === attackers ? defenders : attackers).alive;
      for (const man of troop.alive)
        if (!man.isWalking && Math.random() > 0.12) this.#strike(man, nearest(man, foes), Math.random() * 0.5);
    }
  }

  /** One against many turns from one to the next. */
  #alone(man, foes) {
    if (isBusy(man)) return;
    const near = foes.filter((foe) => !foe.isWalking);
    if (!near.length) return;
    const others = near.filter((foe) => foe !== man.foe);
    man.foe = any(others.length ? others : near);
    this.#strike(man, man.foe, 0, 1.7);
  }

  #strike(man, foe, late = 0, rate = 1.15 + Math.random() * 0.2) {
    if (!foe || man.isDead || man.held || isBusy(man)) return;
    man.look = towards(man, foe);
    const answers = !foe.isDead && !foe.held && !isBusy(foe) && Math.random() < ANSWERED;
    const { blow, ward } = exchange(man, foe, answers && Math.random() < WARDED);
    const lands = late + (blow.at - LEAD) / rate;
    man.act(blow, { ...inTime(blow, lands, { rate, lead: LEAD }), foe });
    if (man.body.casts) this.effects.shot(man, foe, lands, blow);
    else this.effects.clash(man, foe, lands, { blow, ward });
    if (!answers) return;
    const answer = ward ?? painOf(foe, blow);
    foe.act(answer, inTime(answer, lands, { rate, lead: LEAD }));
    if (ward) foe.look = towards(foe, man);
  }

  /** One of them falls, and somebody has just hit him. */
  #kill(troop, others) {
    if (!troop.surplus) return;
    const still = troop.alive.filter((man) => !man.isWalking);
    const victim = any(still.length ? still : troop.alive);
    const killer = nearest(victim, others.alive);
    const move = killer && any(blowsAt(victim, killer));
    this.effects.fall(victim, 0, killer, move);
    victim.fall();
    if (!killer || others.isLeader || isBusy(killer)) return;
    killer.look = towards(killer, victim);
    killer.act(move, { ...inTime(move, 0.16, { rate: 1.4, lead: LEAD }), foe: victim });
  }

  /** It is over: whoever was missed falls now, the others go back. */
  #part(attackers, defenders) {
    for (const troop of [attackers, defenders]) {
      for (const man of troop.alive.slice(0, troop.surplus)) {
        man.fall();
        this.effects.fall(man);
      }
      for (const man of troop.men) Object.assign(man, { haste: 0, after: undefined, foe: null, isWary: false });
      if (troop.alive.length) troop.home();
    }
    const site = this.posts.at(...defenders.cell);
    if (!site?.h || this.posts.height(...attackers.cell)) return;
    // down from the wall first
    const down = [site.h, null].map((y) => ({ x: site.x, z: site.z, y }));
    for (const man of attackers.alive) if (man.y) man.way = [...down, ...man.way.slice(-1)];
  }

  #shoot(troop, foes, late) {
    for (const man of troop.alive) {
      const foe = any(foes);
      if (!foe || !man.moves.shoot) continue;
      const move = any(man.moves.shoot);
      const wait = late + Math.random() * 0.3;
      man.look = towards(man, foe);
      man.act(move, { late: wait * SHOT_RATE, rate: SHOT_RATE });
      const aims = man.body.casts ? [foe, ...foes.filter((other) => other !== foe).slice(0, RAYS - 1)] : [foe];
      for (const aim of aims) this.effects.shot(man, aim, wait + move.at / SHOT_RATE, move);
    }
  }

  /**
   * Archers, guns and magicians stay where they are and shoot twice; whoever can shoots back. Those beside them who
   * cannot, but have struck somebody, run up to them after the first shots.
   */
  async #volley(attackers, defenders, from, lost) {
    attackers.turn(from + Math.PI);
    for (const man of defenders.alive) man.look = from;
    const flies = Math.max(...attackers.alive[0].moves.shoot.map(({ at }) => at)) / SHOT_RATE;
    const fall = (troop, share = 1) => {
      for (let i = 0, n = Math.ceil(troop.surplus * share); i < n; i++) {
        const man = any(troop.alive);
        man.fall(i * 0.1);
        this.effects.fall(man, i * 0.1);
      }
    };
    await this.clock.wait(0.2);
    this.#shoot(attackers, defenders.alive, 0);
    await this.clock.wait(flies + 0.45);
    if (defenders.isLeader) defenders.act('hit', { spread: 0.2 });
    else fall(defenders, 0.5);
    if (lost.defender) this.effects.lost(defenders, lost.defender);
    if (lost.attacker && !defenders.shoots && defenders.alive.length && isBeside(attackers, defenders)) {
      return this.#storm(defenders, attackers, from + Math.PI, { attacker: 0, defender: lost.attacker });
    }
    if (defenders.alive.length) {
      this.#shoot(attackers, defenders.alive, 0.1);
      if (defenders.shoots) this.#shoot(defenders, attackers.alive, 0.15);
      await this.clock.wait(flies + 0.6);
    }
    fall(defenders);
    if (lost.attacker) this.effects.lost(attackers, lost.attacker);
    fall(attackers);
    await this.clock.wait(0.35);
    for (const troop of [attackers, defenders]) if (troop.alive.length) troop.home();
  }
}
