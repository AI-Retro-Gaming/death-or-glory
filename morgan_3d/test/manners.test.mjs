import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { isAxeWork, mannerOf, movesOf, shotOf, sideArmsOf } from '../js/figures/manners.js';

const { figures, looks } = JSON.parse(readFileSync(new URL('../data/looks.json', import.meta.url)));
const manner = (name) => mannerOf(looks[name], figures[looks[name].figure]);

test('a figure holds its weapon as the weapon asks', () => {
  assert.equal(manner('ol26'), 'spear', 'a royal spear');
  assert.equal(manner('ol33'), 'shield', 'a mace and a shield');
  assert.equal(manner('ol34'), 'warden', 'a long torch, the shield at the side');
  assert.equal(manner('ol11'), 'driver', 'the jester stands in his cart');
  assert.equal(manner('el52'), 'pike', 'a spear in one hand, the shield on the other arm');
  assert.equal(manner('ol19'), 'pair', 'an axe and a staff');
});

test('an edge on a long shaft is swung, and whoever talks stands the shaft beside him', () => {
  const clips = new Proxy({}, { get: () => ({ duration: 1, loop: true }) });
  const clip = (name, role) => movesOf(manner(name), clips)[role][0].clip;
  for (const name of ['el14', 'oa34']) assert.equal(clip(name, 'strike'), 'two_smash', name);
  for (const name of ['el14', 'oa34', 'oa7', 'ea20', 'oa16']) assert.equal(clip(name, 'talk'), 'staff_talk', name);
  for (const name of ['ol0', 'ol18']) assert.equal(clip(name, 'talk'), 'talk_armed', name);
});

test('a gun strikes, wards and waits like an axe, and only then', () => {
  const clips = new Proxy({}, { get: () => ({ duration: 1, loop: true }) });
  for (const name of ['aim', 'tube']) {
    const moves = movesOf(name, clips);
    for (const role of ['ready', 'strike', 'parry', 'hit'])
      assert.ok(
        moves[role].every(({ clip }) => isAxeWork(clip)),
        `${name} ${role}`,
      );
    for (const role of ['stand', 'run', 'shoot'])
      assert.ok(!moves[role].some(({ clip }) => isAxeWork(clip)), `${name} ${role}`);
  }
});

test('nobody talks from behind a shield, and it stays on the arm in a spell', () => {
  const clips = new Proxy({}, { get: () => ({ duration: 1, loop: true }) });
  const clip = (name, role) => movesOf(manner(name), clips)[role][0].clip;
  for (const [name, still] of Object.entries({ ol33: 'shield_idle', el52: 'pike_idle', ea16: 'pike_idle' })) {
    assert.equal(clip(name, 'talk'), still, name);
    for (const role of ['cast', 'great']) assert.equal(clip(name, role), 'shield_cast', name);
    assert.equal(clip(name, 'dazed'), 'shield_blind', name);
  }
});

test('whoever a storm throws on the ground gets up again, and nobody who is dead', () => {
  const clips = new Proxy({}, { get: () => ({ duration: 1, loop: false }) });
  assert.equal(movesOf('sword', clips).blown[0].then.clip, 'rise');
  assert.equal(movesOf('sword', clips).flung[0].then, undefined);
  for (const kind of ['rider', 'hover', 'beast']) assert.equal(movesOf(kind, clips, clips).blown[0].then, undefined);
});

test('whoever wears a robe falls on his back', () => {
  const lies = (clip) => (clip.startsWith('die_h') ? 'face' : 'back');
  const clips = new Proxy({}, { get: (_, clip) => ({ duration: 1, loop: true, lies: lies(clip) }) });
  const falls = (manner, isRobed) => movesOf(manner, clips, null, isRobed).death.map(({ clip }) => clip);
  for (const name of ['sword', 'axe', 'mage']) {
    const [all, robed] = [false, true].map((isRobed) => falls(name, isRobed));
    assert.deepEqual(all.filter((clip) => !robed.includes(clip)), ['die_high', 'die_high_b'], name); // prettier-ignore
  }
});

test('whoever knows magic fights with it, and nobody else', () => {
  const clips = new Proxy({}, { get: () => ({ duration: 1, loop: true }) });
  const shot = (name) => shotOf(looks[name], manner(name));
  const strike = (name) => movesOf(manner(name), clips).strike[0].clip;
  for (const name of ['ol6', 'ol7', 'ol8', 'ol9', 'ol12', 'ol16', 'el13', 'el18', 'el29', 'el43']) {
    assert.match(strike(name), /cast/, name);
    assert.equal(shot(name), 'spark', name);
  }
  for (const name of ['ol11', 'ol34', 'el50']) assert.equal(shot(name), 'flame', name);
  // the warlord and the madman have a staff in the left hand but no magic; monks fight with theirs
  for (const name of ['ol0', 'ol10', 'ol19', 'oa16']) {
    assert.doesNotMatch(strike(name), /cast/, name);
    assert.equal(shot(name), null, name);
  }
});

test('an archer has a knife for whoever comes near, and an arrow for the others', () => {
  const clips = new Proxy({}, { get: () => ({ duration: 1, loop: true }) });
  const [knife, arrow] = sideArmsOf(manner('oa1'));
  const { ready, strike, parry, shoot, stand } = movesOf(manner('oa1'), clips);
  for (const { clip } of [...ready, ...strike, ...parry]) assert.ok(knife.drawn.includes(clip), clip);
  for (const { clip } of parry) assert.ok(clip.startsWith('bow_'), 'he wards with the knife, not with the bow');
  for (const { clip } of [...shoot, ...stand]) assert.ok(!knife.drawn.includes(clip), clip);
  assert.equal(arrow.joint, 'arrow');
  assert.deepEqual(sideArmsOf(manner('ol0')), []);
});

test('every look has all the moves of its manner', () => {
  const clips = new Proxy({}, { get: () => ({ duration: 1, loop: true }) });
  for (const name of Object.keys(looks).filter((n) => looks[n].figure)) {
    const moves = movesOf(manner(name), clips);
    for (const role of ['stand', 'run', 'strike', 'parry', 'hit', 'death'])
      assert.ok(moves[role]?.[0].clip, `${name}: ${role}`);
  }
});
