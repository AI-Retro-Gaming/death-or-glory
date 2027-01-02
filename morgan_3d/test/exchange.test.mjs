import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import {
  NEAR,
  exchange,
  failing,
  fallOf,
  inTime,
  lungeOf,
  meetingOf,
  painOf,
  reachOf,
} from '../js/figures/exchange.js';
import { movesOf } from '../js/figures/manners.js';

const file = new URL('../assets/moves/clips.json', import.meta.url);
const read = (url) => (existsSync(url) ? JSON.parse(readFileSync(url, 'utf8')) : null);
const clips = read(file);
const creatures = read(new URL('creatures.json', file));
const MOVES = { skip: !clips && 'needs assets/' };
const at = (x, y, z) => ({ x, y, z });
/** Somebody who holds what he has in his hand so far to his left, so high and so far ahead. */
const man = (manner, { size = 1, held = [at(0, 1.4, 1)], level = null } = {}) => ({
  moves: movesOf(manner, clips),
  body: { size, level, front: 0, casts: manner === 'mage', holds: () => held },
});
const beast = (kind) => {
  const { level = null, front_m: front } = creatures[kind].idle;
  return { moves: movesOf('beast', creatures[kind]), body: { size: 1, level, front } };
};
const ARMED = ['sword', 'club', 'shield', 'axe', 'halberd', 'spear', 'staff', 'pike', 'pair', 'bow'];
const often = (what) => Array.from({ length: 200 }, what);

test('a movement comes to its moment when it is time: he waits, or skips its beginning', () => {
  const ends = ({ late, from, rate }, move) => (late + move.at - from) / rate;
  for (const lands of [0.1, 0.5, 2]) {
    const how = inTime({ at: 0.8 }, lands, { rate: 1.25, lead: 0.05 });
    assert.ok(Math.abs(ends(how, { at: 0.8 }) - lands) < 1e-9);
    assert.ok(how.from >= 0.05 && how.late >= 0);
  }
});

test('whatever two have in their hands, every blow is stopped by the ward for its line', MOVES, () => {
  for (const one of [...ARMED, 'maul', 'eater'].map((name) => man(name)))
    for (const other of ARMED.map((name) => man(name))) {
      for (const { blow, ward } of often(() => exchange(one, other, true))) {
        assert.equal(ward.line, blow.line);
        assert.match(blow.clip, /_met$/);
        assert.ok(blow.at > 0 && ward.at > 0 && blow.meets.length === 3);
      }
      const { blow, ward } = exchange(one, other, false);
      assert.equal(ward, null);
      assert.doesNotMatch(blow.clip, /_met$/);
    }
});

test('nobody strikes twice in a row in the same way', MOVES, () => {
  for (const name of [...ARMED, 'rider', 'mage', 'brute']) {
    const [one, other] = [man(name), man('sword')];
    const clips = often(() => exchange(one, other, false).blow.clip);
    assert.ok(
      clips.every((clip, i) => clip !== clips[i - 1]),
      name,
    );
    assert.equal(new Set(clips).size, one.moves.strike.length, name);
  }
  const single = { ...man('sword'), moves: { ...man('sword').moves, strike: man('sword').moves.strike.slice(0, 1) } };
  assert.ok(often(() => exchange(single, man('sword'), false)).every(({ blow }) => blow.clip === 'blade_slash'));
});

test('a stopped blow ends where the two weapons touch, whoever holds them', MOVES, () => {
  const blade = [at(-0.2, 1.3, 0.5), at(0, 1.5, 0.9), at(0.2, 1.7, 1.3)];
  const shaft = [at(-0.2, 1.1, 0.9), at(-0.2, 1.7, 1), at(-0.2, 2.3, 1.1)];
  const [striker, warder] = [man('sword', { size: 1.1, held: blade }), man('staff', { held: shaft })];
  const { blow } = exchange(striker, warder, true);
  const [from, to] = [
    { ...striker, x: 0, z: 0, y: null },
    { ...warder, x: 0, z: 2.5, y: null, height: () => 5 },
  ];
  from.z += lungeOf(blow, from, to).z;
  assert.ok(Math.abs(to.z - from.z - 2.3) < 1e-9, 'the ends of the two, one before the other');
  const { x, y, z } = meetingOf(blow, to, from);
  assert.ok(Math.hypot(x - 0.2, y - 6.7, z - (from.z + 1.3)) < 1e-9, `sparks at ${x}, ${y}, ${z}`);
});

test('a blade goes on past another one, but not through a shield', MOVES, () => {
  const striker = man('sword');
  const [{ met }] = striker.moves.strike;
  striker.moves.strike.length = 1;
  striker.body.holds = ({ at: moment }) => [at(0, 1.4, moment > met.at + 0.1 ? 1.6 : 1.3)];
  const warder = man('sword', { held: [at(0, 1.4, 0.7)] });
  const apart = () => exchange(striker, warder, true).blow.reach;
  assert.ok(Math.abs(apart() - 2) < 1e-9);
  warder.body.isShielded = true;
  assert.ok(Math.abs(apart() - 2.3) < 1e-9, 'as far as the blade comes a little later');
  warder.body.holds = ({ at: moment }) => [at(moment > warder.moves.parry[0].at ? 0.5 : 0, 1.4, 0.7)];
  assert.ok(Math.abs(apart() - 2) < 1e-9, 'then it is beside the shield');
});

test('nobody crowds the other so that a stopped blow touches', MOVES, () => {
  const short = man('sword', { held: [at(0, 1.4, 0.3)] });
  const { reach } = short.moves.strike[0].met;
  const { meets, reach: nearest } = exchange(short, short, true).blow;
  assert.ok(nearest > 1.8 && nearest < reach, `${nearest} m`);
  assert.ok(Math.abs(meets[2] - nearest / 2) < 1e-9, 'the sparks fly between the two');
});

test('whoever has nothing to stop a blow with gets out of its way', MOVES, () => {
  for (const other of [man('wolf'), man('claw'), man('dead'), beast('rat'), beast('dragon_red')])
    for (const { blow, ward } of often(() => exchange(man('sword'), other, true))) {
      assert.doesNotMatch(blow.clip, /_met$/);
      assert.ok(ward.against.includes(blow.line), `${ward.clip} against ${blow.line}`);
    }
});

test('who will be struck has tried to stop it on the wrong line, or leaps too late', MOVES, () => {
  for (const manner of ARMED) {
    const [foe, wrong] = [man(manner), { left: 'right', right: 'left', high: 'low', low: 'high' }];
    for (const blow of man('sword').moves.strike) {
      const { ward, late } = failing(blow, man('sword'), foe);
      assert.ok(ward.line === wrong[blow.line] && late > 0 && late < 0.1, `${manner} against ${blow.clip}`);
    }
  }
  const { ward, late } = failing({ line: 'left' }, man('sword'), man('wolf'));
  assert.ok(ward.against.includes('left') && late > 0.1);
  assert.equal(failing({ line: 'left' }, man('sword'), { ...man('sword'), moves: { parry: [] } }), null);
});

test('what no weapon stops ends short of the one who wards it off', MOVES, () => {
  const rat = beast('rat');
  const reaches = rat.moves.strike.map(({ reach }) => +(reach + 0.3).toFixed(3));
  for (const { blow, ward } of often(() => exchange(rat, man('sword'), true))) {
    assert.equal(ward.line, blow.line);
    assert.ok(reaches.includes(+blow.reach.toFixed(3)));
  }
});

test('a rider is struck higher, a rat lower, and who rides himself wards off at his height', MOVES, () => {
  const clipsOf = (one, other, isWarded = false) =>
    often(() => exchange(one, other, isWarded)).flatMap(({ blow, ward }) => [blow.clip, ward?.clip ?? blow.clip]);
  const [foot, rider] = [man('sword'), man('rider', { level: 'high' })];
  for (const clip of clipsOf(foot, rider)) assert.match(clip, /^blade_up_/);
  for (const clip of clipsOf(foot, beast('dragon_green'))) assert.match(clip, /^blade_up_/);
  for (const clip of clipsOf(foot, beast('rat'))) assert.match(clip, /^blade_low_/);
  for (const clip of clipsOf(foot, beast('falcon'))) assert.match(clip, /^blade_[^_]+$/);
  for (const clip of clipsOf(rider, foot, true)) assert.match(clip, /^(ride|blade)_/);
  for (const clip of clipsOf(rider, rider, true)) assert.match(clip, /^joust_/);
  for (const manner of [...ARMED, 'wolf', 'brute', 'stone', 'dead', 'claw', 'maul', 'eater'])
    for (const level of ['high', 'low'])
      for (const clip of clipsOf(man(manner), man('sword', { level }))) assert.match(clip, /_(up|low)_/, manner);
});

test('everybody stands as far away as he can strike', MOVES, () => {
  const [knife, sword, spear] = ['bow', 'sword', 'spear'].map((name) => reachOf(man(name)));
  assert.ok(1.9 < knife && knife < sword && sword < spear, `${knife}, ${sword}, ${spear} m`);
  assert.ok(reachOf(man('mage')) > 1.5, 'whoever casts keeps away');
  assert.equal(reachOf({ moves: { strike: [{}] }, body: { size: 1 } }), NEAR);
});

test('for a blow he goes nearer or less near, so that it ends at the other', () => {
  const stands = (x, z, y = null) => ({ x, z, y, body: { size: 1.1, front: 0 } });
  const ends = (foe, man) => {
    const { x, z } = lungeOf({ reach: 2 }, man, foe);
    return Math.hypot(foe.x - man.x - x, foe.z - man.z - z);
  };
  for (const foe of [stands(2.5, 0), stands(0, -1.8), stands(1.5, 1.5)])
    assert.ok(Math.abs(ends(foe, stands(0, 0)) - 2.2) < 1e-9);
  assert.ok(Math.abs(ends(stands(5, 0), stands(0, 0)) - 4.4) < 1e-9, 'but not as far as he likes');
  const leaps = lungeOf({ reach: 2, lunge: 1.4 }, stands(0, 0), stands(5, 0));
  assert.ok(Math.abs(leaps.x - 1.4) < 1e-9, 'a beast leaps');
  assert.equal(lungeOf({ reach: 2 }, stands(0, 0, 3), stands(1, 0, 3)), null, 'nobody steps from a wall');
  assert.equal(lungeOf({}, stands(0, 0), stands(1, 0)), null);
});

test('a beast is struck where its body begins, and whoever flies comes down to a rat and up to a rider', () => {
  const stands = (z, body, yaw = 0) => ({ x: 0, z, y: null, yaw, body: { size: 1, front: 0, ...body } });
  const nearer = (foe, blow = { reach: 1 }) => lungeOf(blow, stands(0), foe);
  assert.ok(Math.abs(nearer(stands(2.2, { front: 1 }, Math.PI)).z - 0.2) < 1e-9, 'from the front');
  assert.ok(Math.abs(nearer(stands(1.5, { front: 1 }, Math.PI / 2)).z - 0.2) < 1e-9, 'it is not as wide as long');
  const rise = (level, blow = { reach: 1, high: 1.4 }) => +nearer(stands(1, { level }), blow).y.toFixed(2);
  assert.deepEqual(
    ['low', null, 'high'].map((level) => rise(level)),
    [-0.78, -0.05, 0.5],
  );
  assert.equal(rise('high', { reach: 1 }), 0, 'nobody else leaves the ground');
});

test('with a long weapon he keeps farther away, with a short one he goes nearer only for the blow', () => {
  const blow = { reach: 2, length: 0.8 };
  const one = (weapon) => ({ x: 0, z: 0, y: null, moves: { strike: [blow] }, body: { size: 1, weapon } });
  const nearer = (weapon) => lungeOf(blow, one(weapon), { x: 2, z: 0, y: null, body: { size: 1 } }).x;
  assert.deepEqual(
    [0.5, 0.8, 1.3].map((weapon) => +nearer(weapon).toFixed(3)),
    [0.3, 0, -0.5],
  );
  assert.deepEqual(
    [0.5, 0.8, 1.3].map((weapon) => +reachOf(one(weapon)).toFixed(3)),
    [2, 2, 2.5],
  );
  assert.equal(nearer(undefined), 0, 'nobody knows what he has');
});

test('whoever is struck from a side shows it', MOVES, () => {
  const felt = (line) => new Set(often(() => painOf(man('axe'), { line }).clip));
  assert.deepEqual([...felt('left')], ['two_hit_left']);
  assert.deepEqual([...felt('high')].sort(), ['two_hit', 'two_reel']);
  assert.deepEqual([...felt()].sort(), ['two_hit', 'two_reel']);
});

test('he falls as the blow throws him', MOVES, () => {
  const { death } = man('sword').moves;
  const falls = (way, line) => [...new Set(often(() => fallOf(death, { way, line }, 0).line))];
  assert.deepEqual(falls({ x: 0, z: -1 }), ['front'], 'from the front, nobody knows how');
  assert.deepEqual(falls({ x: 0, z: -1 }, 'high'), ['high']);
  assert.deepEqual(falls({ x: 0, z: 1 }, 'high'), ['behind'], 'in the back');
  assert.deepEqual(falls({ x: 1, z: 0 }), ['right'], 'thrown to his left: it came from the right');
  assert.deepEqual(falls({ x: -1, z: 0 }), ['left']);
  assert.ok(death.includes(fallOf(death, null, 0)));
  const struck = (region) => fallOf(death, { way: { x: 0, z: -1 }, line: 'high', place: { region } }, 0).line;
  assert.deepEqual([struck('leg'), struck('head')], ['leg', 'high'], 'a leg gives way');
  const [only] = [{ clip: 'death' }];
  assert.equal(fallOf([only], { way: { x: 1, z: 0 } }, 2), only, 'an animal falls in one way');
});
