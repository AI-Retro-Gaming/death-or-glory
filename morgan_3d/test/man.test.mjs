import test from 'node:test';
import assert from 'node:assert/strict';
import { Man } from '../js/figures/man.js';

const STEP = 1 / 60;
const move = (clip, more) => ({ clip, duration: 1.6, loop: !more, at: 0, ...more });
const posts = { floor: () => 0, top: () => 0, waterLevel: -50 };

/** A man whose body only remembers where it was put. */
function one(x) {
  const seen = { x, z: 0 };
  const still = [move('stand')];
  const body = {
    size: 1,
    moves: { stand: still, run: still, ready: still, strike: [move('blow', { at: 0.8, reach: 2 })], death: still },
    stride: () => 2,
    scatter() {},
    show() {},
    place: (x, y, z) => Object.assign(seen, { x, z }),
  };
  const man = new Man(body, posts, { mover: 'foot', luck: () => 0.5 });
  man.jumpTo({ x, z: 0, y: null }, 0);
  return { man, seen };
}

test('he strikes from as far as the blow reaches, also at somebody who is still coming, and goes back to his place', () => {
  for (const way of [[], [{ x: 2.3, z: 0, y: null }]]) {
    const [striker, other] = [one(0), one(way.length ? 4.5 : 1.7)];
    const { man, seen } = striker;
    const wait = (seconds) => {
      for (let time = 0; time < seconds; time += STEP) for (const { man } of [striker, other]) man.step(STEP, 0);
    };
    const [blow] = man.moves.strike;
    other.man.way = way;
    man.act(blow, { late: 0.5, foe: other.man });
    wait(0.5 + blow.at);
    assert.ok(Math.abs(other.seen.x - seen.x - 2) < 0.03, `${other.seen.x - seen.x} metres`);
    wait(1.2);
    assert.ok(Math.abs(seen.x) < 0.01, 'back in his place');
  }
});

test('whoever is stopped goes back at once, whoever lands his blow a little later', () => {
  const after = (more) => {
    const [{ man, seen }, other] = [one(0), one(2.4)];
    const blow = { ...man.moves.strike[0], ...more };
    man.act(blow, { foe: other.man });
    for (let time = 0; time < blow.at + 0.28; time += STEP) man.step(STEP, 0);
    return seen.x;
  };
  assert.ok(after({}) > 0.37, `${after({})} metres nearer`);
  assert.ok(after({ meets: [0, 1, 1] }) < 0.2, `${after({ meets: [0, 1, 1] })} metres nearer`);
});
