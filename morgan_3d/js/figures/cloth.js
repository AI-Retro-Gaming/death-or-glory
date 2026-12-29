import * as THREE from 'three';

/** What cloaks (cape.js) and wide sleeves (sleeve.js) have in common: cloth on joints of its own. */

/** Over how many moments cloth swings. */
const SWING = 2;
const NEAR = Array.from({ length: 2 * SWING + 1 }, (_, k) => k - SWING);

const { euclideanModulo, clamp } = THREE.MathUtils;

/** What a list holds before its first and after its last moment: the round begins anew, or it stands still. */
export const at = (list, i, loop) => list[loop ? euclideanModulo(i, list.length - 1) : clamp(i, 0, list.length - 1)];

/** What a list holds around every moment. */
export const around = (list, loop) => list.map((_, i) => NEAR.map((k) => at(list, i + k, loop)));

export const mean = (values) => values.reduce((sum, value) => sum + value, 0) / values.length;

/** How much of a point belongs to which joint. */
function sharesOf({ skinIndex, skinWeight }, i) {
  const shares = new Map();
  for (let k = 0; k < 4; k++) {
    const [bone, share] = [skinIndex.getComponent(i, k), skinWeight.getComponent(i, k)];
    if (share) shares.set(bone, (shares.get(bone) ?? 0) + share);
  }
  return shares;
}

/**
 * The same shape with some of its cloth on other joints.
 * @param {THREE.BufferGeometry} shape
 * @param {(shares: Map<number, number>, point: THREE.Vector3) => void} share changes how much of a point belongs to what
 * @param {{ own: number[], body: number }} joints those of the cloth, and one of the body
 */
export function rehung(shape, share, { own, body }) {
  const { position } = shape.attributes;
  const index = new Uint8Array(position.count * 4);
  const weight = new Uint8Array(position.count * 4);
  const point = new THREE.Vector3();
  const isOwn = (bone) => own.includes(bone);
  for (let i = 0; i < position.count; i++) {
    const shares = sharesOf(shape.attributes, i);
    share(shares, point.fromBufferAttribute(position, i));
    const most = [...shares].sort(([, a], [, b]) => b - a).slice(0, 4); // prettier-ignore
    // the shaders tell by the first joint whether something is part of the body
    most.sort(([a], [b]) => isOwn(a) - isOwn(b));
    if (isOwn(most[0][0])) most.unshift([body, 0]);
    const sum = most.reduce((all, [, part]) => all + part, 0);
    const bytes = most.map(([, part]) => Math.round((255 * part) / sum));
    bytes[bytes.indexOf(Math.max(...bytes))] += 255 - bytes.reduce((a, b) => a + b, 0);
    most.forEach(([bone], k) => (index[i * 4 + k] = bone));
    weight.set(bytes, i * 4);
  }
  const out = new THREE.BufferGeometry().copy(shape);
  out.setAttribute('skinIndex', new THREE.BufferAttribute(index, 4));
  out.setAttribute('skinWeight', new THREE.BufferAttribute(weight, 4, true));
  return out;
}
