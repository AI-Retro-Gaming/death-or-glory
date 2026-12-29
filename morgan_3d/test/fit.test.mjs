import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const THREE = await import('three');
const { Fit } = await import('../js/figures/fit.js');

const TRUNK = 0.18;

/** What the doll holds points through the trunk. */
const THROUGH = { hand: [-0.2, 1.1, 0.27], grip: [-0.16, 1.1, 0.32], shaft: [-0.13, 0, 0.32] };
/** The hand hangs down from the stretched arm, and what it holds points where the arm points. */
const FOLDED = { hand: [-0.42, 1.3, 0.25], grip: [-0.42, 1.23, 0.25], shaft: [0, 0.2, 1] };

/** A trunk like a round post with a right arm that hangs from it; places of the joints seen from the ground. */
function doll({ hand: wrist, grip, shaft }) {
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
  const upper = joint('upper_arm_R', spine, [-0.22, 1.5, 0]);
  const fore = joint('forearm_R', upper, [-0.3, 1.22, 0.06]);
  const hand = joint('hand_R', fore, wrist);
  const line = new THREE.Vector3(...shaft).normalize();
  joint('hand_socket_r', hand, grip).quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), line);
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

/** The doll in one pose with a staff, before and after it is fitted. */
function fitted(parts) {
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
