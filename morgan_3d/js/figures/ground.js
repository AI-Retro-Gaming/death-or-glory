import * as THREE from 'three';

/** So many points of a body say where it touches the ground, and which share of them may be below it: hems, fingers. */
const POINTS = 900;
const BELOW = 0.012;

/** Farther than this from the limb that moves it is a cloak or a wing, in heights of a body. */
const CLOTH = 0.14;

/** Cloth that hangs from the trunk down to here belongs to a cloak or a robe, in heights of a body. */
const FEET = 0.2;

const matrix = new THREE.Matrix4();

/** Whether somebody wears a cloak or a robe down to the feet: it would stand off like a board when he falls on his face. */
export function isRobed(bones, { attributes: { position, skinIndex, skinWeight } }, height) {
  const isTrunk = bones.map(({ name }) => /^(hips|spine)/.test(name));
  return Array.from({ length: position.count }, (_, i) => i).some(
    (i) =>
      position.getY(i) < FEET * height &&
      [0, 1, 2, 3].some((k) => skinWeight.getComponent(i, k) > 0.5 && isTrunk[skinIndex.getComponent(i, k)]),
  );
}

/** The lowest somebody gets to from each moment on: whoever flies comes down to it, whoever is in the ground out of it. */
export function levelsAhead(heights) {
  let low = Infinity;
  const ahead = heights.map((_, i) => (low = Math.min(low, heights.at(-1 - i)))).reverse();
  return heights.map((height, i) => Math.min(height, Math.max(0, ahead[i])));
}

/** Lets those who fall lie on the ground: one body is thicker than the one a movement was made on, another thinner. */
export class Ground {
  #bones;
  #inverses;
  #liesAt;
  #points = [];
  #standing;

  /**
   * @param {object} body
   * @param {THREE.Bone[]} body.bones
   * @param {THREE.Matrix4[]} body.inverses of the joints
   * @param {THREE.BufferGeometry} body.shape
   * @param {number} body.height
   * @param {(clip: string) => 'start' | 'end' | null} body.liesAt when somebody lies on the ground in a movement
   */
  constructor({ bones, inverses, shape, height, liesAt }) {
    this.#bones = bones;
    this.#inverses = inverses;
    this.#liesAt = liesAt;
    const { position, skinIndex, skinWeight } = shape.attributes;
    const limbs = this.#limbs();
    const nearest = new THREE.Vector3();
    const isCloth = (at, [bone]) =>
      limbs[bone].length > 0 &&
      limbs[bone].every((limb) => limb.closestPointToPoint(at, true, nearest).distanceTo(at) > CLOTH * height);
    const step = Math.max(1, Math.floor(position.count / POINTS));
    for (let i = 0; i < position.count; i += step) {
      const parts = [0, 1, 2, 3]
        .map((k) => [skinIndex.getComponent(i, k), skinWeight.getComponent(i, k)])
        .filter(([, share]) => share > 0)
        .sort(([, a], [, b]) => b - a);
      const at = new THREE.Vector3().fromBufferAttribute(position, i);
      if (!isCloth(at, parts[0])) this.#points.push({ at, parts });
    }
    this.#standing = this.#lowest(this.#points.map(({ at }) => at.y));
  }

  /** Whether somebody lies on the ground in a movement: then cloaks and hems stay above it. */
  isIn(clip) {
    return !!this.#liesAt(clip);
  }

  /**
   * How far a body has to come down in every moment of a movement, metres; null when it stands in it.
   * @param {(moment: number) => void} show moves the joints
   */
  over(clip, count, show) {
    const when = this.#liesAt(clip);
    if (!when) return null;
    const heights = Array.from({ length: count }, (_, i) => {
      show(i);
      return this.#height();
    });
    return when === 'end' ? levelsAhead(heights) : levelsAhead(heights.reverse()).reverse();
  }

  /** The lines from each bone to those next to it, in the pose the shape was made in. */
  #limbs() {
    const places = this.#inverses.map((inverse) =>
      new THREE.Vector3().setFromMatrixPosition(matrix.copy(inverse).invert()),
    );
    const isNext = (a, b) => a.parent === b && b.name !== 'root';
    return this.#bones.map((bone, i) =>
      this.#bones.flatMap((other, k) =>
        isNext(bone, other) || isNext(other, bone) ? [new THREE.Line3(places[i], places[k])] : [],
      ),
    );
  }

  /** How much higher than in the pose the shape was made in the lowest points are. */
  #height() {
    const rows = this.#bones.map(({ matrixWorld }, i) => {
      const { elements } = matrix.multiplyMatrices(matrixWorld, this.#inverses[i]);
      return [1, 5, 9, 13].map((k) => elements[k]);
    });
    const heightOf = ({ at, parts }) =>
      parts.reduce((sum, [bone, share]) => {
        const [a, b, c, d] = rows[bone];
        return sum + share * (a * at.x + b * at.y + c * at.z + d);
      }, 0);
    return this.#lowest(this.#points.map(heightOf)) - this.#standing;
  }

  #lowest(heights) {
    return heights.sort((a, b) => a - b)[Math.floor(heights.length * BELOW)];
  }
}
