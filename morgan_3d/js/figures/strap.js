import * as THREE from 'three';

/**
 * A shield is strapped to the left forearm: it lies on the outer side of it and looks where that side looks. Its place
 * is a joint of its own, `strap`, and goes wherever the forearm goes.
 */
export const STRAP = 'strap';

/** Its middle: so far along the forearm, as a share of it, so that elbow and fist are behind the shield. */
const ALONG = 0.72;
/** Seen from the forearm: where the top of the shield points, so that it is upright in the guard, and where it looks. */
const TOP = new THREE.Vector3(0.43, 0, 0.9).normalize();
const OUT = new THREE.Vector3(0, 1, 0);
/** What lies on the back of it: the thickest part of the arm between these shares of the forearm, but for some points. */
const UNDER = [0.3, 1.2];
const MOST = 0.9;
/** From here to there, metres from the middle, the back of a shield is free of its grip. */
const BACK = [0.1, 0.24];

/** The points of a body that belong to the forearm and the hand, seen from the forearm. */
export function surfaceOf(fore, hand, bones, { attributes: { position, skinIndex, skinWeight } }) {
  const own = [fore, hand].map((bone) => bones.indexOf(bone));
  const inverse = fore.matrixWorld.clone().invert();
  const points = [];
  for (let i = 0; i < position.count; i++) {
    const shares = [0, 1, 2, 3].filter((k) => own.includes(skinIndex.getComponent(i, k)));
    if (shares.reduce((sum, k) => sum + skinWeight.getComponent(i, k), 0) < 0.5) continue;
    points.push(new THREE.Vector3().fromBufferAttribute(position, i).applyMatrix4(inverse));
  }
  return points;
}

/** How far the surface of the arm is from the line along the forearm, on its outer side, metres. */
function thickness(fore, hand, bones, shape) {
  const length = hand.position.length();
  const heights = surfaceOf(fore, hand, bones, shape)
    .filter(({ x, y }) => x > UNDER[0] * length && x < UNDER[1] * length && y > 0)
    .map(({ y }) => y)
    .sort((a, b) => a - b);
  return heights[Math.floor(MOST * heights.length)] ?? 0;
}

/**
 * Gives a figure the joint for its shield, if it has none yet.
 * @param {THREE.Object3D} root the figure in the pose its shape was made in
 * @param {THREE.Bone[]} bones
 * @param {THREE.BufferGeometry} shape the closed shape of the body, metres, with skinIndex and skinWeight
 */
export function strapTo(root, bones, shape) {
  const [fore, hand] = ['forearm_L', 'hand_L'].map((name) => root.getObjectByName(name));
  if (!fore || !hand || root.getObjectByName(STRAP)) return;
  const strap = Object.assign(new THREE.Object3D(), { name: STRAP });
  strap.position.set(ALONG * hand.position.length(), thickness(fore, hand, bones, shape), 0);
  const axes = new THREE.Matrix4().makeBasis(new THREE.Vector3().crossVectors(TOP, OUT), TOP, OUT);
  strap.quaternion.setFromRotationMatrix(axes);
  fore.add(strap);
  strap.updateMatrixWorld(true);
}

/** Where the back of a shield is, which its file shows as somebody sees it who looks along z at its front, metres. */
export function backOf({ attributes: { position } }) {
  let back = Infinity;
  for (let i = 0; i < position.count; i++) {
    const far = Math.hypot(position.getX(i), position.getY(i));
    if (far > BACK[0] && far < BACK[1]) back = Math.min(back, position.getZ(i));
  }
  return Number.isFinite(back) ? back : 0;
}
