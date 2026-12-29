import test from 'node:test';
import assert from 'node:assert/strict';
import { Field } from '../js/game/field.js';
import { Link } from '../js/game/link.js';
import { Player, RIGHT } from '../js/play/player.js';
import { figure, mapMessage, stateMessage } from './messages.mjs';

const raven = figure(9, { x: 2, y: 2, mp: 5, max_mp: 8 });
const guard = figure(1, { kind: 'unit', owner_id: 9, x: 1, y: 2 });
const robber = figure(80, { kind: 'lead', side: 'enemy', x: 2, y: 1 });
const BOLT = { spell_id: 2, name: 'Blitz', max_st: 3, mp_cost: [2, 4, 8], effect: 1, target_cells: [[3, 2]],
  strikes: [[[0, 0, 4]], [[0, 0, 6]], [[0, 0, 9], [1, 0, 3]]] }; // prettier-ignore
const CHOICES = {
  ok: true, reachable_cells: [[3, 2], [4, 2]], area: [[2, 2], [3, 2], [4, 2], [1, 2]],
  attackable_targets: [{ id: 80 }], castable_spells: [BOLT], command: [[2, 2], [2, 3]],
}; // prettier-ignore

/** A player with a game that knows these figures and answers every question at once. */
function setUp({ figures = [raven, guard, robber], state = {}, choices = CHOICES, watched = false } = {}) {
  const asked = [];
  const refused = [];
  const answers = { ask: choices, way: { ok: true, path: [[2, 2], [3, 2]] }, act: { ok: true } }; // prettier-ignore
  const link = new Link((message) => {
    asked.push(message);
    const answer = answers[message.type];
    if (answer) link.receive({ type: 'answer', id: message.id, ok: answer.ok, answer });
  });
  const field = new Field();
  field.setMap(mapMessage(['....', '....', '####']));
  field.setState(stateMessage(figures, state));
  field.watch.on = watched;
  const player = new Player({ field, link, isLocked: () => false, changed: () => {}, refused: (r) => refused.push(r) });
  const now = () => new Promise(setImmediate);
  let time = 1000;
  performance.now = () => (time += 1000);
  return { player, asked, refused, answers, now, last: () => asked.at(-1) };
}

test('an own figure shows where it can go and whom it can strike', async () => {
  const { player, now } = setUp();
  player.click([2, 2]);
  await now();
  const shown = player.describe();
  assert.equal(shown.figure, raven);
  assert.equal(shown.mode, 'move');
  assert.deepEqual(shown.reach.held, [[2, 2], [1, 2]]); // prettier-ignore
  assert.ok(
    shown.reach.shut.some((c) => String(c) === '3,3'),
    'the wall beside the way is marked',
  );
  assert.deepEqual(shown.targets, [{ id: 80 }]);
});

test('the way appears under the pointer, and a click goes there', async () => {
  const { player, now, last } = setUp();
  player.click([2, 2]);
  await now();
  player.point([3, 2]);
  await now();
  assert.deepEqual(player.describe().way, [[2, 2], [3, 2]]); // prettier-ignore
  player.click([3, 2]);
  assert.deepEqual({ ...last(), id: 0 }, { type: 'act', action: 'move', unit_id: 9, x: 3, y: 2, id: 0 });
  assert.equal(player.describe().reach, null, 'nothing is lit while it walks');
});

test('a click on an enemy next to the figure attacks him', async () => {
  const { player, now, last } = setUp();
  player.click([2, 2]);
  await now();
  player.point([2, 1]);
  assert.equal(player.describe().foe, robber);
  player.click([2, 1]);
  assert.deepEqual({ ...last(), id: 0 }, { type: 'act', action: 'attack', attacker_id: 9, defender_id: 80, id: 0 });
});

test('after a walk only the attack is left, another click ends it', async () => {
  const walked = { ...raven, acted: 1 };
  const choices = { ...CHOICES, reachable_cells: [], area: undefined };
  const { player, now, last } = setUp({ figures: [walked, guard, robber], state: { attack_pending: 9 }, choices });
  player.refresh();
  await now();
  assert.equal(player.chosen, 9);
  assert.equal(player.describe().mode, 'fight');
  assert.equal(player.orders().find((o) => o.id === 'fight').off, '');
  assert.equal(player.orders().find((o) => o.id === 'move').off, 'has_acted');
  player.click([4, 1]);
  assert.deepEqual(last(), { type: 'order', name: 'end_attack' });
});

test('a spell: chosen, aimed, cast with what the caster can pay', async () => {
  const { player, now, last, refused } = setUp();
  player.click([2, 2]);
  await now();
  player.setStrength(3);
  player.order('spells');
  assert.equal(player.describe().card, 'spells');
  player.pick('2');
  player.point([3, 2]);
  const shown = player.describe();
  assert.equal(shown.aimed.strength, 2, 'five magic points are enough for strength 2');
  assert.deepEqual(shown.struck, [[3, 2, 6]]);
  player.click([1, 1]);
  assert.equal(refused.length, 1, 'not beyond the command range');
  player.click([3, 2]);
  assert.deepEqual(
    { ...last(), id: 0 },
    { type: 'act', action: 'cast', caster_id: 9, spell_id: 2, st: 2, x: 3, y: 2, id: 0 },
  );
});

test('orders of a squad and of a foreign leader', async () => {
  const { player, now } = setUp();
  player.click([1, 2]);
  await now();
  assert.deepEqual(player.orders().map((o) => o.id), ['move', 'fight', 'suspend']); // prettier-ignore
  player.click([2, 1]);
  await now();
  assert.equal(player.chosen, 1, 'an enemy it can strike is attacked, not chosen');
  await now();
  player.choose(robber);
  await now();
  assert.deepEqual(player.orders().map((o) => o.id), ['info', 'radius']); // prettier-ignore
  player.order('radius');
  assert.deepEqual(player.describe().command, CHOICES.command);
});

test('the right button reads the ground, Escape takes back step by step', async () => {
  const { player, now } = setUp();
  player.click([2, 2]);
  await now();
  player.click([4, 1], RIGHT);
  assert.deepEqual(player.describe().place, [4, 1]);
  assert.equal(player.cancel(), true);
  assert.equal(player.describe().place, null);
  assert.equal(player.cancel(), true);
  assert.equal(player.chosen, null);
  assert.equal(player.cancel(), false);
});

test('a refused action gives its reason and the choices again', async () => {
  const { player, now, answers, refused } = setUp();
  player.click([2, 2]);
  await now();
  answers.act = { ok: false, error: 'Schon gezogen' };
  player.click([3, 2]);
  await now();
  assert.deepEqual(refused, ['Schon gezogen']);
  assert.ok(player.describe().reach, 'and the figure can be ordered again');
});

test('Tab goes round the figures that can still act', async () => {
  const { player } = setUp({ figures: [raven, guard, { ...robber }, figure(5, { acted: 1, x: 4, y: 1 })] });
  assert.equal(player.next(1).id, 9);
  assert.equal(player.next(1).id, 1);
  assert.equal(player.next(1).id, 9);
  assert.equal(player.next(-1).id, 1);
});

test('F1 to F8 choose the leaders, also those who have acted; one who is gone chooses nobody', () => {
  const { player } = setUp({ figures: [raven, guard, { ...robber }, figure(20, { acted: 1, x: 4, y: 1 })] });
  assert.equal(player.leader(3).id, 20);
  assert.equal(player.chosen, 20);
  assert.equal(player.leader(5), null);
  assert.equal(player.chosen, 20);
  assert.equal(player.leader(1).id, 9);
});

test('while somebody else plays, what they are going to do is marked and the player gives no orders', async () => {
  const { player, now, asked } = setUp({ watched: true });
  await player.intend({ unit: 9 });
  assert.equal(player.describe().figure, raven);
  assert.ok(player.describe().reach, 'first the cells it can reach');
  await player.intend({ unit: 9, action: 'move', cell: [3, 2] });
  await now();
  assert.deepEqual(player.describe().way, [[2, 2], [3, 2]]); // prettier-ignore
  await player.intend({ unit: 9, action: 'attack', cell: [2, 1] });
  assert.equal(player.describe().foe, robber);
  await player.intend({ unit: 9, action: 'cast', cell: [3, 2], spell: 2, strength: 3 });
  assert.deepEqual(player.describe().struck, [[3, 2, 9], [4, 2, 3]]); // prettier-ignore
  player.click([3, 2]);
  player.order('rest');
  await now();
  assert.ok(!asked.some((message) => message.type === 'act'));
});
