import test from 'node:test';
import assert from 'node:assert/strict';
import './three.mjs';

const THREE = await import('three');
const { Sleeve } = await import('../js/figures/sleeve.js');

const PLACES = { upper_arm_L: [0.2, 1.4, 0], forearm_L: [0.5, 1.4, 0], hand_L: [0.8, 1.4, 0] };
const names = Object.keys(PLACES);
const FOREARM = names.indexOf('forearm_L');
const JOINT = names.length;
/** The edge of the sleeve: under the middle of the forearm. */
const EDGE = [0.65, 1, 0];

/** An arm stretched out to the side, with a sleeve that hangs from it down to its edge. */
function figure() {
  const bones = names.map((name) => Object.assign(new THREE.Bone(), { name }));
  bones.forEach((bone, i) => bone.position.set(...PLACES[names[i]]));
  bones.forEach((bone) => bone.updateMatrixWorld(true));
  const skeleton = { bones, boneInverses: bones.map((bone) => bone.matrixWorld.clone().invert()) };
  const shape = new THREE.BufferGeometry();
  const points = [[0.65, 1.38, 0], [0.65, 1.2, 0], EDGE]; // prettier-ignore
  shape.setAttribute('position', new THREE.Float32BufferAttribute(points.flat(), 3));
  shape.setAttribute('skinIndex', new THREE.Uint8BufferAttribute(points.flatMap(() => [FOREARM, 0, 0, 0]), 4)); // prettier-ignore
  shape.setAttribute('skinWeight', new THREE.Float32BufferAttribute(points.flatMap(() => [1, 0, 0, 0]), 4)); // prettier-ignore
  return { shape, forearm: bones[FOREARM], sleeve: new Sleeve(skeleton, 'L', shape) };
}
/** Where the edge gets to when the forearm turns about the elbow. */
function edge(axis, angle) {
  const { sleeve, forearm } = figure();
  const show = () => {
    forearm.quaternion.setFromAxisAngle(new THREE.Vector3(...axis), angle);
    forearm.updateMatrixWorld(true);
  };
  sleeve.extra.over('cast', 5, show, false);
  const out = new THREE.Matrix4();
  sleeve.extra.place({ step: 2 }, out);
  return new THREE.Vector3(...EDGE).applyMatrix4(out);
}
const near = (point, place, most = 0.01) =>
  assert.ok(point.distanceTo(new THREE.Vector3(...place)) < most, `${point.toArray()} is not ${place}`);

test('a sleeve hangs down however the arm turns about itself or points', () => {
  near(edge([1, 0, 0], 0), EDGE);
  for (const angle of [0.8, -1.6, 2.6]) near(edge([1, 0, 0], angle), EDGE);
  near(edge([0, 1, 0], -Math.PI / 2), [0.5, 1, 0.15]);
});

test('that of an arm which points up falls towards the elbow', () => {
  const { x, y, z } = edge([0, 0, 1], Math.PI / 4);
  const middle = { x: 0.5 + 0.15 * Math.SQRT1_2, y: 1.4 + 0.15 * Math.SQRT1_2 };
  assert.ok(Math.abs(x - middle.x) < 0.01 && Math.abs(z) < 0.01, 'straight under the arm');
  assert.ok(Math.abs(y - (middle.y - 0.4)) < 0.01, 'as long as before');
  const straight = edge([0, 0, 1], Math.PI / 2);
  assert.ok(straight.y < 1.4 && straight.x > 0.6, 'and keeps some of its width when the arm stands straight up');
});

test('only what is far from the bone hangs on the joint of the sleeve', () => {
  const { sleeve, shape } = figure();
  const { skinIndex, skinWeight } = sleeve.hang(shape, JOINT).attributes;
  const shareOf = (i, joint) =>
    [0, 1, 2, 3].reduce((sum, k) => sum + (skinIndex.getComponent(i, k) === joint ? skinWeight.getComponent(i, k) : 0), 0); // prettier-ignore
  assert.equal(shareOf(0, FOREARM), 1);
  assert.ok(shareOf(2, JOINT) === 1 && shareOf(2, FOREARM) === 0);
  assert.equal(skinIndex.getX(2), FOREARM, 'the first joint is one of the body');
});
