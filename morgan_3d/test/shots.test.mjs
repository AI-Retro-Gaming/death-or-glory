import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const THREE = await import('three');
const { findShot } = await import('../js/scene/shots.js');

const man = (x, z) => ({ x, z, body: { position: new THREE.Vector3(x, 0, z), height: 1.8, top: 1.8 } });
/** A wall along z = `at` from x = `west` to x = `east`, higher than anybody. */
const wall =
  (at, west = -Infinity, east = Infinity) =>
  (a, b) => {
    if (a.z < at === b.z < at) return true;
    const x = a.x + ((at - a.z) / (b.z - a.z)) * (b.x - a.x);
    return x < west || x > east;
  };

test('in the open the eye stands before who speaks, and he looks south', () => {
  const { from, look } = findShot(man(10, 10), null, () => true);
  assert.ok(from.z > 12 && Math.abs(from.x - 10) < 2);
  assert.equal(look, 0.25);
});

test('with a wall before him he turns, and the eye is on his side of it', () => {
  const isClear = wall(11);
  const { from, look } = findShot(man(10, 10), null, isClear);
  assert.ok(from.z < 11 && isClear(from, new THREE.Vector3(10, 1.6, 10)));
  const toEye = Math.atan2(from.x - 10, from.z - 10);
  assert.ok(Math.cos(toEye - look) > 0.4, 'one sees his face, not his back');
});

test('over the shoulder of the listener, on the other side when the first is hidden', () => {
  const [speaker, listener] = [man(10, 10), man(10, 14)];
  const free = findShot(speaker, listener, () => true);
  assert.ok(free.from.z > 14 && free.from.z < 16);
  const hidden = findShot(speaker, listener, (a) => (a.x - 10) * (free.from.x - 10) <= 0.05);
  assert.ok((hidden.from.x - 10) * (free.from.x - 10) < 0);
  assert.ok(Math.abs(hidden.look) < 0.01, 'he looks at the listener');
});

test('when every place is hidden there is one all the same', () => {
  assert.ok(findShot(man(3, 3), null, () => false).from);
});
