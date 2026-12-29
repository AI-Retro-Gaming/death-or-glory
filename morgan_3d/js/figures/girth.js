import * as THREE from 'three';

/** The joints that carry the body; arms, hands and feet give way to what is held. */
const TRUNK = ['hips', 'spine_001', 'spine_002', 'spine_003', 'neck', 'head_joint'];
const LEGS = ['thigh_L', 'thigh_R', 'shin_L', 'shin_R'];
const HEIGHTS = 12;
const ANGLES = 16;
/** Metres between the points that are taken from the surface. */
const GRAIN = 0.03;
/** What stands off so many times farther at the sides and the back than the chest and the belly do is a cloak. */
const CLOAK = 1.2;

/** The points of a shape, close enough to each other: every triangle is divided. Calls `visit(point, vertex)`. */
function scan({ index, attributes: { position } }, visit) {
  const [a, b, c, p] = Array.from({ length: 4 }, () => new THREE.Vector3());
  for (let i = 0; i < index.count; i += 3) {
    const corners = [a, b, c].map((corner, k) => {
      corner.fromBufferAttribute(position, index.getX(i + k));
      return index.getX(i + k);
    });
    const parts = Math.min(8, Math.ceil(Math.max(a.distanceTo(b), b.distanceTo(c), c.distanceTo(a)) / GRAIN));
    for (let u = 0; u <= parts; u++)
      for (let v = 0; v <= parts - u; v++) {
        const w = parts - u - v;
        p.set(0, 0, 0)
          .addScaledVector(a, u / parts)
          .addScaledVector(b, v / parts)
          .addScaledVector(c, w / parts);
        visit(p, corners[u >= v && u >= w ? 0 : v >= w ? 1 : 2]);
      }
  }
}

/** One part of the body: how far its surface is from the line along its joint, by height and direction. */
class Part {
  #bone;
  #frame;
  #low = Infinity;
  #high = -Infinity;
  #points = [];
  #radii = new Float32Array(HEIGHTS * ANGLES);
  #most = 0;
  #inverse = new THREE.Matrix4();

  /** @param {THREE.Bone} bone with its place at rest @param {THREE.Vector3} end where the part leads to */
  constructor(bone, end) {
    this.#bone = bone;
    const along = bone.worldToLocal(end.clone()).normalize();
    const turn = new THREE.Quaternion().setFromUnitVectors(along, new THREE.Vector3(0, 1, 0));
    this.#frame = new THREE.Matrix4().makeRotationFromQuaternion(turn);
    this.moved();
  }

  /** The figure has another pose. */
  moved() {
    this.#inverse.copy(this.#bone.matrixWorld).invert().premultiply(this.#frame);
  }

  add(point) {
    const p = point.clone().applyMatrix4(this.#inverse);
    this.#low = Math.min(this.#low, p.y);
    this.#high = Math.max(this.#high, p.y);
    this.#points.push(p);
  }

  /** All points are known: the table is filled, directions without a point take over from their neighbours. */
  close() {
    for (const p of this.#points) {
      const cell = this.#row(p.y) * ANGLES + this.#column(p);
      this.#radii[cell] = Math.max(this.#radii[cell], Math.hypot(p.x, p.z));
    }
    this.#points = [];
    for (let row = 0; row < HEIGHTS; row++) {
      const ring = this.#radii.slice(row * ANGLES, (row + 1) * ANGLES);
      const near = (column) => {
        for (let step = 1; step < 4; step++) {
          const both = [ring.at(column - step), ring[(column + step) % ANGLES]].filter(Boolean);
          if (both.length) return Math.min(...both);
        }
        return 0;
      };
      ring.forEach((radius, column) => (this.#radii[row * ANGLES + column] = radius || near(column)));
    }
    this.#most = Math.max(...this.#radii);
  }

  /**
   * How deep a point is inside and which way leads out: rather towards `hand`, so that what is held stays on its side.
   * @returns {number} metres; `out` becomes the way, seen from the world
   */
  depth(point, hand, out) {
    const p = (Part.#p ??= new THREE.Vector3()).copy(point).applyMatrix4(this.#inverse);
    if (p.y < this.#low || p.y > this.#high || Math.hypot(p.x, p.z) > this.#most) return 0;
    if (Math.hypot(p.x, p.z) >= this.#radius(p)) return 0;
    const side = (Part.#side ??= new THREE.Vector3()).copy(hand).applyMatrix4(this.#inverse).setY(0).normalize();
    out.set(p.x, 0, p.z).normalize().add(side).setY(0);
    if (out.lengthSq() < 0.01) out.copy(side);
    out.normalize();
    const deep = this.#radius({ x: out.x, y: p.y, z: out.z }) - (p.x * out.x + p.z * out.z);
    out.transformDirection((Part.#back ??= new THREE.Matrix4()).copy(this.#inverse).invert());
    return Math.max(0, deep);
  }
  static #p;
  static #side;
  static #back;

  #row(y) {
    const share = (y - this.#low) / Math.max(1e-6, this.#high - this.#low);
    return Math.min(HEIGHTS - 1, Math.max(0, Math.floor(share * HEIGHTS)));
  }

  #column({ x, z }) {
    return Math.floor((Math.atan2(z, x) / (2 * Math.PI) + 1) * ANGLES) % ANGLES;
  }

  #radius(p) {
    return this.#radii[this.#row(p.y) * ANGLES + this.#column(p)];
  }
}

/** The room a figure takes up in its clothes, in any pose: trunk, head and legs; a cloak gives way. */
export class Girth {
  #parts;

  /**
   * @param {THREE.Bone[]} bones in the pose the shape was made in
   * @param {THREE.BufferGeometry} shape metres, with skinIndex and skinWeight
   */
  constructor(bones, shape) {
    const parts = new Map();
    const places = bones.map((bone) => new THREE.Vector3().setFromMatrixPosition(bone.matrixWorld));
    for (const [i, bone] of bones.entries()) {
      if (![...TRUNK, ...LEGS].includes(bone.name)) continue;
      const at = places[i];
      const next = bone.children.find((child) => TRUNK.includes(child.name) || /^(shin|foot)/.test(child.name));
      const end = next ? new THREE.Vector3().setFromMatrixPosition(next.matrixWorld) : at.clone().setY(at.y + 1);
      parts.set(i, new Part(bone, end));
    }
    const { skinIndex, skinWeight } = shape.attributes;
    const carrier = (vertex) => {
      const shares = [0, 1, 2, 3].map((k) => skinWeight.getComponent(vertex, k));
      return skinIndex.getComponent(vertex, shares.indexOf(Math.max(...shares)));
    };
    const isTrunk = bones.map(({ name }) => /^(hips|spine)/.test(name));
    const offset = ({ x, z }, bone) => ({ aside: Math.abs(x - places[bone].x), ahead: z - places[bone].z });
    let front = 0;
    scan(shape, (point, vertex) => {
      const bone = carrier(vertex);
      const { aside, ahead } = offset(point, bone);
      if (isTrunk[bone] && ahead > aside) front = Math.max(front, ahead);
    });
    const isCloak = (point, bone) => {
      const { aside, ahead } = offset(point, bone);
      return isTrunk[bone] && ahead < aside && Math.hypot(aside, ahead) > CLOAK * front;
    };
    scan(shape, (point, vertex) => {
      const bone = carrier(vertex);
      if (!isCloak(point, bone)) parts.get(bone)?.add(point);
    });
    this.#parts = [...parts.values()];
    this.#parts.forEach((part) => part.close());
  }

  /** The figure has another pose. */
  moved() {
    this.#parts.forEach((part) => part.moved());
  }

  /** How deep a point is in the body, metres; `out` becomes the way out. */
  depth(point, hand, out) {
    let deepest = 0;
    for (const part of this.#parts) {
      const way = (Girth.#way ??= new THREE.Vector3());
      const deep = part.depth(point, hand, way);
      if (deep <= deepest) continue;
      deepest = deep;
      out.copy(way);
    }
    return deepest;
  }
  static #way;
}
