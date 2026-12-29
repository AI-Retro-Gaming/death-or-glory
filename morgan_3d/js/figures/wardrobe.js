import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { MeshoptDecoder } from 'three/addons/libs/meshopt_decoder.module.js';
import {
  harmOf,
  hasSteel,
  isCaster,
  isStroke,
  isTwoHanded,
  liesAt,
  mannerOf,
  movesOf,
  shotOf,
  sideArmsOf,
  thrownOf,
} from './manners.js';
import { Model } from './model.js';

/** The figure the movements of people were made on: hips so high above the ground, metres. */
const HIPS_OF_MOVEMENTS = 0.9234;
/** A leader is a little larger than life, so that one finds him among his men. */
const LEADER_SIZE = 1.24;
const BIG = 2;
const LEFT_ARM = /^(shoulder|upper_arm|forearm|hand)_L\./;
/** Movements in which a warden's left arm does not follow: his shield hangs on it. */
const HANGING = ['cast_big', 'one_hit', 'one_reel', 'one_parry', 'blind'];
/** Worn by whoever has no figure of his own: figures of own campaigns, files that are missing. */
const STAND_IN = { figure: 'henchman', weapon: 'short_sword' };

/** The movements made to fit a figure: the hips travel less in a small one. */
function fitted(animations, hips) {
  const scale = hips / HIPS_OF_MOVEMENTS;
  return new Map(
    animations.map((animation) => {
      const clip = animation.clone();
      const travel = clip.tracks.find((track) => track.name === 'hips.position');
      if (travel) travel.values = travel.values.map((value) => value * scale);
      return [clip.name, clip];
    }),
  );
}

/** A movement in which the left arm hangs as in another one: it carries a shield at the side. */
function withArmOf(clip, still) {
  const out = clip.clone();
  for (const track of out.tracks) {
    if (!LEFT_ARM.test(track.name)) continue;
    const { times, values } = still.tracks.find(({ name }) => name === track.name);
    track.times = times.slice(0, 1);
    track.values = values.slice(0, track.getValueSize());
  }
  return out;
}

/**
 * All figures of the game: loads the files a battle needs and builds the models from them.
 * data/looks.json: { figures: { id: { family, height, manner, burns, metal, sleeves, blood } }, looks: { look: { figure, weapon, shield, left, bow, gun,
 * mount, hover, tint, dye, size, among } } }
 */
export class Wardrobe {
  #base;
  #loader = new GLTFLoader().setMeshoptDecoder(MeshoptDecoder);
  #files = new Map();
  #models = new Map();
  /** Handed out since the last clearing: whoever gets them may not wear them yet. */
  #fresh = new Set();
  /** Files that are missing are named once. */
  #missing = new Set();
  #kit;

  #receive;

  /**
   * @param {object} kit what every model needs: { group, light, movers }
   * @param {(shapes: object[], shades: object[]) => Promise<void>} kit.receive brings to the card what a model is drawn with
   */
  constructor({ base, receive, ...kit }) {
    this.#base = base;
    this.#receive = receive;
    this.#kit = kit;
  }

  async open() {
    const json = (path) => fetch(this.#base + path).then((answer) => answer.json());
    const [looks, people, creatures, moves, relief] = await Promise.all([
      json('data/looks.json'),
      json('assets/moves/clips.json'),
      json('assets/moves/creatures.json').catch(() => ({})),
      this.#load('moves/clips'),
      this.#relief(),
    ]);
    Object.assign(this, { looks, people, creatures, moves: moves.animations });
    this.#kit.relief = relief;
  }

  get models() {
    return [...this.#models.values()];
  }

  /**
   * What a look needs to be seen: one or several (men of a squad may differ) of
   * { model, moves, mount, sits, size, tint, dye, hover, family }.
   */
  async dress(name, isLeader) {
    const look = this.looks.looks[name] ?? STAND_IN;
    try {
      return await Promise.all(
        (look.among ?? [look.figure]).map((figure) => this.#dressed({ ...look, figure }, isLeader)),
      );
    } catch (error) {
      if (look === STAND_IN) throw error;
      this.#miss(`figure "${name}" (${look.figure})`, error);
      return [await this.#dressed({ ...STAND_IN, tint: look.tint }, isLeader)];
    }
  }

  #miss(what, error) {
    if (this.#missing.has(what)) return;
    this.#missing.add(what);
    console.warn(`The ${what} could not be loaded:`, error.message);
  }

  /** The manner of a look, for its mark on a badge. */
  manner(name) {
    const look = this.looks.looks[name] ?? STAND_IN;
    return mannerOf(look, this.looks.figures[look.figure ?? look.among[0]]);
  }

  /** Models nobody needs any more go. */
  keep(outfits) {
    const used = new Set([...this.#fresh, ...outfits.flatMap(({ model, mount }) => [model, mount?.model])]);
    this.#fresh.clear();
    for (const [key, model] of this.#models)
      if (!used.has(model)) {
        model.dispose();
        this.#models.delete(key);
      }
  }

  async #dressed(look, isLeader) {
    const figure = this.looks.figures[look.figure];
    const manner = mannerOf(look, figure);
    const own = this.creatures[look.figure];
    const below = look.mount && this.creatures[look.mount];
    const large = isLeader && !look.size && figure.family === 'man' && figure.height < BIG;
    const model = await this.#model(look, manner);
    return {
      model,
      mount: look.mount ? { model: await this.#model({ figure: look.mount }) } : null,
      sits: !!look.mount && manner !== 'driver',
      moves: movesOf(manner, manner === 'beast' ? own : this.people, below, model.isRobed),
      size: look.size ?? (large ? LEADER_SIZE : 1),
      tint: look.tint ?? [1, 1, 1],
      dye: !!look.dye,
      hover: look.hover ?? 0,
      family: figure.family,
      shoots: shotOf(look, manner),
      throws: thrownOf(look),
      casts: isCaster(manner),
      steel: hasSteel(look),
      harm: harmOf(look, manner),
      blood: figure.blood ?? 'red',
      fire: !!look.fire,
    };
  }

  async #model({ figure, weapon, shield, left, bow, gun }, manner) {
    const isWarden = manner === 'warden';
    const held = [
      { id: weapon ?? gun, hand: 'r' },
      { id: shield ?? left ?? (bow && 'bow'), hand: 'l', aside: isWarden, isFlat: !!(shield || bow) },
      ...sideArmsOf(manner),
    ].filter(({ id }) => id);
    const key = [figure, isWarden, ...held.map(({ id, hand }) => id + hand)].join(' ');
    const [file, ...things] = await Promise.all([
      this.#load(`figures/${figure}`),
      ...held.map(({ id }) => this.#thing(id)),
    ]);
    if (!this.#models.has(key)) {
      const { family, burns, metal, sleeves } = this.looks.figures[figure];
      const isMan = family === 'man';
      const clips = isMan
        ? fitted(this.moves, file.asset.extras.hip)
        : new Map(file.animations.map((clip) => [clip.name, clip]));
      if (isWarden) for (const name of HANGING) clips.set(name, withArmOf(clips.get(name), clips.get('staff_stand')));
      const parts = held.map((thing, i) => ({ ...thing, file: things[i] })).filter(({ file: found }) => found);
      const strokeOf = (clip) =>
        isMan && isStroke(clip) ? { hit: this.people[clip].hit_s, duration: this.people[clip].duration } : null;
      const hands = { held: parts, isTwoHanded, liesAt, strokeOf };
      const made = new Model({ file, clips, burns, sleeves, metal: metal ?? isMan, ...hands, ...this.#kit });
      made.ready = this.#receive(...made.meshes);
      this.#models.set(key, made);
    }
    const model = this.#models.get(key);
    await model.ready;
    this.#fresh.add(model);
    return model;
  }

  /** A weapon or shield; without its file the hand stays empty. */
  #thing(id) {
    return this.#load(`objects/${id}`).catch((error) => this.#miss(`thing "${id}"`, error));
  }

  #load(path) {
    if (!this.#files.has(path)) this.#files.set(path, this.#loader.loadAsync(`${this.#base}assets/${path}.glb`));
    return this.#files.get(path);
  }

  /** Rings, weave, grain and pores, one in each channel. */
  async #relief() {
    const answer = await fetch(`${this.#base}assets/figures/relief.bin`);
    const relief = new THREE.DataTexture(new Uint8Array(await answer.arrayBuffer()), 512, 512, THREE.RGBAFormat);
    relief.wrapS = relief.wrapT = THREE.RepeatWrapping;
    relief.minFilter = THREE.LinearMipmapLinearFilter;
    relief.magFilter = THREE.LinearFilter;
    relief.generateMipmaps = true;
    relief.anisotropy = 4;
    relief.needsUpdate = true;
    return relief;
  }
}
