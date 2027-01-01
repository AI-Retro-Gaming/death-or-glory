import * as THREE from 'three';

/** What somebody holds, as far as its shape matters to others: how far it reaches and where it can be touched. */

/** So far apart are the places where it can be touched, metres. */
const SPACING = 0.05;

/** All points of a thing that is made of several shapes, a blade, a guard and a grip; undefined if it has none. */
export function wholeOf(shapes) {
  if (shapes.length < 2) return shapes[0];
  const points = shapes.flatMap(({ attributes }) => Array.from(attributes.position.array));
  return new THREE.BufferGeometry().setAttribute('position', new THREE.Float32BufferAttribute(points, 3));
}

function boxOf(shape) {
  shape.computeBoundingBox();
  return shape.boundingBox;
}

/** How far a thing reaches beyond the hand, metres. */
export const reachOf = (shape) => (shape ? boxOf(shape).max.y : 0);

const steps = (from, to) => {
  const count = Math.max(1, Math.round((to - from) / SPACING));
  return Array.from({ length: count + 1 }, (_, i) => from + ((to - from) * i) / count);
};

/**
 * Places all over a thing, seen from the hand: along a weapon from one end to the other, or on a round one such as a
 * shield as far as its rim.
 * @param {THREE.BufferGeometry | undefined} shape
 * @param {boolean} [isFlat]
 */
export function placesOn(shape, isFlat = false) {
  if (!shape) return [];
  const { min, max } = boxOf(shape);
  if (!isFlat) return steps(min.y, max.y).map((y) => new THREE.Vector3(0, y, 0));
  const [middle, size] = [max.clone().add(min).multiplyScalar(0.5), max.clone().sub(min)];
  const [, a, b] = ['x', 'y', 'z'].sort((one, other) => size[one] - size[other]); // without the one it is thin in
  const isOn = (p) => Math.hypot((p[a] - middle[a]) / size[a], (p[b] - middle[b]) / size[b]) <= 0.5;
  return steps(min[a], max[a])
    .flatMap((u) => steps(min[b], max[b]).map((v) => Object.assign(middle.clone(), { [a]: u, [b]: v })))
    .filter(isOn);
}
