import * as THREE from 'three';

/** From here on something is quieter the further away it is, metres, and how quickly. */
const NEAR = 12;
const FALL = 0.7;

/**
 * What is to be heard on the battlefield. The game has the recordings and decides which of the many are heard; it is
 * told what happens, who does it to whom, and how loud and from which side that is where the eye is.
 */
export class Sounds {
  #clock;
  #camera;
  #tell;

  /**
   * @param {object} parts
   * @param {import('../play/clock.js').Clock} parts.clock
   * @param {() => THREE.Camera} parts.camera
   * @param {(cue: object) => void} parts.tell takes a cue: { what, by, of, own, loud, side, rate, … }
   */
  constructor({ clock, camera, tell }) {
    this.#clock = clock;
    this.#camera = camera;
    this.#tell = tell;
  }

  /**
   * @param {string} what clash, shot, cry, fallen, step or spell
   * @param {THREE.Vector3} at
   * @param {object} [more] by: the look of who does it, of: of who suffers it, own: the sound the campaign has for it
   * @param {number} [late] seconds until it is heard
   */
  async make(what, at, more = {}, late = 0) {
    const place = at.clone();
    if (late > 0) await this.#clock.wait(late);
    this.#tell({ what, ...more, ...this.#heard(place), rate: this.#clock.pace });
  }

  #heard(place) {
    const { x, y, z } = place.applyMatrix4(this.#camera().matrixWorldInverse);
    const away = Math.hypot(x, y, z);
    return { loud: Math.min(1, NEAR / away) ** FALL, side: away ? x / away : 0 };
  }
}
