/** Messages as the game sends them (src/app/ViewLink.gd), for the tests. */
const STRIDE = 64;
const meadow = [256, 0];
const closed = [3000, 0];
const everybody = (value) => ({ foot: value, mounted: value, hover: value, flier: value, aquatic: value });
const TERRAIN = { 0: { name: 'Wiese', ...everybody(meadow) }, 1: { name: 'Mauer', ...everybody(closed) } };

/** A map from rows of "." meadow and "#" wall. */
export function mapMessage(rows) {
  const tiles = new Uint8Array(STRIDE * STRIDE);
  rows.forEach((row, y) => [...row].forEach((c, x) => (tiles[(y + 1) * STRIDE + x + 1] = c === '#' ? 1 : 0)));
  return {
    type: 'map', mission: 'test/1', level: 1, set: 1, width: rows[0].length, height: rows.length, stride: STRIDE,
    tiles: Buffer.from(tiles).toString('base64'), terrain: TERRAIN, language: 'de',
  }; // prettier-ignore
}

export const figure = (id, values = {}) => ({
  id, kind: 'lead', side: 'own', name: `Figur ${id}`, x: 1, y: 1, le: 9, bw: 6, mp: 0, max_mp: 0, acted: 0,
  move_class: 'foot', ...values,
}); // prettier-ignore

export const stateMessage = (figures, values = {}) => ({
  type: 'state', waiting_for: 'play', round: 1, gold: 300, attack_pending: -1, message: '', figures, ...values,
}); // prettier-ignore
