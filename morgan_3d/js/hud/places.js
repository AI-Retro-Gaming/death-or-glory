/** Finds places for badges beside each other: who comes first stays over its figure, the others step aside. */

const HERE = [[0, 0]];
const AROUND = [[0, 0], [-58, 6], [58, 6], [0, -44], [-60, 44], [60, 44], [-60, -44], [60, -44]]; // prettier-ignore
/** How much of a badge may be hidden before it moves. */
const PATIENCE = 0.06;

export class Places {
  #taken = [];

  /** Nothing may cover this part of the picture. */
  keep(left, top, right, bottom) {
    this.#taken.push([left, top, right, bottom]);
  }

  /**
   * @param {number} x
   * @param {number} y
   * @param {{ side: number, above: number, below: number }} size how far the badge reaches from this point
   * @param {number} zoom
   * @param {number} last the number of the place it has now
   * @param {boolean} stays it has no other place
   * @returns {{ place: number, dx: number, dy: number }}
   */
  find(x, y, size, zoom, last, stays) {
    const places = stays ? HERE : AROUND;
    const at = (i) => [x + places[i][0] * zoom, y + places[i][1] * zoom];
    const loss = (i) => 0.05 * i + this.#hidden(...at(i), size);
    let place = 0;
    if (last < places.length && loss(last) < PATIENCE + 0.05 * last) place = last;
    else for (let i = 1, least = loss(0); i < places.length; i++) if (loss(i) < least - 0.02) least = loss((place = i));
    const [left, top] = at(place);
    this.keep(left - size.side, top - size.above, left + size.side, top + size.below);
    return { place, dx: left - x, dy: top - y };
  }

  /** The share of a badge that lies under others. */
  #hidden(x, y, { side, above, below }) {
    let covered = 0;
    for (const [left, top, right, bottom] of this.#taken) {
      const wide = Math.min(x + side, right) - Math.max(x - side, left);
      const high = Math.min(y + below, bottom) - Math.max(y - above, top);
      if (wide > 0 && high > 0) covered += wide * high;
    }
    return covered / (2 * side * (above + below));
  }
}
