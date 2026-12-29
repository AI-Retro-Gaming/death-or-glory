/** Small battlefields on which something is shown, as the game would describe them (src/app/ViewLink.gd). */

const STRIDE = 64;
const ROWS = 65;
/** So large is the ground for figures and spells; they stand in its middle. */
export const SIZE = [21, 17];
export const MIDDLE = [11, 9];

const text = (bytes) => btoa(Array.from(bytes, (byte) => String.fromCharCode(byte)).join(''));

/** The first tile of a set that is nothing but ground. */
export const plainTile = ({ tiles }) =>
  tiles.findIndex((tile) => tile?.ground && !tile.thing && !tile.cluster && !tile.road && tile.foot <= 512);

const mapOf = (set, [width, height], tiles, name) => ({
  mission: name,
  campaign: '',
  number: 0,
  level: 0,
  terrain: {},
  language: 'de',
  stride: STRIDE,
  ...{ set, width, height, tiles },
});

/** Open ground of one tile. */
export const ground = (set, tile) => mapOf(set, SIZE, text(new Uint8Array(STRIDE * ROWS).fill(tile)), `ground/${set}`);

/** A mission: { set, width, height, tiles, light } with the tiles and the light as its file has them. */
export const land = ({ set, width, height, tiles, light, id = '' }) => ({
  ...mapOf(set, [width, height], tiles, `land/${id}`),
  light,
});

/** Two maps are the same land, maybe at another time of day or in other weather. */
export const isSameLand = (a, b) => ['set', 'width', 'height', 'tiles'].every((key) => a[key] === b[key]);

export const figure = ({ id, look, side = 'own', cell: [x, y], isLeader, strength = 9 }) => ({
  id,
  look,
  side,
  x,
  y,
  kind: isLeader ? 'lead' : 'unit',
  owner_id: id,
  le: strength,
  name: '',
  status: '',
});

/** A walk around a square that ends where it began. */
export function round([x, y], size = 3) {
  const cells = [[x, y]];
  for (const [dx, dy] of [
    [1, 0],
    [0, 1],
    [-1, 0],
    [0, -1],
  ])
    // prettier-ignore
    for (let i = 0; i < size; i++) cells.push([cells.at(-1)[0] + dx, cells.at(-1)[1] + dy]);
  return cells;
}

/** The cells fewer than `rings` steps away. */
export function area([x, y], rings) {
  const cells = [];
  for (let dy = 1 - rings; dy < rings; dy++)
    for (let dx = 1 - rings; dx < rings; dx++) if (Math.abs(dx) + Math.abs(dy) < rings) cells.push([x + dx, y + dy]);
  return cells;
}

/** A fight as the game reports it. */
export const battle = (attacker, defender, lost) => ({
  type: 'battle',
  report: {
    fight: {
      setup: { left_le: attacker.le, right_le: defender.le },
      left_le: attacker.le - lost.attacker,
      right_le: defender.le - lost.defender,
      att_left: true,
    },
    left: { id: attacker.id, sounds: {} },
    right: { id: defender.id, sounds: {} },
  },
});
