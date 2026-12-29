import test from 'node:test';
import assert from 'node:assert/strict';
import { Clock } from '../js/play/clock.js';
import { Director } from '../js/play/director.js';

/** A theatre that notes when something begins and ends; walks take 2 s, fights 3 s. */
class Theatre {
  notes = [];
  /** The column in the middle of the picture. */
  picture = 0;

  constructor(clock, ids) {
    this.clock = clock;
    this.ids = new Set(ids);
  }

  show = (name) => this.#last(name, 3);

  async #last(name, seconds) {
    this.notes.push(`${name} begins`);
    await this.clock.wait(seconds);
    this.notes.push(`${name} ends`);
  }

  has = (id) => this.ids.has(id);
  sees = (x) => Math.abs(x - this.picture) < 5;
  look = async (x) => {
    this.picture = x;
    this.notes.push(`look at ${x}`);
  };
  enter = ({ id }) => void this.ids.add(id);
  meet = async (figures) => figures.forEach(({ id }) => this.ids.add(id));
  walk = (id) => this.#last(`walk ${id}`, 2);
  fight = ({ attacker, defender, lost }) =>
    this.#last(`fight ${attacker}-${defender} ${lost.attacker}:${lost.defender}`, 3);
  fall = (id) => this.#last(`fall ${id}`, 1);
  cast = () => this.#last('spell', 2);
  aim() {}
  approach() {}
  withdraw() {}
}

const move = (eid, x = 1) => ({ type: 'move', eid, path: [[0, 0], [x, 0]] }); // prettier-ignore
const battle = (left, right, attackerLeft = true) => ({
  type: 'battle',
  report: { left: { id: left }, right: { id: right }, fight: { att_left: attackerLeft, setup: { left_le: 9, right_le: 9 }, left_le: 8, right_le: 5 } },
}); // prettier-ignore

/** Shows the events as the game sends them: each one after the answer to the last. Returns theatre and duration. */
async function show(events, ids = [1, 2, 3, 4, 5, 6]) {
  const clock = new Clock();
  const theatre = new Theatre(clock, ids);
  const shown = [];
  const queue = [...events];
  let director = null;
  const next = () => {
    const event = queue.shift();
    if (event) director.play({ n: shown.length + 1, event });
  };
  const field = { meet() {}, follow: ({ type }) => type === 'broken' };
  const combat = { show: () => theatre.show('battle screen') };
  director = new Director({ field, clock, theatre, combat, link: { shown: (n) => (shown.push(n), next()) } });
  next();
  let quiet = false;
  while (!quiet) {
    clock.tick(0.05);
    await new Promise(setImmediate);
    quiet = !queue.length && !director.isPlaying;
  }
  return { theatre, notes: theatre.notes, seconds: clock.now, shown };
}

test('walks of different figures overlap', async () => {
  const { notes, seconds, shown } = await show([move(1), move(2), move(3)]);
  assert.deepEqual(notes.slice(0, 3), ['walk 1 begins', 'walk 2 begins', 'walk 3 begins']);
  assert.ok(seconds < 3, `three walks in ${seconds} s`);
  assert.deepEqual(shown, [1, 2, 3]);
});

test('a figure first ends its walk before it fights', async () => {
  const { notes } = await show([move(1), battle(1, 2)]);
  assert.deepEqual(notes, ['walk 1 begins', 'walk 1 ends', 'fight 1-2 1:4 begins', 'fight 1-2 1:4 ends']);
});

test('the losses belong to attacker and defender, whoever stands on the left', async () => {
  const { notes } = await show([battle(1, 2, false)]);
  assert.equal(notes[0], 'fight 2-1 4:1 begins');
});

test('with the course of a fight comes the battle screen, and it has the stage for itself', async () => {
  const { notes } = await show([move(1), { ...battle(1, 2), course: {} }, move(3)]);
  assert.deepEqual(notes, [
    'walk 1 begins',
    'walk 1 ends',
    'battle screen begins',
    'battle screen ends',
    'walk 3 begins',
    'walk 3 ends',
  ]);
});

test('who falls has first ended the fight', async () => {
  const { notes } = await show([battle(1, 2), { type: 'death', eid: 2 }]);
  assert.deepEqual(notes.slice(-3), ['fight 1-2 1:4 ends', 'fall 2 begins', 'fall 2 ends']);
});

test('a spell has the stage for itself', async () => {
  const { notes } = await show([move(1), { type: 'spell', tx: 1, ty: 0 }, move(2)]);
  assert.deepEqual(notes, [
    'walk 1 begins',
    'walk 1 ends',
    'spell begins',
    'spell ends',
    'walk 2 begins',
    'walk 2 ends',
  ]);
});

test('the picture does not leave what still moves in it', async () => {
  const { notes } = await show([move(1, 4), move(2, 30)]);
  assert.deepEqual(notes, ['walk 1 begins', 'walk 1 ends', 'look at 30', 'walk 2 begins', 'walk 2 ends']);
});

test('figures nobody sees and events without a picture do not stop the game', async () => {
  const { notes, shown } = await show([move(99), { type: 'death', eid: 99 }, { type: 'unknown' }]);
  assert.deepEqual(notes, []);
  assert.equal(shown.length, 3);
});

test('who comes out of the fog walks and fights like the others', async () => {
  const { notes } = await show([{ ...move(98), who: [{ id: 98 }] }, battle(98, 2)]);
  assert.deepEqual(notes, ['walk 98 begins', 'walk 98 ends', 'fight 98-2 1:4 begins', 'fight 98-2 1:4 ends']);
});

test('an error is reported and the game goes on', async (t) => {
  t.mock.method(console, 'error', () => {});
  const { shown } = await show([{ type: 'move', eid: 1, path: null }, move(2)]);
  assert.deepEqual(shown, [1, 2]);
  assert.equal(console.error.mock.callCount(), 1);
});
