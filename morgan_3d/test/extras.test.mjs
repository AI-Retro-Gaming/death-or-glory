import assert from 'node:assert/strict';
import test from 'node:test';
import './three.mjs';

const THREE = await import('three');
const { extrasOf, slackOf } = await import('../js/figures/extras.js');

/** Somebody who has drawn his bow 0.55 m. */
function archer() {
  const root = new THREE.Object3D();
  const [hand, bow] = ['hand_socket_r', 'hand_socket_l'].map((name) => {
    const node = new THREE.Object3D();
    node.name = name;
    root.add(node);
    return node;
  });
  hand.position.set(0, 1.4, 0);
  bow.position.set(0, 1.4, 0.55);
  root.updateMatrixWorld(true);
  return root;
}
const drawn = ['stab'];
const { sideArm, string, arrow } = extrasOf(archer(), [{ joint: 'sideArm', drawn }, { joint: 'arrow' }]);
const placed = (extra, clip, time) => {
  const matrix = new THREE.Matrix4();
  extra.place({ clip, time }, matrix);
  return matrix;
};
const sizeOf = (matrix) => matrix.getMaxScaleOnAxis();

test('a side arm is in the hand only in its movements', () => {
  assert.equal(sizeOf(placed(sideArm, 'stab', 0.4)), 1);
  assert.equal(sizeOf(placed(sideArm, 'bow_idle', 0.4)), 0);
  assert.deepEqual(extrasOf(archer(), [{ hand: 'r' }]), {}, 'most have none');
});

test('the string goes with the hand that draws it, and back when it lets go', () => {
  const middle = (clip, time) => new THREE.Vector3(0, 0, -0.224).applyMatrix4(placed(string, clip, time));
  assert.ok(middle('bow_shot', 1.2).distanceTo(new THREE.Vector3(0, 1.4, 0)) < 1e-6, 'in the hand');
  for (const [clip, time] of [
    ['bow_shot', 1.4],
    ['bow_idle', 1],
  ])
    assert.ok(middle(clip, time).distanceTo(new THREE.Vector3(0, 1.4, 0.326)) < 1e-6, `${clip} ${time}`);
  assert.deepEqual([slackOf(0.75, 0.75), slackOf(0, 0.75)], [0, 1]);
});

test('the arrow lies on the string, points past the bow and is gone when it flies', () => {
  const matrix = placed(arrow, 'bow_shot', 1.2);
  assert.ok(Math.abs(sizeOf(matrix) - 1) < 1e-6);
  const [end, point] = [-0.38, 0.38].map((y) => new THREE.Vector3(0, y, 0).applyMatrix4(matrix));
  assert.ok(end.distanceTo(new THREE.Vector3(0, 1.4, 0)) < 1e-6, 'its end in the hand');
  assert.ok(point.z > 0.55 && Math.abs(point.y - 1.4) < 0.08, 'forwards');
  for (const [clip, time] of [
    ['bow_shot', 1.4],
    ['bow_shot', 0.1],
    ['pair_stab', 1.2],
  ])
    assert.equal(sizeOf(placed(arrow, clip, time)), 0, `${clip} ${time}`);
});
