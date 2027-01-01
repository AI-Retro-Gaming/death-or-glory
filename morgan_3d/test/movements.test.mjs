import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const THREE = await import('three');
const { movementsOf } = await import('../js/figures/movements.js');

const UP = new THREE.Vector3(0, 1, 0);
const turned = (angle) => new THREE.Quaternion().setFromAxisAngle(UP, angle);
const track = (name, ...turns) =>
  new THREE.QuaternionKeyframeTrack(
    `${name}.quaternion`,
    turns.map((_, i) => i),
    turns.flatMap((turn) => turn.toArray()),
  );
const grip = new THREE.Object3D();
grip.name = 'hand_socket_r';
grip.quaternion.copy(turned(0.3));
const scene = new THREE.Group().add(grip);
const file = { scene, animations: [new THREE.AnimationClip('run', 1, [])], asset: { extras: { hip: 0.9234 / 2 } } };
const ofPeople = [
  new THREE.AnimationClip('two_smash', 1, [
    track('hand_socket_r', turned(0.1), turned(0.2)),
    track('spine', turned(1)),
  ]),
  new THREE.AnimationClip('two_ready', 1, [track('spine', turned(1))]),
  new THREE.AnimationClip('aim_shot', 1, [track('hand_socket_r', turned(0.1))]),
  new THREE.AnimationClip('run', 1, [new THREE.VectorKeyframeTrack('hips.position', [0], [0, 0.9, 0.4])]),
];
const held = (clip) => {
  const { values } = clip.tracks.find(({ name }) => name === 'hand_socket_r.quaternion') ?? { values: [] };
  return Array.from({ length: values.length / 4 }, (_, i) => new THREE.Quaternion().fromArray(values, i * 4));
};
const areTurned = (turns, angles) => {
  assert.equal(turns.length, angles.length);
  turns.forEach((turn, i) => assert.ok(turn.angleTo(turned(angles[i])) < 1e-3, `moment ${i}`));
};

test('a gun lies in the hand half a turn otherwise than an axe', () => {
  const clips = movementsOf(file, { ofPeople, hasGun: true });
  areTurned(held(clips.get('two_smash')), [0.1 + Math.PI, 0.2 + Math.PI]);
  areTurned(held(clips.get('two_ready')), [0.3 + Math.PI]);
  areTurned(held(clips.get('aim_shot')), [0.1]);
  assert.equal(clips.get('two_smash').tracks.length, 2, 'the body moves as before');
  const others = movementsOf(file, { ofPeople });
  areTurned(held(others.get('two_smash')), [0.1, 0.2]);
  areTurned(held(others.get('two_ready')), []);
});

test('a shield on the arm asks for another left arm in movements of everybody', () => {
  const fall = new THREE.AnimationClip('fall', 2, [
    track('spine', turned(1)),
    track('forearm_L', turned(0.1)),
    track('hand_L', turned(0.2)),
  ]);
  const strapped = new THREE.AnimationClip('fall_strapped', 2, [track('forearm_L', turned(0.7))]);
  const turnIn = (clips, name) => {
    const { values } = clips.get('fall').tracks.find((other) => other.name === `${name}.quaternion`);
    return new THREE.Quaternion().fromArray(values);
  };
  for (const [isShielded, angle] of [
    [true, 0.7],
    [false, 0.1],
  ]) {
    const clips = movementsOf(file, { ofPeople: [fall, strapped], isShielded });
    assert.deepEqual([...clips.keys()], ['fall'], 'nobody asks for the left arm alone');
    assert.equal(clips.get('fall').tracks.length, 3);
    areTurned([turnIn(clips, 'forearm_L')], [angle]);
    areTurned([turnIn(clips, 'hand_L')], [0.2]);
  }
  assert.equal(fall.tracks.length, 3, 'the movement of the others stays as it is');
});

test('the hips of a small figure travel less, and an animal brings its own movements', () => {
  const [travel] = movementsOf(file, { ofPeople }).get('run').tracks;
  assert.ok(Math.abs(travel.values[2] - 0.2) < 1e-6);
  assert.equal(movementsOf(file, { ofPeople: false }).get('run'), file.animations[0]);
});
