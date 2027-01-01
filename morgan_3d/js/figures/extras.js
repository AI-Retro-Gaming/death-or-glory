import * as THREE from 'three';

/**
 * Joints a figure has beyond those of its body, for what is only seen or bends in some movements: `sideArm`, `string`
 * and `arrow`. Each tells its place in a moment of a movement; what is not seen is so small that nobody sees it.
 */

/** When an archer takes an arrow, has it in the hand, on the string, and lets it go, seconds of the movement. */
const SHOT = { clip: 'bow_shot', takes: 0.3, has: 0.42, nocks: 0.55, looses: 1.3 };
/** Seen from the hand that holds the bow: the middle of the string at rest, and where the arrow lies beside the grip. */
const STRING = new THREE.Vector3(0, 0, -0.224);
const REST = new THREE.Vector3(-0.02, 0.035, 0);
/** From the middle of an arrow to its end, metres. */
const HALF = 0.38;

const tail = new THREE.Vector3();
const tip = new THREE.Vector3();
const [x, y, z] = [new THREE.Vector3(), new THREE.Vector3(), new THREE.Vector3()];
const turn = new THREE.Matrix4();

/** The joint of what hangs in the right hand and is only seen in some movements. */
export const SIDE_ARM = 'sideArm';

class SideArm {
  #hand;
  #clips;

  constructor(hand, clips) {
    this.#hand = hand;
    this.#clips = new Set(clips);
  }

  place({ clip }, out) {
    out.copy(this.#hand.matrixWorld);
    if (!this.#clips.has(clip)) out.scale(x.setScalar(0));
  }
}

/** The middle of the string: where the bow holds it, or in the hand that draws it. */
class Bowstring {
  #bow;
  #hand;

  constructor(bow, hand) {
    this.#bow = bow;
    this.#hand = hand;
  }

  place({ clip, time }, out) {
    out.copy(this.#bow.matrixWorld);
    if (clip !== SHOT.clip || time < SHOT.nocks || time > SHOT.looses) return;
    const drawn = this.#bow.worldToLocal(tail.setFromMatrixPosition(this.#hand.matrixWorld)).sub(STRING);
    if (drawn.z < 0) out.multiply(turn.makeTranslation(drawn));
  }
}

/** The arrow: in the hand, then with its end on the string and beside the grip of the bow. */
class Arrow {
  #bow;
  #hand;
  #string;

  constructor(bow, hand, string) {
    this.#bow = bow;
    this.#hand = hand;
    this.#string = string;
  }

  place(moment, out) {
    const { clip, time } = moment;
    if (time < SHOT.nocks) tail.setFromMatrixPosition(this.#hand.matrixWorld);
    else {
      this.#string.place(moment, out);
      tail.copy(STRING).applyMatrix4(out);
    }
    tip.copy(REST).applyMatrix4(this.#bow.matrixWorld);
    y.subVectors(tip, tail).normalize();
    x.setFromMatrixColumn(this.#bow.matrixWorld, 0);
    z.crossVectors(x, y).normalize();
    x.crossVectors(y, z);
    out.makeBasis(x, y, z).setPosition(tail.addScaledVector(y, HALF));
    const isSeen = clip === SHOT.clip && time <= SHOT.looses;
    out.scale(x.setScalar(isSeen ? THREE.MathUtils.smoothstep(time, SHOT.takes, SHOT.has) : 0));
  }
}

/**
 * The extra joints a figure needs, by name.
 * @param {THREE.Object3D} root the figure with its joints
 * @param {{ joint?: string, drawn?: string[] }[]} held what it holds; drawn: the movements in which a side arm is seen
 */
export function extrasOf(root, held) {
  const [hand, bow] = ['hand_socket_r', 'hand_socket_l'].map((name) => root.getObjectByName(name));
  const sideArm = held.find(({ joint }) => joint === SIDE_ARM);
  const extras = {};
  if (hand && sideArm) extras[SIDE_ARM] = new SideArm(hand, sideArm.drawn);
  if (hand && bow && held.some(({ joint }) => joint === 'arrow')) {
    extras.string = new Bowstring(bow, hand);
    extras.arrow = new Arrow(bow, hand, extras.string);
  }
  return extras;
}

/** Share of a point of the string that goes with its middle: none at the ends of the bow. */
export const slackOf = (height, half) => Math.max(0, 1 - Math.abs(height) / half);
