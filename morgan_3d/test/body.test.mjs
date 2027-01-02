import assert from 'node:assert/strict';
import test from 'node:test';
import './three.mjs';

const THREE = await import('three');
const { Body } = await import('../js/figures/body.js');
const { Crowd } = await import('../js/figures/crowd.js');

const RISE = 0.45;
const stand = { clip: 'stand', duration: 2, loop: true };

/** One figure of 1.8 m that stands at a height of 3 m; while it stands its hips are RISE above where they belong. */
function bodyOf({ hover = 0, size = 1 }) {
  const poses = { sockets: {}, bone: () => 0, row: () => 0, point: (joint, row, out) => out.set(0, RISE, 0) };
  const model = { height: 1.8, poses };
  const crowd = { add: () => ({ model, position: new THREE.Vector3(), show() {} }) };
  const body = new Body(crowd, { model, size, hover, moves: { stand: [stand] }, tint: [1, 1, 1] });
  body.place(1, 3, 2, 0);
  body.show([[stand, 0, 1]]);
  return body;
}

test('the head and the chest of somebody who floats are where one sees them', () => {
  const near = (value, wanted) => assert.ok(Math.abs(value - wanted) < 1e-6, `${value}, not ${wanted}`);
  near(bodyOf({}).top, 4.8);
  near(bodyOf({ hover: 1.2 }).top, 3 + 1.2 + RISE + 1.8);
  near(bodyOf({ hover: 1.2, size: 1.5 }).top, 3 + 1.2 + 1.5 * (RISE + 1.8));
  near(bodyOf({ hover: 1.2 }).chest(new THREE.Vector3()).y, 3 + 1.2 + RISE + 1.8 * 0.68);
});

test('what a leader has lost is seen on him, and on him alone', () => {
  const crowd = new Crowd([]);
  const added = [];
  const model = { height: 1.8, poses: { sockets: {}, bone: () => 0, row: () => 0, point: () => {} } };
  const body = new Body({ add: (...how) => added[added.push(crowd.add(...how)) - 1] }, { model, size: 1, hover: 0, moves: { stand: [stand] }, tint: [1, 1, 1] }); // prettier-ignore
  const shown = () => added.map(({ injured }) => injured);
  assert.deepEqual(shown(), [0]);
  body.left(2);
  assert.deepEqual(shown(), [7]);
  body.left(9);
  assert.deepEqual(shown(), [0]);
});
