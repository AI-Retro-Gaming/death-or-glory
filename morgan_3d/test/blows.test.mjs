import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import './three.mjs';

const { Blows } = await import('../js/scene/blows.js');
const { Wounds } = await import('../js/scene/wounds.js');
const { Clock } = await import('../js/play/clock.js');
const { harmOf, hasSteel, mannerOf } = await import('../js/figures/manners.js');
const { figures, looks } = JSON.parse(fs.readFileSync(new URL('../data/looks.json', import.meta.url)));

const STEP = 0.05;
const PARTS = ['head', 'right', 'left', 'right leg', 'left leg', 'upper'];

/** Somebody dressed in a look, as far as a blow asks for him; notes what happens to him. */
function one(name, more = {}) {
  const look = looks[name];
  const figure = figures[look.figure];
  const place = (out) => out.set(0, 1.2, 0);
  const man = { x: 0, z: 0, party: { look: name }, lost: [], stains: {}, ...more };
  man.body = {
    height: 1.8,
    steel: hasSteel(look),
    harm: harmOf(look, mannerOf(look, figure)),
    blood: figure.blood ?? 'red',
    parts: figure.family === 'man' ? PARTS : [],
    chest: place,
    wound: place,
    anywhere: place,
    stain: (what, much) => (man.stains[what] = (man.stains[what] ?? 0) + much),
    sever: (part) => man.lost.push(part),
    lose: (part) => man.lost.push(part),
  };
  return man;
}

/** Blows and wounds that note what is to be seen. */
function open(areShown = true) {
  const seen = [];
  const note = (kind) => (...what) => void seen.push([kind, ...what]); // prettier-ignore
  const clock = new Clock();
  const effects = { clash: note('sparks'), shot: () => 0 };
  for (const kind of ['hit', 'bleed', 'pool', 'burst', 'breathe']) effects[kind] = note(kind);
  const wounds = Object.assign(new Wounds({ clock, effects, posts: () => ({}) }), { areShown });
  const blows = new Blows({ clock, effects, wounds, posts: () => ({}), sounds: { make: async () => {} } });
  /** Lets the clock run for so many seconds. */
  const wait = async (seconds) => {
    for (let time = 0; time < seconds; time += STEP) {
      clock.tick(STEP);
      await new Promise((resolve) => setImmediate(resolve));
    }
  };
  const count = (wanted) => seen.filter(([kind]) => kind === wanted).length;
  return { blows, wounds, seen, wait, count, kinds: () => [...new Set(seen.map(([kind]) => kind))].sort() };
}

/** What is seen of many blows of one at another. */
function struck(man, foe) {
  const { blows, kinds } = open();
  for (let i = 0; i < 60; i++) blows.clash(one(man), one(foe), 0);
  return kinds();
}

/** What so many lose who die of a kind of harm. */
function lost(harm, more) {
  const { wounds } = open();
  const men = Array.from({ length: 120 }, () => one('oa0', { hurt: { way: { x: 1, z: 0 }, harm }, ...more }));
  men.forEach((man) => wounds.die(man));
  return men.map((man) => man.lost);
}

test('sparks fly only where steel meets steel', () => {
  assert.deepEqual(struck('ol0', 'ol18'), ['hit', 'sparks'], 'a sword and an axe');
  assert.deepEqual(struck('ol0', 'ol12'), ['hit'], 'a sword and the staff of a magician');
  assert.deepEqual(struck('ol24', 'ol0'), ['hit'], 'the knife of an archer');
});

test('a blow that lands draws the blood of who is struck, and it sticks to both', () => {
  const { blows, seen } = open();
  const [man, foe] = [one('ol0', { x: -2 }), one('el2')];
  while (!seen.some(([kind]) => kind === 'hit')) blows.clash(man, foe, 0);
  const [, , how] = seen.find(([kind]) => kind === 'hit');
  assert.equal(how.blood, 'dark', 'a ghoul');
  assert.deepEqual(how.way, { x: 1, z: 0 }, 'away from who strikes');
  assert.ok(foe.stains.dark > man.stains.dark && man.stains.dark > 0);
});

test('who dies bleeds until his heart stands still, and a pool spreads', async () => {
  const { blows, seen, wait, count } = open();
  blows.fall(one('oa0'), 0.2);
  assert.equal(seen.length, 0, 'not before he falls');
  await wait(3);
  assert.deepEqual([count('bleed'), count('pool')], [6, 1]);
});

test('what an end costs depends on the harm: edges cut parts off, a mace breaks the skull, an explosion all', () => {
  const kinds = (harm, more) => [...new Set(lost(harm, more).flat())].sort();
  assert.deepEqual(kinds('cut'), [...PARTS].sort());
  assert.deepEqual(kinds('cleave'), [...PARTS].sort());
  assert.deepEqual(kinds('crush'), ['head']);
  assert.deepEqual(Math.max(...lost('blast').map((parts) => parts.length)), 5);
  for (const harm of ['pierce', 'burn', 'shock', 'frost', 'acid', null]) assert.deepEqual(kinds(harm), [], harm);
  assert.deepEqual(kinds('blast', { isHero: true }), [], 'a hero of the player');
});

test('the weapon tells the harm', () => {
  const harm = (name) => one(name).body.harm;
  assert.deepEqual(['ol0', 'ol18', 'ol12'].map(harm), ['cut', 'cleave', 'crush']);
  const { blows } = open();
  const foe = one('ol0');
  blows.clash(one('ol18', { x: 2 }), foe, 0);
  assert.deepEqual(foe.hurt, { way: { x: -1, z: 0 }, harm: 'cleave', heavy: false });
});

test('who burns is covered with embers, then with soot, and smokes; he does not bleed', async () => {
  const { wounds, wait, kinds, seen } = open();
  const man = one('oa0', { hurt: { way: { x: 1, z: 0 }, harm: 'burn' } });
  void wounds.die(man);
  await wait(8);
  assert.deepEqual(kinds(), ['breathe']);
  assert.deepEqual([...new Set(seen.map(([, kind]) => kind))], ['flames', 'smoke']);
  assert.deepEqual(Object.keys(man.stains), ['embers', 'soot']);
});

test('without wounds nothing bleeds, burns or comes off', async () => {
  const { blows, wounds, wait, seen, kinds } = open(false);
  const men = ['cut', 'cleave', 'crush', 'blast', 'burn'].map((harm) =>
    one('oa0', { hurt: { way: { x: 1, z: 0 }, harm } }),
  );
  men.forEach((man) => (blows.hurt(man), blows.fall(man), void wounds.mark(man, man.hurt.harm)));
  for (let i = 0; i < 20; i++) blows.clash(one('ol24'), one('ol0'), 0);
  await wait(3);
  assert.deepEqual(kinds(), ['hit']);
  assert.ok(seen.every(([, , { blood }]) => blood === null));
  assert.ok(men.every((man) => !man.lost.length && !Object.keys(man.stains).length));
});
