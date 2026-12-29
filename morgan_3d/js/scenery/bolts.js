/** Seconds between two bolts, at the strongest thunderstorm; how long one shines. */
const PAUSE = [7, 19];
const LONG = 0.7;
const BRIGHT = 1.1;

/** Light of a bolt after `t` seconds: it comes at once, sinks, flares up once more and fades. */
const glow = (t) => Math.exp(-t * 9) + (t > 0.16 ? 0.7 * Math.exp(-(t - 0.16) * 7) : 0);

/** Distant lightning that lights up the whole picture now and then. */
export class Bolts {
  #wait = PAUSE[0];
  #since = Infinity;

  /** @param {() => number} chance 0 … 1 */
  constructor(chance = Math.random) {
    this.chance = chance;
  }

  /** @returns {number} light at this moment; `strength` 0 … 1: how heavy the storm is */
  update(dt, strength) {
    if (!strength) return 0;
    this.#since += dt;
    this.#wait -= dt * strength;
    if (this.#wait <= 0) {
      this.#since = 0;
      this.#wait = PAUSE[0] + this.chance() * (PAUSE[1] - PAUSE[0]);
    }
    return this.#since < LONG ? BRIGHT * glow(this.#since) * (1 - this.#since / LONG) : 0;
  }
}
