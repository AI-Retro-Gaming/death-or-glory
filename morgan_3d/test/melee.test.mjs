import test from 'node:test';
import assert from 'node:assert/strict';
import { Clock } from '../js/play/clock.js';
import { Melee } from '../js/figures/melee.js';
import { middle } from '../js/figures/posts.js';

const STEP = 0.05;
const move = (at) => ({ at, duration: at + 0.6 });

class Man {
  body = { height: 1.8, size: 1, front: 0 };
  moves = { strike: [move(0.4)], parry: [move(0.2)], hit: [move(0.1)], shoot: [move(0.5)] };
  way = [];
  isDead = false;
  acting = null;
  /** Movements that broke off before their blow had landed. */
  cuts = 0;

  constructor(x, z) {
    Object.assign(this, { x, z, y: null });
  }

  get isWalking() {
    return this.way.length > 0;
  }

  act(move, { late = 0, rate = 1, from = 0 } = {}) {
    if (this.acting && this.acting.time + this.acting.from < this.acting.move.at) this.cuts++;
    this.acting = { move, time: -late, rate, from };
  }

  fall() {
    this.isDead = true;
  }

  /** One step of the way in one step of the clock. */
  step() {
    const { acting } = this;
    if (acting && (acting.time += STEP * acting.rate) + acting.from > acting.move.duration) this.acting = null;
    if (this.way.length) Object.assign(this, this.way.shift());
  }
}

class Troop {
  isHome = false;

  constructor(cell, n, strength, shoots = false) {
    Object.assign(this, { cell, strength, shoots, isLeader: n === 1 });
    this.men = Array.from({ length: n }, (_, i) => new Man(middle(cell[0]) + (i % 3) - 1, middle(cell[1]) + Math.floor(i / 3) - 1)); // prettier-ignore
  }

  get alive() {
    return this.men.filter((man) => !man.isDead);
  }

  get surplus() {
    return Math.max(0, this.alive.length - this.strength);
  }

  home() {
    this.isHome = true;
  }

  turn() {}
  act() {}
}

/** Shows a fight to its end and notes what is seen; `during` looks at every moment of it. */
async function fight(attackers, defenders, lost, during = () => {}) {
  const notes = { clashes: 0, shots: 0, cries: 0, numbers: [] };
  const clock = new Clock();
  const effects = {
    clash: () => notes.clashes++,
    shot: () => notes.shots++,
    fall: () => notes.cries++,
    lost: (troop, number) => notes.numbers.push([troop === attackers ? 'attackers' : 'defenders', number]),
  };
  const melee = new Melee({ posts: { at: () => null, height: () => 0 }, clock, effects });
  let isOver = false;
  melee.fight(attackers, defenders, lost).then(() => (isOver = true));
  while (!isOver && clock.now < 30) {
    [...attackers.men, ...defenders.men].forEach((man) => man.step());
    during();
    clock.tick(STEP);
    await new Promise(setImmediate);
  }
  return { ...notes, isOver, seconds: clock.now };
}

test('the attackers go into the other cell and close round the defenders', async () => {
  const [attackers, defenders] = [new Troop([5, 6], 9, 9), new Troop([5, 5], 9, 9)];
  let ring = null;
  await fight(attackers, defenders, { attacker: 0, defender: 0 }, () => {
    if (attackers.men.some((man) => man.isWalking || Math.hypot(man.x - middle(5), man.z - middle(5)) > 3)) return;
    const angles = attackers.men.map((man) => Math.atan2(man.x - middle(5), man.z - middle(5))).sort((a, b) => a - b);
    const gaps = angles.map((a, i) => (i ? a - angles[i - 1] : a + 2 * Math.PI - angles.at(-1)));
    ring ??= gaps;
  });
  const even = (2 * Math.PI) / 9;
  assert.ok(
    ring.every((gap) => Math.abs(gap - even) < 0.25),
    `an even ring, not ${ring}`,
  );
  assert.ok(attackers.isHome && defenders.isHome);
});

test('as many fall as the game says, and a number says so once for each side', async () => {
  const [attackers, defenders] = [new Troop([5, 6], 9, 7), new Troop([5, 5], 9, 4)];
  const seen = await fight(attackers, defenders, { attacker: 2, defender: 5 });
  assert.deepEqual([attackers.alive.length, defenders.alive.length], [7, 4]);
  assert.deepEqual(seen.numbers.sort(), [['attackers', 2], ['defenders', 5]]); // prettier-ignore
  assert.equal(seen.cries, 7);
  assert.ok(seen.clashes > 6, `${seen.clashes} blows`);
  assert.ok(seen.seconds < 6, `${seen.seconds} s`);
});

test('archers stay where they are and shoot', async () => {
  const [archers, foes] = [new Troop([5, 6], 6, 6, true), new Troop([5, 3], 9, 6)];
  const before = archers.men.map(({ x, z }) => [x, z]);
  const seen = await fight(archers, foes, { attacker: 0, defender: 3 });
  assert.deepEqual(archers.men.map(({ x, z }) => [x, z]), before); // prettier-ignore
  assert.deepEqual([seen.shots, seen.clashes, foes.alive.length], [12, 0, 6]);
});

test('nobody breaks off a blow before it has landed', async () => {
  for (const [n, m] of [
    [9, 9],
    [1, 9],
    [1, 1],
  ]) {
    // prettier-ignore
    const [attackers, defenders] = [new Troop([5, 6], n, n), new Troop([5, 5], m, m)];
    await fight(attackers, defenders, { attacker: 0, defender: 0 });
    const cuts = [...attackers.men, ...defenders.men].reduce((sum, man) => sum + man.cuts, 0);
    assert.equal(cuts, 0, `${n} against ${m}`);
  }
});

const magician = (cell, strength) => {
  const troop = new Troop(cell, 1, strength, true);
  troop.men[0].body.casts = true;
  return troop;
};

test('a magician strikes several from where he stands', async () => {
  const [mage, squad] = [magician([5, 6], 9), new Troop([5, 5], 9, 5)];
  const { x, z } = mage.men[0];
  const seen = await fight(mage, squad, { attacker: 0, defender: 4 });
  assert.deepEqual([mage.men[0].x, mage.men[0].z], [x, z]);
  assert.deepEqual([seen.shots, seen.clashes, squad.alive.length], [6, 0, 5]);
});

test('whoever wounds a magician beside him has run up to him, and the magician goes on casting', async () => {
  const [mage, squad] = [magician([5, 6], 6), new Troop([5, 5], 9, 5)];
  let nearest = Infinity;
  const seen = await fight(mage, squad, { attacker: 3, defender: 4 }, () => {
    for (const man of squad.alive) nearest = Math.min(nearest, Math.hypot(man.x - middle(5), man.z - middle(6)));
  });
  assert.ok(nearest < 2, `${nearest} m`);
  assert.ok(seen.clashes > 0 && seen.shots > 3);
  assert.deepEqual(seen.numbers, [['defenders', 4], ['attackers', 3]]); // prettier-ignore
  assert.ok(mage.isHome && squad.isHome);
});

test('a wounded leader does not fall, but his number is shown', async () => {
  const [leader, squad] = [new Troop([5, 6], 1, 6), new Troop([5, 5], 9, 9)];
  const seen = await fight(leader, squad, { attacker: 3, defender: 0 });
  assert.equal(leader.alive.length, 1);
  assert.deepEqual(seen.numbers, [['attackers', 3]]);
});
