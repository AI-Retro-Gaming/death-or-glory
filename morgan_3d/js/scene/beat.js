/** So many gaps between two beats of the screen are looked at, and so often, in beats. */
const GAPS = 90;
const LOOK = 15;
/** Longer gaps say nothing about the screen: the page was busy or out of sight, milliseconds. */
const LONGEST = 60;
/** The screen beats as fast as the shorter gaps say; the shortest are those after a beat that came late. */
const SHORT = 0.25;

/**
 * Says at which beats of the screen a picture is drawn. A screen that shows 120 pictures a second asks for one 120 times;
 * if 60 are wanted, every second beat gets one. If each beat did and some came a beat late, the picture would stumble,
 * however many there are in a second.
 */
export class Beat {
  #gaps = [];
  #last = 0;
  #beats = 0;
  #every = 1;

  /**
   * @param {number} now milliseconds of this beat
   * @param {number} rate pictures wanted in a second
   */
  takes(now, rate) {
    const gap = now - this.#last;
    this.#last = now;
    if (gap > 1 && gap < LONGEST) this.#gaps.push(gap);
    if (this.#gaps.length > GAPS) this.#gaps.shift();
    if (this.#beats % LOOK === 0) this.#every = this.#share(rate);
    return this.#beats++ % this.#every === 0;
  }

  #share(rate) {
    if (this.#gaps.length < LOOK) return this.#every;
    const shortest = [...this.#gaps].sort((a, b) => a - b)[Math.floor(this.#gaps.length * SHORT)];
    return Math.max(1, Math.round(1000 / rate / shortest));
  }
}
