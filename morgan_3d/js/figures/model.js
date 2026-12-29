import * as THREE from 'three';
import { Cape } from './cape.js';
import { Copies } from './copies.js';
import { extrasOf, slackOf } from './extras.js';
import { Fit } from './fit.js';
import { Ground, isRobed } from './ground.js';
import { Parts } from './parts.js';
import { Poses } from './poses.js';
import { Sleeve } from './sleeve.js';
import { VEIL, cloth, points, pose } from './shaders.js';

/** Numbers per copy, see shaders.js. */
const WIDTHS = { iPlace: 4, iPose: 4, iWear: 4 };
/** Figures are drawn when the land stands, and before them what shines through it of those who are hidden. */
const ORDER = { veil: 500, figure: 501 };
/** Layer of what the water mirrors. */
const MIRRORED = 1;
/** Turns a shield from the bent arm to the hanging one: upright, its front away from the body. */
const ASIDE = new THREE.Matrix4().set(0, 0, 1, 0.045, -1, 0, 0, 0, 0, -1, 0, 0, 0, 0, 0, 1);

/** How far a thing reaches beyond the hand that holds it, metres. */
function reachOf(shape) {
  shape?.computeBoundingBox();
  return shape?.boundingBox.max.y ?? 0;
}

/** Points in metres, as they lie in the file: it stores them packed, every shape with its own scale, and may turn them. */
export function metres(geometry, matrix) {
  const out = geometry.clone();
  const { position } = geometry.attributes;
  const array = new Float32Array(position.count * 3);
  const p = new THREE.Vector3();
  for (let i = 0; i < position.count; i++)
    p.fromBufferAttribute(position, i)
      .applyMatrix4(matrix)
      .toArray(array, i * 3);
  out.setAttribute('position', new THREE.BufferAttribute(array, 3));
  out.attributes.normal.applyNormalMatrix(new THREE.Matrix3().getNormalMatrix(matrix));
  if (geometry.attributes.tangent) out.deleteAttribute('tangent');
  return out;
}

/** The thing follows one joint; the string of a bow also its middle, `string`. */
function heldBy(geometry, joint, string) {
  const { position } = geometry.attributes;
  const index = new Uint8Array(position.count * 4);
  const weight = new Uint8Array(position.count * 4);
  if (string !== undefined) geometry.computeBoundingBox();
  for (let i = 0; i < position.count; i++) {
    const slack = string === undefined ? 0 : slackOf(position.getY(i), geometry.boundingBox.max.y);
    index.set([joint, string ?? 0], i * 4);
    weight.set([255 - Math.round(255 * slack), Math.round(255 * slack)], i * 4);
  }
  geometry.setAttribute('skinIndex', new THREE.BufferAttribute(index, 4));
  geometry.setAttribute('skinWeight', new THREE.BufferAttribute(weight, 4, true));
  return geometry;
}

const meshesOf = (node) => {
  const found = [];
  node?.traverse((child) => child.isMesh && found.push(child));
  return found;
};

/**
 * One kind of figure with what it holds: its movements and its shapes from near to far. Any number of copies of it can
 * be drawn (crowd.js).
 */
export class Model {
  /** Lists of copies for each step of detail: near, less, far, dot; what is seen through walls; shadows by cascade. */
  steps = { near: [], less: [], far: [], dot: [], veil: [], shadow: [] };
  /** Resolves when it can be seen without a jolt. */
  ready = Promise.resolve();
  #group;
  #materials = [];
  #geometries = [];
  #light;
  #relief;
  #burns;
  #metal;
  #cape;
  /** Wide sleeves, by the names of their joints. */
  #sleeves = {};

  /**
   * @param {object} parts
   * @param {import('three/addons/loaders/GLTFLoader.js').GLTF} parts.file the figure
   * @param {{ file: object, hand: 'r' | 'l', aside?: boolean, isFlat?: boolean, joint?: string, drawn?: string[] }[]}
   *   parts.held weapons, shield; aside: the arm hangs down and carries the shield at the side; joint: it does not hang
   *   on the hand but on one of extras.js; drawn: the movements in which a side arm is seen
   * @param {Map<string, THREE.AnimationClip>} parts.clips
   * @param {(clip: string) => boolean} parts.isTwoHanded whether both hands hold the weapon in a movement
   * @param {(clip: string) => 'start' | 'end' | null} parts.liesAt when somebody lies on the ground in a movement
   * @param {(clip: string) => ({ hit: number, duration: number } | null)} parts.strokeOf when the weapon hits, if it does
   * @param {THREE.Group} parts.group where the copies are drawn
   * @param {object} parts.light { shared, VIS } of the scenery
   * @param {THREE.Scene[]} parts.movers for each shadow map: where what throws a shadow in it is drawn
   * @param {THREE.Texture} parts.relief
   * @param {boolean} [parts.burns] made of fire: it shines and throws no shadow
   * @param {boolean} [parts.sleeves] whether it has wide sleeves that hang
   * @param {boolean} [parts.metal] whether what its file calls metal is some: scales, fur and cloth are not
   */
  constructor({
    file,
    held,
    clips,
    isTwoHanded,
    liesAt,
    strokeOf,
    group,
    light,
    movers,
    relief,
    burns = false,
    sleeves = false,
    metal = true,
  }) {
    this.#group = group;
    this.#light = light;
    this.#relief = relief;
    this.#burns = burns;
    this.#metal = +metal;
    this.height = file.asset.extras?.height ?? 1.8;
    const root = file.scene;
    root.updateMatrixWorld(true);
    const skeleton = this.#skeleton(root);
    const cast = this.#shape(meshesOf(root.getObjectByName('cast'))[0]);
    this.#cape = Cape.of(skeleton, cast);
    if (sleeves) for (const side of ['L', 'R']) this.#sleeves[`sleeve_${side}`] = new Sleeve(skeleton, side, cast);
    const hanging = Object.entries(this.#sleeves).map(([name, { extra }]) => [name, extra]);
    const extras = { ...extrasOf(root, held), ...this.#cape?.extras, ...Object.fromEntries(hanging) };
    this.poses = new Poses(root, skeleton, clips, extras);
    this.isRobed = isRobed(skeleton.bones, cast, this.height);
    this.parts = new Parts(skeleton.bones, skeleton.boneInverses, this.poses.sockets, cast);
    this.#addFigure(root, cast, movers);
    const things = held
      .map(({ file: thing, hand, aside, isFlat, joint = `hand_socket_${hand}` }) => ({
        hand,
        isFlat,
        joint,
        shape: this.#addThing(thing.scene, this.poses.sockets[joint], aside, movers),
      }))
      .filter(({ joint }) => joint.startsWith('hand_'));
    const reachIn = (side) => reachOf(things.find(({ hand, shape }) => hand === side && shape)?.shape);
    this.reach = { r: reachIn('r'), l: reachIn('l') };
    const body = { bones: skeleton.bones, inverses: skeleton.boneInverses, shape: cast };
    this.poses.ground = new Ground({ ...body, height: this.height, liesAt });
    this.poses.fit = this.#fitted(things, { root, bones: skeleton.bones, shape: cast, isTwoHanded, strokeOf });
  }

  /** All copies that are drawn into the picture; the shadows are chosen apart from them. */
  get seen() {
    const { near, less, far, dot, veil } = this.steps;
    return [...new Set([...near, ...less, ...far, ...dot, ...veil].map((part) => part.copies))];
  }

  /** What it is drawn with into the picture and into the shadow maps. */
  get meshes() {
    const meshes = (parts) => parts.map(({ mesh }) => mesh);
    return [meshes(this.seen), meshes(this.steps.shadow.flat())];
  }

  dispose() {
    [...this.seen, ...this.steps.shadow.flat()].forEach((copies) => copies.dispose());
    this.#materials.forEach((material) => material.dispose());
    this.#geometries.forEach((geometry) => geometry.dispose());
    this.poses.dispose();
  }

  /** What puts a copy into its shape: the movements, and where it can be cut. */
  get #form() {
    return { tPose: this.poses.texture, ...this.parts.uniforms };
  }

  /** Fits the movements to the body and what it holds; an animal has movements of its own. */
  #fitted(things, body) {
    const held = things.filter(({ shape }) => shape);
    return held.length ? new Fit({ ...body, held }) : null;
  }

  /** The joints with inverses in metres: the rest pose of the file is the pose the shapes were made in. */
  #skeleton(root) {
    const [any] = meshesOf(root).filter((mesh) => mesh.isSkinnedMesh);
    const { bones } = any.skeleton;
    return { bones, boneInverses: bones.map((bone) => bone.matrixWorld.clone().invert()) };
  }

  #shape(mesh) {
    // every shape has inverses of its own that also unpack its points: take that part out
    const matrix = mesh.isSkinnedMesh
      ? new THREE.Matrix4().multiplyMatrices(mesh.skeleton.bones[0].matrixWorld, mesh.skeleton.boneInverses[0])
      : mesh.matrixWorld;
    const geometry = metres(mesh.geometry, matrix);
    this.#geometries.push(geometry);
    return geometry;
  }

  /** A shape of the figure as it is drawn: the cloak and the sleeves hang. */
  #worn(shape) {
    const { sockets } = this.poses;
    let worn = this.#cape?.hang(shape, sockets) ?? shape;
    for (const [name, sleeve] of Object.entries(this.#sleeves)) worn = sleeve.hang(worn, sockets[name]);
    if (worn !== shape) this.#geometries.push(worn);
    return worn;
  }

  #addFigure(root, cast, movers) {
    const shapes = (name) => meshesOf(root.getObjectByName(name));
    for (const [step, name] of [
      ['near', 'body'],
      ['less', 'body_lod1'],
    ])
      for (const mesh of shapes(name))
        this.#add([step], this.#worn(this.#shape(mesh)), this.#cloth(mesh.material), true);
    const material = this.#pointed();
    const [far, dot] = ['far', 'dot'].map((name) => this.#worn(this.#shape(shapes(name)[0])));
    this.#add(['far'], far, material, true);
    this.#add(['dot'], dot, material, true);
    this.#addVeil(far);
    this.#addShadow(this.#burns ? [] : [this.#worn(cast), far, dot], movers);
  }

  /** @returns {THREE.BufferGeometry | undefined} its shape near the eye, seen from the hand */
  #addThing(root, joint, aside, movers) {
    root.updateMatrixWorld(true);
    if (joint === undefined) return;
    const shapes = (name) => meshesOf(root.getObjectByName(name));
    const held = (mesh) => {
      const shape = this.#shape(mesh);
      const string = mesh.material.name === 'string' ? this.poses.sockets.string : undefined;
      return heldBy(aside ? shape.applyMatrix4(ASIDE) : shape, joint, string);
    };
    for (const mesh of shapes('near')) this.#add(['near', 'less'], held(mesh), this.#cloth(mesh.material, false));
    let whole;
    for (const mesh of shapes('far')) {
      const shape = (whole = held(mesh));
      this.#add(['far', 'dot'], shape, this.#cloth(mesh.material, false));
      this.#addShadow([shape, shape, null], movers);
    }
    return whole;
  }

  #add(steps, geometry, material, worn = false) {
    const copies = new Copies(geometry, material, { widths: WIDTHS, layers: [MIRRORED] });
    copies.mesh.renderOrder = ORDER.figure;
    this.#group.add(copies.mesh);
    for (const step of steps) this.steps[step].push({ copies, worn });
  }

  #addVeil(shape) {
    const material = new THREE.ShaderMaterial({
      ...VEIL,
      uniforms: this.#form,
      depthFunc: THREE.GreaterDepth,
      depthWrite: false,
      blending: THREE.CustomBlending, // seen through the land, but drawn before the figures: not among what is transparent
    });
    this.#materials.push(material);
    const copies = new Copies(shape, material, { widths: WIDTHS });
    copies.mesh.receiveShadow = false;
    copies.mesh.renderOrder = ORDER.veil;
    this.#group.add(copies.mesh);
    this.steps.veil.push({ copies, worn: true });
  }

  /** The finest shape for the shadow map near the eye. */
  #addShadow(shapes, movers) {
    // the sides turned away from the sun: what the sun shines on never lies in its own shadow
    const depth = () => new THREE.MeshDepthMaterial({ side: THREE.BackSide, colorWrite: false });
    this.#depth ??= this.#keep(depth(), 'figure-shadow', (shader) => pose(shader, this.#form, { help: false }));
    movers.forEach((scene, i) => {
      this.steps.shadow[i] ??= [];
      if (!shapes[i]) return;
      const copies = new Copies(shapes[i], this.#depth, { widths: WIDTHS });
      scene.add(copies.mesh);
      this.steps.shadow[i].push(copies);
    });
  }
  #depth;

  #keep(material, key, change) {
    material.onBeforeCompile = change;
    material.customProgramCacheKey = () => key;
    this.#materials.push(material);
    return material;
  }

  #cloth(source, worn = true) {
    const hair = source.name === 'hair';
    const burns = worn && this.#burns;
    const kinds = worn && !burns;
    const material = source.clone();
    if (worn) material.metalness *= this.#metal;
    if (kinds) material.defines = { ...material.defines, SKIN: 1 };
    if (hair) {
      material.defines = { ...material.defines, HAIR: 1, THROUGH: 1 };
      material.alphaToCoverage = true;
      material.map.anisotropy = 8;
    }
    const mail = kinds && !!this.#metal;
    const key = hair ? 'figure-hair' : burns ? 'figure-fire' : kinds ? 'figure-cloth' : 'figure-thing';
    return this.#keep(material, key + (mail ? '-mail' : ''), (shader) => {
      cloth(shader, this.#light, { relief: this.#relief, kinds, mail, hair, burns });
      pose(shader, this.#form, this.#light);
    });
  }

  #pointed() {
    const material = new THREE.MeshStandardMaterial({ roughness: 1, metalness: this.#metal });
    const burns = this.#burns;
    return this.#keep(material, burns ? 'figure-points-fire' : 'figure-points', (shader) => {
      points(shader, this.#light, { burns });
      pose(shader, this.#form, this.#light);
    });
  }
}
