import { CELL } from '../figures/posts.js';

/** How high trees and buildings reach above every cell: what the eye has to keep above when it flies over the land. */
export class Skyline {
  #tops = new Map();

  /**
   * @param {{ x: number, y: number, z: number, height: number }[]} trees
   * @param {import('three').Box3[]} buildings
   */
  constructor(trees, buildings) {
    for (const { x, y, z, height } of trees) this.#raise(Math.floor(x / CELL), Math.floor(z / CELL), y + height);
    for (const { min, max } of buildings) {
      for (let x = Math.floor(min.x / CELL); x * CELL <= max.x; x++)
        for (let z = Math.floor(min.z / CELL); z * CELL <= max.z; z++) this.#raise(x, z, max.y);
    }
  }

  #raise(x, z, y) {
    const key = `${x},${z}`;
    if (y > (this.#tops.get(key) ?? -Infinity)) this.#tops.set(key, y);
  }

  /** Height of the highest thing within a cell of this point. */
  top(x, z) {
    const [cx, cz] = [Math.floor(x / CELL), Math.floor(z / CELL)];
    let top = -Infinity;
    for (let a = -1; a <= 1; a++)
      for (let b = -1; b <= 1; b++) top = Math.max(top, this.#tops.get(`${cx + a},${cz + b}`) ?? -Infinity);
    return top;
  }
}
