import test from 'node:test';
import assert from 'node:assert/strict';
import { Bout, PACE } from '../js/figures/bout.js';

const STEP = 1 / 30;
const move = (at) => ({ at, duration: at + 0.6 });

/** A man who walks as fast as he is told and does at once what he is told. */
class Man {
  body = { height: 1.8, size: 1, throws: 'axe' };
  moves = { strike: [move(0.4)], parry: [move(0.2)], hit: [move(0.1)], shoot: [move(0.5)] };
  pace = 1;
  haste = 1;
  way = [];
  isDead = false;
  isGone = false;
  acts = [];

  get isWalking() {
    return this.way.length > 0;
  }

  height = () => 0;
  jumpTo = ({ x, z }, face) => Object.assign(this, { x, z, face });
  act = (move) => this.acts.push(Object.keys(this.moves).find((role) => this.moves[role].includes(move)));
  fall = () => (this.isDead = true);
  leave = () => (this.isGone = true);

  step(dt) {
    const [goal] = this.way;
    if (!goal || this.isDead) return;
    const [dx, dz] = [goal.x - this.x, goal.z - this.z];
    const away = Math.hypot(dx, dz);
    const step = Math.min(away, this.haste * dt);
    if (away - step < 0.01) this.way = [];
    if (away) Object.assign(this, { x: this.x + (dx / away) * step, z: this.z + (dz / away) * step });
  }
}

/** Shows a course to its end; `during` looks at every moment of it. */
function show(course, place = { x: 0, z: 0, yaw: 0 }, during = () => {}) {
  const notes = [];
  const side = () => ({ look: 'ol0', sounds: {}, recruit: () => new Man() });
  const blows = {
    clash: () => notes.push('clash'),
    shot: (man, foe, late, move, how) => notes.push(how),
    fall: () => notes.push('cry'),
    hurt: () => notes.push('hurt'),
  };
  const bout = new Bout({ course, place, left: side(), right: side(), blows });
  while (!bout.isOver) {
    bout.step(STEP);
    during(bout);
  }
  return { bout, notes };
}

const track = (lane, path, meets = [], falls = -1) => ({ lane, path, meets, falls });
/** Two lanes: in the first the left one falls, in the second nobody. */
const course = {
  frames: 200,
  left: [track(0, [[0, 60], [60, 180], [100, 180]], [[60, 100]], 100), track(1, [[0, 60], [60, 180], [100, 180], [160, 60]], [[60, 100]])],
  right: [track(0, [[0, 310], [60, 200], [100, 200], [150, 310]], [[60, 100]]), track(1, [[0, 310], [60, 200], [100, 200], [150, 310]], [[60, 100]])],
  flights: [],
  strengths: [[0, 2, 2], [100, 1, 2]],
}; // prettier-ignore

test('two parties come from the sides, meet in the middle and go back; who is to fall falls', () => {
  const gaps = [];
  const { bout, notes } = show(course, undefined, ({ left, right }) =>
    gaps.push(right.men.get(1).x - left.men.get(1).x),
  );
  assert.ok(gaps[0] > 11 && Math.min(...gaps) < 1.7 && gaps.at(-1) > 11, `${gaps[0]}, ${Math.min(...gaps)}`);
  assert.deepEqual([...bout.left.men.values()].map(({ isDead }) => isDead), [true, false]); // prettier-ignore
  assert.deepEqual(bout.strengths, [1, 2]);
  assert.equal(notes.filter((note) => note === 'cry').length, 1);
  assert.equal(notes.filter((note) => note === 'clash').length, 2, 'in every lane one strikes');
  assert.ok(bout.left.men.get(1).acts.concat(bout.right.men.get(1).acts).includes('parry'), 'nobody falls: parried');
  bout.leave();
  assert.ok(bout.men.every(({ isGone }) => isGone));
});

test('who has warded off one blow is ready for the next while his arm still sinks, but not in the middle of it', () => {
  const answers = (time) => {
    const acting = { time, from: 0, move: move(0.2) };
    const { bout } = show(course, undefined, ({ men }) => men.forEach((man) => (man.acting = acting)));
    return [...bout.left.men.get(1).acts, ...bout.right.men.get(1).acts].includes('parry');
  };
  assert.deepEqual([answers(0.7), answers(0.1)], [true, false]);
});

test('the place is seen from any side: left stays left', () => {
  for (const yaw of [0, 90, 180, -90]) {
    const { bout } = show(course, { x: 30, z: 50, yaw });
    const turn = (yaw * Math.PI) / 180;
    const right = ({ x, z }) => (x - 30) * Math.cos(turn) - (z - 50) * Math.sin(turn);
    assert.ok(right(bout.left.men.get(1)) < -4 && right(bout.right.men.get(1)) > 4, `yaw ${yaw}`);
  }
});

test('a leader fights where he stands, they press round him, and he falls with the last of his strength', () => {
  const lanes = [0, 1, 2, 3].map((lane) => track(lane, [[0, 60], [80, 284], [120, 284]], [[80, 120]])); // prettier-ignore
  const { bout, notes } = show({
    frames: 160,
    left: lanes,
    right: [track(-1, [[0, 300]], [], 120)],
    flights: [{ kind: 'weapon', left: false, by: -1, lane: 2, start: 40, end: 60, hits: false }],
    strengths: [[0, 4, 3], [90, 4, 2], [120, 4, 0]],
  }); // prettier-ignore
  const leader = bout.right.men.get(-1);
  assert.ok(leader.isDead);
  const places = [...bout.left.men.values()].map(({ x, z }) => [x, z]);
  for (const [i, [x, z]] of places.entries()) {
    assert.ok(Math.abs(Math.hypot(x - leader.x, z - leader.z) - 1.45) < 0.1, 'as near as blows reach');
    for (const [a, b] of places.slice(i + 1)) assert.ok(Math.hypot(a - x, b - z) > 0.4, 'nobody stands in another');
  }
  const [throws] = notes.filter(({ thrown }) => thrown);
  assert.deepEqual({ ...throws, seconds: Math.round(throws.seconds * PACE) }, { misses: true, seconds: 20, thrown: 'axe' }); // prettier-ignore
});
