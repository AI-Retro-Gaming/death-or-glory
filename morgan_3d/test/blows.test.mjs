import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import './three.mjs';

const { Vector3 } = await import('three');
const { Blows } = await import('../js/scene/blows.js');
const { Wounds } = await import('../js/scene/wounds.js');
const { Clock } = await import('../js/play/clock.js');
const { harmOf, hasSteel, mannerOf } = await import('../js/figures/manners.js');
const { figures, looks } = JSON.parse(fs.readFileSync(new URL('../data/looks.json', import.meta.url)));

const STEP = 0.05;
const PARTS = ['head', 'right', 'left', 'right leg', 'left leg', 'upper'];
const CUT = { blow: { clip: 'blade_slash', line: 'left' } };

/** Somebody dressed in a look, as far as a blow asks for him; notes what happens to him. */
function one(name, more = {}) {
  const look = looks[name];
  const figure = figures[look.figure];
  const place = (out) => out.set(0, 1.2, 0);
  const man = { x: 0, z: 0, height: () => 0, party: { look: name }, lost: [], stains: {}, ...more };
  man.body = {
    height: 1.8,
    size: 0.9,
    steel: hasSteel(look),
    harm: harmOf(look, mannerOf(look, figure), figure.burns),
    blood: figure.blood ?? 'red',
    parts: figure.family === 'man' ? PARTS : [],
    chest: place,
    wound: place,
    anywhere: place,
    edges: () => [new Vector3(0, 1.3, 0.4)],
    struck: ([edge]) => ({ place: { region: 'body' }, at: place(new Vector3()), edge }),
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
  const effects = { clash: note('sparks'), shot: (...what) => (note('shot')(...what), 0) };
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
  for (let i = 0; i < 60; i++) blows.clash(one(man), one(foe), 0, CUT);
  return kinds();
}

/** What so many lose who die of a kind of harm. */
function lost(harm, more) {
  const { wounds } = open();
  const men = Array.from({ length: 1000 }, () => one('oa0', { hurt: { way: { x: 1, z: 0 }, harm }, ...more }));
  men.forEach((man) => wounds.die(man));
  return men.map((man) => man.lost);
}

test('a blow that gets through draws blood from his skin, however far away the other one stands', () => {
  const { blows, seen } = open();
  const [man, foe] = [one('ol0', { z: 2 }), one('ol12')];
  for (let i = 0; i < 20; i++) blows.clash(man, foe, 0, CUT);
  for (const [kind, at] of seen) assert.ok(kind === 'hit' && at.z > 0.1 && at.z < 0.3, `${kind} at ${at.z}`);
});

test('he bleeds where the weapon is when the blow lands, also if he falls in that moment', async () => {
  const { blows, seen, wait } = open();
  const [rat, foe] = [one('ea7', { z: 1 }), one('oa0')];
  let edge = 2;
  rat.body.edges = () => [new Vector3(0, edge, 0.5)];
  const knee = { region: 'leg', joint: 7 };
  const at = new Vector3(0, 0.5, 0);
  foe.body.struck = ([{ y }]) => (y < 1 ? { place: knee, at, edge: new Vector3(0, y, 0.5) } : assert.fail('too early'));
  const bleeds = [];
  foe.body.wound = (out, ...where) => (where.length && bleeds.push(where[0] ?? where[1]), out);
  void blows.clash(rat, foe, 0.3, { blow: { clip: 'attack', line: 'low' } });
  await wait(0.1);
  edge = 0.55;
  blows.fall(foe);
  await wait(1);
  assert.equal(foe.hurt.place, knee);
  assert.ok(bleeds.length > 3 && bleeds.every((place) => place === knee));
  const [, skin] = seen.find(([kind]) => kind === 'hit');
  assert.deepEqual(
    [skin.x, skin.y].map((metres) => +metres.toFixed(2)),
    [0, 0.55],
  );
});

test('sparks fly only where steel meets steel', () => {
  assert.deepEqual(struck('ol0', 'ol18'), ['hit', 'sparks'], 'a sword and an axe');
  assert.deepEqual(struck('ol0', 'ol12'), ['hit'], 'a sword and the staff of a magician');
  assert.deepEqual(struck('ol24', 'ol0'), ['hit'], 'the knife of an archer');
});

test('a blow that is warded off draws no blood, and steel rings where the weapons meet', () => {
  const ward = { line: 'left' };
  const { blows, seen } = open();
  const foe = one('oa0', { z: 2, height: () => 3 });
  const blow = { line: 'left', meets: [0.5, 1.4, 0.7] };
  for (let i = 0; i < 20; i++) blows.clash(one('ol0'), foe, 0, { blow, ward });
  assert.deepEqual([...new Set(seen.map(([kind]) => kind))], ['sparks']);
  const [[, { x, y, z }]] = seen;
  const { size } = foe.body;
  for (const [a, b] of [[x, -0.5 * size], [y, 3 + 1.4 * size], [z, 2 - 0.7 * size]]) assert.ok(Math.abs(a - b) < 1e-9); // prettier-ignore
  const { blows: others, kinds } = open();
  for (let i = 0; i < 20; i++) others.clash(one('ol0'), one('ol12'), 0, { blow, ward });
  assert.deepEqual(kinds(), [], 'a staff only stops it');
});

test('who still walks when a blow is begun has the sparks where he stands when it lands', async () => {
  const { blows, seen, wait } = open();
  const [man, foe] = [one('ol0'), one('oa0', { z: 5 })];
  void blows.clash(man, foe, 0.4, { blow: { meets: [0, 1.4, 0.7] }, ward: {} });
  foe.z = 2;
  await wait(0.2);
  assert.equal(seen.length, 0, 'not before it lands');
  await wait(0.4);
  assert.ok(Math.abs(seen[0][1].z - (2 - 0.7 * foe.body.size)) < 1e-9);
});

test('a blow that lands draws the blood of who is struck, and it sticks to both', () => {
  const { blows, seen } = open();
  const [man, foe] = [one('ol0', { x: -2 }), one('el2')];
  while (!seen.some(([kind]) => kind === 'hit')) blows.clash(man, foe, 0, CUT);
  const [, , how] = seen.find(([kind]) => kind === 'hit');
  assert.equal(how.blood, 'dark', 'a ghoul');
  assert.deepEqual(how.way, { x: 1, z: 0 }, 'away from who strikes');
  assert.ok(foe.stains.dark > man.stains.dark && man.stains.dark > 0);
});

test('a spell that is warded off bursts before the chest and harms nobody', async () => {
  const shots = [];
  const { blows, wait, seen } = open();
  const [mage, foe] = [one('ol9', { z: 2.4 }), one('oa0')];
  mage.body.shoots = 'spark';
  mage.body.source = (name, out) => out.set(0, 1.6, 1.8);
  for (const isStopped of [false, true]) {
    void blows.shot(mage, foe, 0, { source: 'tip' }, { misses: false, isStopped });
    await wait(0.2);
    shots.push(foe.hurt);
    foe.hurt = null;
  }
  assert.equal(shots[0].harm, 'shock');
  assert.equal(shots[1], null);
  const [through, stopped] = seen.filter(([kind]) => kind === 'shot').map(([, , , to]) => to.z);
  assert.ok(through === 0 && stopped > 0.4 && stopped < 0.7, `${through}, ${stopped}`);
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

test('only what is near the wound comes off', () => {
  const kinds = (harm, region) =>
    [...new Set(lost(harm, { hurt: { way: { x: 1, z: 0 }, harm, place: { region } } }).flat())].sort();
  assert.deepEqual(kinds('cut', 'head'), ['head']);
  assert.deepEqual(kinds('cleave', 'body'), ['left', 'right', 'upper']);
  assert.deepEqual(kinds('cut', 'leg'), ['left leg', 'right leg']);
  assert.deepEqual([kinds('crush', 'head'), kinds('crush', 'leg')], [['head'], []]);
  const share = (region) =>
    lost('cut', { hurt: { harm: 'cut', place: { region } } }).filter(({ length }) => length).length;
  for (const region of ['head', 'body', 'leg', undefined]) assert.ok(Math.abs(share(region) - 540) < 80, `${region}`);
});

test('the weapon tells the harm', () => {
  const harm = (name) => one(name).body.harm;
  assert.deepEqual(['ol0', 'ol18', 'ol12'].map(harm), ['cut', 'cleave', 'crush']);
  assert.deepEqual(['oa18', 'ea1', 'ea32'].map(harm), ['burn', 'burn', 'burn'], 'spirits of fire');
  const { blows } = open();
  const foe = one('ol0');
  blows.fall(foe, 0, one('ol18', { x: 2 }), { line: 'high' });
  assert.deepEqual(foe.hurt, { way: { x: -1, z: 0 }, harm: 'cleave', heavy: false, line: 'high' });
  blows.fall(foe, 0, one('ol0', { x: 2 }), { isThrust: true });
  assert.equal(foe.hurt.harm, 'pierce', 'the point of a sword');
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
  for (let i = 0; i < 20; i++) blows.clash(one('ol24'), one('ol0'), 0, CUT);
  await wait(3);
  assert.deepEqual(kinds(), ['hit']);
  assert.ok(seen.every(([, , { blood }]) => blood === null));
  assert.ok(men.every((man) => !man.lost.length && !Object.keys(man.stains).length));
});
