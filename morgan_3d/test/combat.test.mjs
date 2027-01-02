import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import { Clock } from '../js/play/clock.js';

const { Combat } = await import('../js/scene/combat.js');

const COURSE = {
  frames: 100,
  left: [{ lane: 0, path: [[0, 70]], meets: [], falls: -1 }],
  right: [{ lane: 0, path: [[0, 300]], meets: [], falls: 80 }],
  flights: [],
  strengths: [[0, 9, 8], [80, 9, 5]],
}; // prettier-ignore
const side = (id, portrait) => ({ id, portrait, sounds: {}, terrain: 1, base_ap: 8, bonus_ap: 2, base_vp: 3, bonus_vp: 0 }); // prettier-ignore
const REPORT = { left: side(1, 'lpic0'), right: side(2, null), fight: { att_left: true } };

/** A battlefield with two troops, as far as the battle screen asks for it; `men`: how many of them are seen. */
function setUp(men = 1) {
  const notes = [];
  const note = (name) => (what) => notes.push(what === undefined ? name : `${name} ${what}`);
  const recruit = () => ({
    body: { height: 1.8 },
    moves: { strike: [] },
    jumpTo: ({ x, z }) => ({ x, z }),
    height: () => 0,
    step() {},
    fall() {},
    leave: note('leave'),
  });
  const troop = (id) => ({ id, cell: [id, 7], look: 'ol0', mover: 'foot', alive: Array(men).fill({}), recruit });
  const theatre = {
    troop: (id) => troop(id),
    lose: (id, number) => notes.push(`${id} loses ${number}`),
    set interlude(bout) {
      notes.push(bout ? 'others leave the stage' : 'others are back');
      this.bout = bout;
    },
    blows: { fall() {}, clash() {}, shot() {} },
  };
  const screen = {
    theatre,
    camera: { camera: { aspect: 16 / 9 }, shoot: note('shoot'), release: note('release') },
    field: {
      posts: { floor: () => 0, waterLevel: -1 },
      isMarked: true,
      arena: ({ cell }) => (notes.push(`arena at ${cell}`), { x: 0, z: 0, yaw: 0, leave: note('the place is empty') }),
    },
  };
  const figure = (id) => ({ id, name: `figure ${id}`, title: 'title', x: 1, y: 1 });
  const game = {
    figures: new Map([1, 2].map((id) => [id, figure(id)])),
    leader: (of) => (of.id === 1 ? of : figure(1)),
    terrain: () => ({ name: 'grass' }),
    isFogged: () => false,
  };
  const hud = {
    veil() {},
    hush() {},
    battle: {
      show: (left, right) => notes.push(`${left.leader?.name} and ${right.leader?.name} lead`),
      count: (strengths) => (hud.strengths = strengths),
      hide: note('hide'),
    },
  };
  const clock = new Clock();
  const combat = new Combat({ screen, game, clock, hud: () => hud });
  return { combat, clock, notes, hud, theatre, field: screen.field };
}

/** Lets the time run until the battle screen is closed; `during(now)` every moment. */
async function play({ combat, clock, theatre }, during = () => {}) {
  let isOver = false;
  combat.show(REPORT, COURSE).then(() => (isOver = true));
  for (let i = 0; i < 1000 && !isOver; i++) {
    theatre.bout?.step(0.05);
    clock.tick(0.05);
    during(clock.now);
    await new Promise(setImmediate);
  }
  assert.ok(isOver);
}

test('a fight is shown at a place near whom it is aimed at, then the battlefield is as before', async () => {
  const set = setUp();
  await play(set, () => set.combat.isOpen && set.theatre.bout && assert.equal(set.field.isMarked, false));
  assert.equal(set.notes[0], 'arena at 2,7');
  assert.equal(set.notes[1], 'others leave the stage');
  assert.ok(set.notes.includes('undefined and figure 1 lead'));
  assert.deepEqual(set.notes.slice(-2), ['1 loses 0', '2 loses 3']);
  for (const what of ['hide', 'others are back', 'release true']) assert.ok(set.notes.includes(what), what);
  assert.equal(set.notes.filter((what) => what === 'leave').length, 2);
  assert.deepEqual([...set.hud.strengths], [9, 5]);
  assert.ok(set.field.isMarked && !set.combat.isOpen);
});

test('the player can end it, and the losses are the same', async () => {
  const set = setUp();
  await play(set, () => set.combat.skip());
  assert.ok(set.clock.now < 1.2, `${set.clock.now} s`);
  assert.deepEqual(set.notes.slice(-2), ['1 loses 0', '2 loses 3']);
});

test('of figures nobody sees only the losses are taken over', async () => {
  const set = setUp(0);
  await play(set);
  assert.deepEqual(set.notes, ['1 loses 0', '2 loses 3']);
});
