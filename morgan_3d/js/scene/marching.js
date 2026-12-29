import * as THREE from 'three';

/** So far a troop goes from one sound of its steps to the next, metres. */
const STRIDE = 4.5;

/** Hears the troops that walk. */
export class Marching {
  #sounds;
  /** For who is walking: where he was and how far he has come since his steps were heard. */
  #walks = new WeakMap();

  /** @param {import('./sounds.js').Sounds} sounds */
  constructor(sounds) {
    this.#sounds = sounds;
  }

  /**
   * @param {import('../figures/troop.js').Troop[]} troops
   * @param {import('../figures/posts.js').Posts} posts
   */
  update(troops, posts) {
    for (const troop of troops) {
      const [man] = troop.alive;
      if (man && troop.isWalking) this.#follow(troop, man, posts);
      else this.#walks.delete(troop);
    }
  }

  #follow(troop, { x, z }, posts) {
    const walk = this.#walks.get(troop) ?? { x, z, since: STRIDE };
    walk.since += Math.hypot(x - walk.x, z - walk.z);
    Object.assign(walk, { x, z });
    if (walk.since >= STRIDE) {
      walk.since = 0;
      const at = new THREE.Vector3(x, posts.floor(x, z), z);
      void this.#sounds.make('step', at, { by: troop.look, hard: posts.isHard(x, z) });
    }
    this.#walks.set(troop, walk);
  }
}
