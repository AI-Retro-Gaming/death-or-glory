import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';

const THREE = await import('three');
const { turnsOf } = await import('../js/figures/stroke.js');

const COUNT = 61;
const STEP = 1 / (COUNT - 1);
const HIT = 0.5;

/** A hand that swings a weapon a quarter turn about an axis, fastest when it lands. */
const swing = (axis) =>
  Array.from({ length: COUNT }, (_, i) => {
    const share = THREE.MathUtils.smootherstep(i * STEP, HIT - 0.3, HIT + 0.3);
    return new THREE.Matrix4().makeRotationAxis(new THREE.Vector3(...axis), (share * Math.PI) / 2);
  });

/** How well the front of the turned weapon and its way agree when it lands, 1 for wholly. */
function lead(hands, turns) {
  const at = Math.round(HIT / STEP);
  const [before, now] = [hands[at - 1], hands[at]].map((hand) => new THREE.Vector3(0, 1, 0).applyMatrix4(hand));
  const front = new THREE.Vector3(0, 0, 1).applyAxisAngle(new THREE.Vector3(0, 1, 0), turns[at]);
  return front.transformDirection(hands[at]).dot(now.sub(before).normalize());
}

test('the front of a weapon goes ahead when a stroke lands, whichever side the hand leads with', () => {
  const [ahead, flat, slanting] = [[1, 0, 0], [0, 0, 1], [Math.SQRT1_2, 0, Math.SQRT1_2]].map(swing); // prettier-ignore
  const none = Array(COUNT).fill(0);
  assert.ok(Math.abs(lead(flat, none)) < 0.05, 'the flat side leads without a turn');
  for (const hands of [ahead, flat, slanting]) assert.ok(lead(hands, turnsOf(hands, { hit: HIT, step: STEP })) > 0.97);
});

test('a weapon turns only for the stroke, and not at all when its front leads anyway', () => {
  const turns = turnsOf(swing([0, 0, 1]), { hit: HIT, step: STEP });
  for (const turn of [turns[0], turns.at(-1)]) assert.ok(Math.abs(turn) < 0.02);
  for (const turn of turnsOf(swing([1, 0, 0]), { hit: HIT, step: STEP })) assert.ok(Math.abs(turn) < 0.02);
});

test('a blow that is stopped and bounces off does not turn the weapon round', () => {
  for (const axis of [
    [0, 0, 1],
    [0.3, 0, 1],
    [-0.5, 0, 1],
  ]) {
    // prettier-ignore
    const hands = swing(axis);
    const stopped = hands.map((hand, i) => (i * STEP <= HIT ? hand : hands[2 * Math.round(HIT / STEP) - i]));
    const between = { hit: HIT + 0.3 * STEP, step: STEP };
    const most = Math.max(...turnsOf(stopped, between).map(Math.abs));
    assert.ok(most < 2.2, `${THREE.MathUtils.radToDeg(most).toFixed(0)} degrees`);
  }
});

const objects = new URL('../assets/objects/', import.meta.url);

/** How far a thing reaches behind the hand and before it, metres: [least z, greatest z]. */
function depthOf(id) {
  const data = readFileSync(new URL(`${id}.glb`, objects));
  const { nodes, meshes, accessors, scenes } = JSON.parse(data.subarray(20, 20 + data.readUInt32LE(12)));
  const box = new THREE.Box3();
  const add = (index, above) => {
    const { matrix, translation, rotation, scale, mesh, children = [] } = nodes[index];
    const own = new THREE.Matrix4();
    if (matrix) own.fromArray(matrix);
    else own.compose(new THREE.Vector3(...(translation ?? [0, 0, 0])), new THREE.Quaternion(...(rotation ?? [0, 0, 0, 1])), new THREE.Vector3(...(scale ?? [1, 1, 1]))); // prettier-ignore
    own.premultiply(above);
    for (const { attributes } of meshes[mesh]?.primitives ?? []) {
      const { min, max, normalized, componentType } = accessors[attributes.POSITION];
      const unit = normalized ? { 5120: 127, 5122: 32767 }[componentType] : 1;
      const part = new THREE.Box3(new THREE.Vector3(...min), new THREE.Vector3(...max));
      box.union(new THREE.Box3(part.min.divideScalar(unit), part.max.divideScalar(unit)).applyMatrix4(own));
    }
    children.forEach((child) => add(child, own));
  };
  scenes[0].nodes.forEach((index) => add(index, new THREE.Matrix4()));
  return [box.min.z, box.max.z];
}

test(
  'what has an edge or a hook on one side only has it in front',
  { skip: !existsSync(objects) && 'needs assets/' },
  () => {
    const sided = ['boarding_hook', 'bone_axe', 'cleaver', 'executioner_axe', 'halberd', 'hook_staff', 'scythe_staff', 'sea_club', 'skull_club']; // prettier-ignore
    for (const id of sided) {
      const [behind, before] = depthOf(id);
      assert.ok(before > -1.4 * behind, `${id}: ${before} before the hand, ${-behind} behind it`);
    }
  },
);
