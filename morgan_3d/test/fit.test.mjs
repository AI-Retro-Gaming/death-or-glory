import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const THREE = await import('three');
const { Fit } = await import('../js/figures/fit.js');
const { STRAP } = await import('../js/figures/strap.js');

const TRUNK = 0.18;

/** What the doll holds points through the trunk. */
const THROUGH = { hand: [-0.2, 1.1, 0.27], grip: [-0.16, 1.1, 0.32], shaft: [-0.13, 0, 0.32] };
/** The hand hangs down from the stretched arm, and what it holds points where the arm points. */
const FOLDED = { hand: [-0.42, 1.3, 0.25], grip: [-0.42, 1.23, 0.25], shaft: [0, 0.2, 1] };

/**
 * A trunk like a round post with an arm that hangs from it; places of the joints seen from the ground, of the right arm:
 * a left one is its mirror image.
 */
function doll({ hand: wrist, grip, shaft }, side = 'R') {
  const sided = ([x, y, z]) => [side === 'R' ? x : -x, y, z];
  const bones = [];
  const joint = (name, parent, at) => {
    const bone = Object.assign(new THREE.Bone(), { name });
    parent.add(bone);
    parent.updateWorldMatrix(true, false);
    bone.position.copy(parent.worldToLocal(new THREE.Vector3(...at)));
    bone.updateMatrixWorld(true);
    bones.push(bone);
    return bone;
  };
  const root = new THREE.Group();
  const hips = joint('hips', root, [0, 1, 0]);
  const spine = joint('spine_003', hips, [0, 1.3, 0]);
  joint('neck', spine, [0, 1.6, 0]);
  const upper = joint(`upper_arm_${side}`, spine, sided([-0.22, 1.5, 0]));
  const fore = joint(`forearm_${side}`, upper, sided([-0.3, 1.22, 0.06]));
  const hand = joint(`hand_${side}`, fore, sided(wrist));
  const line = new THREE.Vector3(...sided(shaft)).normalize();
  joint(`hand_socket_${side.toLowerCase()}`, hand, sided(grip)).quaternion.setFromUnitVectors(
    new THREE.Vector3(0, 1, 0),
    line,
  );
  return { root, bones };
}

function trunk() {
  const shape = new THREE.CylinderGeometry(TRUNK, TRUNK, 0.7, 24, 8).translate(0, 1.25, 0);
  const { count } = shape.attributes.position;
  const upper = Array.from({ length: count }, (_, i) => (shape.attributes.position.getY(i) > 1.3 ? 1 : 0));
  shape.setAttribute(
    'skinIndex',
    new THREE.Uint16BufferAttribute(
      upper.flatMap((bone) => [bone, 0, 0, 0]),
      4,
    ),
  );
  shape.setAttribute(
    'skinWeight',
    new THREE.Float32BufferAttribute(
      upper.flatMap(() => [1, 0, 0, 0]),
      4,
    ),
  );
  return shape;
}

/** The doll in one pose with a staff, before and after it is fitted; its hands may be limp. */
function fitted(parts, isLimp = false) {
  const { root, bones } = doll(parts);
  const staff = new THREE.CylinderGeometry(0.015, 0.015, 1.4, 6, 12);
  const socket = root.getObjectByName('hand_socket_r');
  const rest = bones.map((bone) => bone.quaternion.clone());
  const pose = () => {
    bones.forEach((bone, i) => bone.quaternion.copy(rest[i]));
    root.updateMatrixWorld(true);
  };
  const fit = new Fit({
    root,
    bones,
    shape: trunk(),
    held: [{ hand: 'r', shape: staff, isFlat: false }],
    isTwoHanded: () => false,
    strokeOf: () => null,
    isLimp: () => isLimp,
  });
  const correct = fit.over('stand', 5, pose, true);
  pose();
  return { root, socket, correct: () => correct(2) };
}

test('what a hand holds keeps clear of the body', () => {
  const { socket, correct } = fitted(THROUGH);
  const closest = () => {
    const at = (y) => new THREE.Vector3(0, y, 0).applyMatrix4(socket.matrixWorld);
    const ways = Array.from({ length: 29 }, (_, i) => at(i * 0.05 - 0.7)).filter((p) => p.y > 0.92 && p.y < 1.58);
    return Math.min(...ways.map((p) => Math.hypot(p.x, p.z)));
  };
  assert.ok(closest() < TRUNK / 2, 'the staff goes through the body');
  correct();
  assert.ok(closest() > TRUNK - 0.02, `clear of the body, ${closest().toFixed(3)} m`);
});

test('a shield on the forearm keeps clear of the body with the arm, and nothing in it turns', () => {
  const { root, bones } = doll(THROUGH, 'L');
  const [fore, hand] = ['forearm_L', 'hand_L'].map((name) => root.getObjectByName(name));
  const strap = Object.assign(new THREE.Object3D(), { name: STRAP });
  fore.add(strap);
  strap.position.copy(fore.worldToLocal(new THREE.Vector3(0.3, 1.15, 0.13)));
  strap.quaternion.copy(fore.getWorldQuaternion(new THREE.Quaternion()).invert());
  root.updateMatrixWorld(true);
  const shape = new THREE.BoxGeometry(0.5, 0.5, 0.02, 8, 8, 1);
  const rest = bones.map((bone) => bone.quaternion.clone());
  const pose = () => {
    bones.forEach((bone, i) => bone.quaternion.copy(rest[i]));
    root.updateMatrixWorld(true);
  };
  const held = [{ hand: 'l', joint: STRAP, shape, isFlat: true }];
  const fit = new Fit({ root, bones, shape: trunk(), held, isTwoHanded: () => false, strokeOf: () => null });
  const correct = fit.over('stand', 5, pose, true);
  const closest = () => {
    const places = Array.from({ length: 81 }, (_, i) => [(i % 9) / 16 - 0.25, Math.floor(i / 9) / 16 - 0.25, 0]);
    const seen = places.map((p) => new THREE.Vector3(...p).applyMatrix4(strap.matrixWorld));
    return Math.min(...seen.filter((p) => p.y > 0.95 && p.y < 1.55).map((p) => Math.hypot(p.x, p.z)));
  };
  pose();
  assert.ok(closest() < TRUNK - 0.03, 'the shield goes into the body');
  const [lies, bends] = [strap.quaternion.clone(), hand.quaternion.clone()];
  correct(2);
  assert.ok(closest() > TRUNK - 0.02, `clear of the body, ${closest().toFixed(3)} m`);
  assert.ok(strap.quaternion.angleTo(lies) < 1e-6, 'it stays on the arm as it is');
  assert.ok(hand.quaternion.angleTo(bends) < 1e-6, 'the wrist does not bend');
});

test('a hand is not folded over a shaft that points where the arm points', () => {
  const { root, socket, correct } = fitted(FOLDED);
  const [elbow, wrist] = ['forearm_R', 'hand_R'].map((name) => root.getObjectByName(name));
  const place = (node) => new THREE.Vector3().setFromMatrixPosition(node.matrixWorld);
  const bend = () => {
    const at = place(wrist);
    return THREE.MathUtils.radToDeg(
      place(socket)
        .sub(at)
        .angleTo(at.clone().sub(place(elbow))),
    );
  };
  const shaft = () => new THREE.Vector3().setFromMatrixColumn(socket.matrixWorld, 1).normalize();
  const [grip, line] = [place(socket), shaft()];
  assert.ok(bend() > 70, `folded, ${bend().toFixed(0)} degrees`);
  correct();
  assert.ok(bend() < 50, `at most half bent, ${bend().toFixed(0)} degrees`);
  assert.ok(place(socket).distanceTo(grip) < 0.01, 'the grip stays where it was');
  assert.ok(shaft().angleTo(line) < 0.01, 'the shaft points where it pointed');
});

test('the hand of somebody who falls stays as limp as it is', () => {
  const { root, correct } = fitted(FOLDED, true);
  const hand = root.getObjectByName('hand_R');
  const before = hand.getWorldQuaternion(new THREE.Quaternion());
  correct();
  assert.ok(hand.getWorldQuaternion(new THREE.Quaternion()).angleTo(before) < 0.01);
});

test('a hand that gives way to one side and then to the other does not go round', () => {
  const COUNT = 25;
  const { root, bones } = doll(FOLDED);
  const [hand, socket] = ['hand_R', 'hand_socket_r'].map((name) => root.getObjectByName(name));
  const rest = bones.map((bone) => bone.quaternion.clone());
  const across = new THREE.Vector3(1, 0, 0);
  const pose = (i) => {
    bones.forEach((bone, k) => bone.quaternion.copy(rest[k]));
    hand.quaternion.multiply(new THREE.Quaternion().setFromAxisAngle(across, (i / (COUNT - 1)) * Math.PI));
    root.updateMatrixWorld(true);
  };
  const staff = new THREE.CylinderGeometry(0.015, 0.015, 1.4, 6, 12);
  const held = [{ hand: 'r', shape: staff, isFlat: false }];
  const fit = new Fit({ root, bones, shape: trunk(), held, isTwoHanded: () => false, strokeOf: () => null });
  const correct = fit.over('turn', COUNT, pose, false);
  const turns = Array.from({ length: COUNT }, (_, i) => {
    pose(i);
    correct(i);
    return [hand, socket].map((node) => node.getWorldQuaternion(new THREE.Quaternion()));
  });
  const most = Math.max(...turns.slice(1).flatMap((now, i) => now.map((turn, k) => turn.angleTo(turns[i][k]))));
  assert.ok(most < 1, `${THREE.MathUtils.radToDeg(most).toFixed(0)} degrees from one moment to the next`);
});
