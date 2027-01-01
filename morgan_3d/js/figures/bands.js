import * as THREE from 'three';
import { STRAP, surfaceOf } from './strap.js';

/**
 * The leather bands that hold a shield on the forearm: each goes round the arm, and both its ends are fastened in the
 * shield. Seen from the joint of the shield, see strap.js.
 */

/** Where they are: one in the middle of the forearm, one above the wrist, shares of it. */
const PLACES = [0.46, 0.84];
/** So much of the forearm on either side of it a band has to fit round. */
const AROUND = 0.12;
/** How wide and how thick they are, and how loose, metres. */
const [WIDE, THICK, LOOSE] = [0.034, 0.005, 0.004];
/** A wide sleeve is gathered: no band is farther than this from the line along the forearm, metres. */
const MOST = 0.1;

/** The side of some points that looks away from the shield, as the tightest line round them from the left to the right. */
function halfRound(points) {
  const line = [];
  const turns = (a, b, c) => (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) > 0;
  for (const point of points.sort((a, b) => a.x - b.x || a.y - b.y)) {
    while (line.length > 1 && !turns(line.at(-2), line.at(-1), point)) line.pop();
    line.push(point);
  }
  return line;
}

/** How deep in the shield the end of a band is that goes into it here: halfway between its back and its front. */
function depthAt(shield, { x, y }) {
  const from = new THREE.Vector3(x, y, -1);
  const hits = new THREE.Raycaster(from, new THREE.Vector3(0, 0, 1)).intersectObject(shield);
  const [back, front] = [hits.find(({ point }) => point.z > 0) ?? hits[0], hits.at(-1)];
  return back ? (back.point.z + front.point.z) / 2 : 0;
}

/** One band along a line of points, as wide as `along`. */
function ribbon(line, along) {
  const [position, normal, index] = [[], [], []];
  const side = along.clone().multiplyScalar(WIDE / 2);
  const out = line.map((_, i) => {
    const way = line[Math.min(i + 1, line.length - 1)].clone().sub(line[Math.max(i - 1, 0)]);
    return way.cross(along).normalize();
  });
  /** One of its four long sides, between the edges a and b: shares of its width and of its thickness. */
  const face = (a, b, looks) => {
    const first = position.length / 3;
    line.forEach((point, i) => {
      for (const [wide, thick] of [a, b]) {
        position.push(
          ...point
            .clone()
            .addScaledVector(side, wide)
            .addScaledVector(out[i], thick * THICK),
        );
        normal.push(...looks(out[i]));
      }
      const at = first + 2 * i;
      if (i) index.push(at - 2, at - 1, at, at, at - 1, at + 1);
    });
  };
  const [near, far] = [along.clone().negate(), along];
  face([1, 1], [-1, 1], (way) => way);
  face([-1, 0], [1, 0], (way) => way.clone().negate());
  face([-1, 1], [-1, 0], () => near);
  face([1, 0], [1, 1], () => far);
  return { position, normal, index };
}

/**
 * @param {THREE.Object3D} root the figure in the pose its shape was made in, with the joint for its shield
 * @param {THREE.Bone[]} bones
 * @param {THREE.BufferGeometry} body its closed shape, metres, with skinIndex and skinWeight
 * @param {THREE.BufferGeometry} shape the shield, metres, as it lies on the arm
 */
export function bandsOf(root, bones, body, shape) {
  const strap = root.getObjectByName(STRAP);
  const [fore, hand] = ['forearm_L', 'hand_L'].map((name) => root.getObjectByName(name));
  const long = hand.position.length();
  const surface = surfaceOf(fore, hand, bones, body);
  const shield = new THREE.Mesh(shape, new THREE.MeshBasicMaterial({ side: THREE.DoubleSide }));
  const turn = strap.quaternion.clone().invert();
  const along = new THREE.Vector3(1, 0, 0).applyQuaternion(turn);
  const [position, normal, index] = [[], [], []];
  for (const place of PLACES) {
    // the arm seen along itself: x across it, y towards the shield
    const round = surface
      .filter(({ x, y }) => Math.abs(x / long - place) < AROUND && y < strap.position.y)
      .map(({ y, z }) => new THREE.Vector2(z, y))
      .map((point) => point.setLength(Math.min(point.length() + LOOSE, MOST)));
    if (round.length < 3) continue;
    const line = halfRound(round);
    const seen = ({ x, y }) => new THREE.Vector3(place * long, y, x).sub(strap.position).applyQuaternion(turn);
    const ends = [line[0], line.at(-1)].map(({ x }) => seen({ x, y: strap.position.y }));
    for (const end of ends) end.z = depthAt(shield, end);
    const band = ribbon([ends[0], ...line.map(seen), ends[1]], along);
    const first = position.length / 3;
    position.push(...band.position);
    normal.push(...band.normal);
    index.push(...band.index.map((i) => first + i));
  }
  const bands = new THREE.BufferGeometry().setIndex(index);
  for (const [name, numbers] of Object.entries({ position, normal }))
    bands.setAttribute(name, new THREE.Float32BufferAttribute(numbers, 3));
  return bands;
}
