import test from 'node:test';
import assert from 'node:assert/strict';
import './three.mjs';

const THREE = await import('three');
const { Cape, swung } = await import('../js/figures/cape.js');

const PLACES = {
  hips: [0, 1, 0],
  spine_002: [0, 1.2, 0],
  spine_003: [0, 1.4, 0],
  shin_L: [0.1, 0.5, 0],
  shin_R: [-0.1, 0.5, 0],
  foot_L: [0.1, 0.1, 0],
  foot_R: [-0.1, 0.1, 0],
};
const names = Object.keys(PLACES);
const JOINTS = { cape: names.length, hem: names.length + 1 };

/** Joints that stand for themselves, and a cloth behind them that is tied to the chest. */
function figure(points = 60) {
  const bones = names.map((name) => Object.assign(new THREE.Bone(), { name }));
  bones.forEach((bone, i) => bone.position.set(...PLACES[names[i]]));
  bones.forEach((bone) => bone.updateMatrixWorld(true));
  const skeleton = { bones, boneInverses: bones.map((bone) => bone.matrixWorld.clone().invert()) };
  const shape = new THREE.BufferGeometry();
  const heights = Array.from({ length: points }, (_, i) => 1.4 - (1.4 * i) / (points - 1));
  shape.setAttribute('position', new THREE.Float32BufferAttribute(heights.flatMap((y) => [0, y, -0.2]), 3)); // prettier-ignore
  shape.setAttribute('skinIndex', new THREE.Uint8BufferAttribute(heights.flatMap(() => [names.indexOf('spine_003'), 0, 0, 0]), 4)); // prettier-ignore
  shape.setAttribute('skinWeight', new THREE.Float32BufferAttribute(heights.flatMap(() => [1, 0, 0, 0]), 4)); // prettier-ignore
  return { skeleton, shape, bone: (name) => bones[names.indexOf(name)], cape: Cape.of(skeleton, shape) };
}
/** Where the hem gets to in a movement. */
function hem({ cape }, clip = 'stand', step = 3, show = () => {}, loop = true) {
  const { cape: cloak, hem: end } = cape.extras;
  cloak.over(clip, 9, show, loop);
  const out = new THREE.Matrix4();
  end.place({ step }, out);
  return new THREE.Vector3(0, 0, -0.2).applyMatrix4(out);
}
const near = (a, b, most = 0.02) => assert.ok(Math.abs(a - b) < most, `${a} is not ${b}`);

test('a cloak hangs from the hips however the chest bends', () => {
  const man = figure();
  man.bone('spine_003').rotation.x = 1;
  man.bone('spine_003').updateMatrixWorld(true);
  near(hem(man).y, 0);
  near(hem(man).z, -0.2);
});

test('it lies on a leg that is behind, on the ground, and flies in a gallop', () => {
  const man = figure();
  man.bone('foot_L').position.z = -0.8;
  man.bone('foot_L').updateMatrixWorld(true);
  assert.ok(hem(man).z < -0.7);
  const kneeling = figure();
  kneeling.bone('hips').position.y = 0.6;
  kneeling.bone('hips').updateMatrixWorld(true);
  near(hem(kneeling).y, 0);
  assert.ok(hem(figure(), 'ride_run').z < -0.8);
  near(hem(kneeling, 'ride_idle').z, -0.2);
});

test('the hem comes later than the cloak and flutters in a run', () => {
  const man = figure();
  const show = (moment) => {
    man.bone('foot_L').position.z = moment > 3 ? -0.8 : 0;
    man.bone('foot_L').updateMatrixWorld(true);
  };
  const rising = hem(man, 'one_slash', 4, show, false).z;
  assert.ok(rising > hem(man, 'one_slash', 8, show, false).z + 0.1);
  assert.ok(Math.abs(hem(figure(), 'one_run', 1).z - hem(figure(), 'one_run', 3).z) > 0.05);
});

test('whoever lies has it along the body', () => {
  const man = figure();
  man.bone('hips').rotation.x = Math.PI / 2;
  man.bone('hips').updateMatrixWorld(true);
  near(hem(man).z, -1);
});

test('the cloth passes from the chest to the cloak, and every point has all its shares', () => {
  const { cape, shape } = figure();
  const { skinIndex, skinWeight } = cape.hang(shape, JOINTS).attributes;
  const shares = (i) => new Map([0, 1, 2, 3].map((k) => [skinIndex.getComponent(i, k), skinWeight.getComponent(i, k)]).filter(([, w]) => w)); // prettier-ignore
  assert.equal(shares(0).get(names.indexOf('spine_003')), 1);
  assert.equal(shares(34).get(JOINTS.cape) > 0.5, true);
  assert.equal(shares(59).get(JOINTS.hem), 1);
  for (let i = 0; i < 60; i++) {
    near(
      [...shares(i).values()].reduce((a, b) => a + b),
      1,
      1e-3,
    );
    assert.ok(skinIndex.getX(i) < JOINTS.cape);
  }
});

test('whoever wears no cloak gets none', () => {
  assert.equal(figure(10).cape, null);
});

test('cloth rises at once, falls slowly and goes round without a jolt', () => {
  const lifts = [0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  const once = swung(lifts, false);
  once.forEach((lift, i) => assert.ok(lift >= lifts[i] - 1e-9));
  assert.ok(once[8] > 0.5 && once[8] < 1);
  const round = swung(lifts, true);
  near(round[0], round.at(-1), 1e-9);
});
