import * as THREE from 'three';

/** What can be struck off a body, and the joints that belong to it, the one it hangs from first; the last is half of it. */
const HAND = (side) => ['forearm', 'hand', ...['f_index', 'f_middle', 'f_pinky', 'f_ring', 'thumb'].flatMap((finger) => [1, 2, 3].map((n) => `${finger}_0${n}`))].map((name) => `${name}_${side}`); // prettier-ignore
const HEAD = ['neck', 'head_joint'];
const RIGHT = [...HAND('R'), 'hand_socket_r', 'sideArm', 'arrow', 'sleeve_R'];
const LEFT = [...HAND('L'), 'hand_socket_l', 'strap', 'string', 'sleeve_L'];
const LEG = (side) => ['shin', 'foot', 'toe'].map((name) => `${name}_${side}`);
const ARMS = ['shoulder_R', 'upper_arm_R', ...RIGHT, 'shoulder_L', 'upper_arm_L', ...LEFT];
const PARTS = {
  head: HEAD,
  right: RIGHT,
  left: LEFT,
  'right leg': LEG('R'),
  'left leg': LEG('L'),
  upper: ['spine_002', 'spine_003', 'cape', 'hem', ...HEAD, ...ARMS],
};
/** Where the parts end that are longer than wide. */
const TIPS = { right: 'hand_R', left: 'hand_L', 'right leg': 'foot_R', 'left leg': 'foot_L' };
/** Where somebody can be wounded, by joint; the rest of him is his `body`. */
const REGIONS = [
  ['head', /^(neck|head)/],
  ['leg', /^(thigh|shin|foot)_/],
];
/** What follows the rest and says nothing about where a body is. */
const SMALL = /^(f_|thumb|toe|root)/;
/** The numbers of the parts, for the shaders: 0 is the rest of the body. */
const NAMES = ['', ...Object.keys(PARTS)];
/** So many joints a body with parts may have, four in a vector. */
const MOST_JOINTS = 64;
/** Where the heart is: the first of these joints a body has. */
const HEARTS = ['spine_003', 'breast', 'thorax', 'heart', 'spine', 'ring_04'];

const nothing = () => Array.from({ length: NAMES.length }, () => new THREE.Vector4());
/** For those who stay whole. */
const WHOLE = {
  uPart: { value: new Float32Array(MOST_JOINTS) },
  uCut: { value: nothing() },
  uMass: { value: nothing() },
};

/** Where a body can be cut, and where it bleeds. Places are those of the pose the shape was made in. */
export class Parts {
  /** For the shaders: the parts of every joint, a bit for each; by part where it is cut (w: the joint) and its middle. */
  uniforms = WHOLE;
  /** By name: { number, bit, joint, cut, tip, middle, radius }; tip: { joint, at } or null. */
  known = {};
  /** Places of the body, { joint, at, region }: the heart, all of them, and those that blows are aimed at, not the arms. */
  heart;
  places;
  aims;

  /**
   * @param {THREE.Bone[]} bones
   * @param {THREE.Matrix4[]} inverses of the joints
   * @param {Record<string, number>} sockets joint numbers of what is held, by name
   * @param {THREE.BufferGeometry} shape the body
   */
  constructor(bones, inverses, sockets, shape) {
    const joints = new Map([...bones.map(({ name }, i) => [name, i]), ...Object.entries(sockets)]);
    const placeOf = (joint) => new THREE.Vector3().setFromMatrixPosition(inverses[joint].clone().invert());
    const heart = joints.get(HEARTS.find((name) => joints.has(name))) ?? 0;
    this.heart = { joint: heart, at: placeOf(heart), region: 'body' };
    const regionOf = (name) => REGIONS.find(([, joints]) => joints.test(name))?.[0] ?? 'body';
    const places = bones
      .map(({ name }, joint) => ({ name, joint, at: placeOf(joint), region: regionOf(name) }))
      .filter(({ name }) => !SMALL.test(name));
    this.places = places;
    this.aims = places.filter(({ name }) => !ARMS.includes(name));
    const last = Math.max(...joints.values());
    if (!Object.values(PARTS).every(([first]) => joints.has(first)) || last >= MOST_JOINTS) return;
    const uPart = new Float32Array(MOST_JOINTS);
    const [uCut, uMass] = [nothing(), nothing()];
    Object.entries(PARTS).forEach(([name, names], i) => {
      const number = i + 1;
      const bit = 1 << i;
      const own = names.map((joint) => joints.get(joint)).filter((joint) => joint !== undefined);
      own.forEach((joint) => (uPart[joint] += bit));
      const { middle, radius } = this.#measure(shape, new Set(own));
      const cut = placeOf(own[0]);
      const end = joints.get(TIPS[name]);
      const tip = end === undefined ? null : { joint: end, at: placeOf(end) };
      this.known[name] = { number, bit, joint: own[0], cut, tip, middle, radius };
      uCut[number].set(...cut.toArray(), own[0]);
      uMass[number].set(...middle.toArray(), radius);
    });
    this.uniforms = { uPart: { value: uPart }, uCut: { value: uCut }, uMass: { value: uMass } };
  }

  get names() {
    return Object.keys(this.known);
  }

  /** The middle of what hangs on some joints, and how thick it is. */
  #measure({ attributes: { position, skinIndex, skinWeight } }, joints) {
    const box = new THREE.Box3();
    const point = new THREE.Vector3();
    for (let i = 0; i < position.count; i++) {
      let share = 0;
      for (let k = 0; k < 4; k++) if (joints.has(skinIndex.getComponent(i, k))) share += skinWeight.getComponent(i, k);
      if (share > 0.5) box.expandByPoint(point.fromBufferAttribute(position, i));
    }
    const size = box.getSize(new THREE.Vector3()).toArray().sort((a, b) => a - b); // prettier-ignore
    return { middle: box.getCenter(new THREE.Vector3()), radius: size[0] / 2 };
  }
}
