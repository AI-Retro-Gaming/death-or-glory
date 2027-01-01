import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const THREE = await import('three');
const { placesOn, reachOf, wholeOf } = await import('../js/figures/held.js');

const part = (from, to) => new THREE.BoxGeometry(0.02, to - from, 0.02).translate(0, (from + to) / 2, 0);
const isNear = (value, wanted) => assert.ok(Math.abs(value - wanted) < 1e-6, `${value}, not ${wanted}`);

test('a weapon is as long as all its parts together, in whatever order they come', () => {
  const [blade, grip] = [part(0.06, 0.84), part(-0.11, 0.06)];
  for (const parts of [[blade, grip], [grip, blade], [part(-0.11, 0.84)]]) {
    const whole = wholeOf(parts);
    isNear(reachOf(whole), 0.84);
    isNear(Math.min(...placesOn(whole).map(({ y }) => y)), -0.11);
  }
  assert.equal(wholeOf([]), undefined);
  assert.equal(reachOf(undefined), 0);
  assert.deepEqual(placesOn(undefined), []);
});

test('a weapon can be touched from one end to the other, a shield as far as its rim', () => {
  const along = placesOn(part(-0.95, 1.15)).map(({ x, y, z }) => [Math.hypot(x, z), y]);
  assert.ok(along.every(([aside]) => aside === 0));
  isNear(along.at(-1)[1], 1.15);
  for (let i = 1; i < along.length; i++) assert.ok(along[i][1] - along[i - 1][1] < 0.06);
  const middle = new THREE.Vector3(0.1, 0, 0.04);
  const shield = new THREE.BoxGeometry(0.7, 0.9, 0.06).translate(...middle);
  const places = placesOn(shield, true).map((place) => place.sub(middle));
  const most = (axis) => Math.max(...places.map((place) => Math.abs(place[axis])));
  isNear(most('x'), 0.35);
  isNear(most('y'), 0.45);
  isNear(most('z'), 0);
  assert.ok(
    places.every(({ x, y }) => Math.hypot(x / 0.35, y / 0.45) < 1 + 1e-6),
    'it is round',
  );
});
