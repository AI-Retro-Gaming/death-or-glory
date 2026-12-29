import { hash } from './math.js';

/** So many cells a town goes on beyond the edge of the map. */
const DEPTH = 9;
/** Every third row of houses is left out for a street, and every so many cells an alley leads across. */
const ROWS = 3;
const ALLEYS = 5;
const TOWERS = 6;
const DENSE = 0.8;

const isWall = ({ thing }) => thing === 'wall' || thing === 'square tower';

/** The number of the tile that is so and that the map has most often; -1 if there is none. */
function commonest(types, tiles, test) {
  const counts = new Map();
  for (const tile of tiles) if (test(types[tile])) counts.set(tile, (counts.get(tile) ?? 0) + 1);
  return [...counts].reduce((best, [tile, count]) => (count > best[1] ? [tile, count] : best), [-1, 0])[0];
}

/**
 * A town in the south-eastern corner of a map is cut off by its edges: here its walls run on and close, with rows of
 * houses between them. Only the picture has these cells; the numbers of columns and rows of the map stay as they are.
 *
 * @param {{ w: number, h: number, tiles: ArrayLike<number>, types: object[], bounds: number[], seed: number }} map
 *   bounds: the cells inside the frame of the map
 * @returns {{ w: number, h: number, tiles: Uint16Array } | null} the larger map, or null if no town reaches the corner
 */
export function suburb({ w, h, tiles, types, bounds: [left, top, right, bottom], seed }) {
  const at = (x, z) => types[tiles[(z - 1) * w + x - 1]];
  const [east, south] = [right - 1, bottom - 1];
  const west = columns(left, east).find((x) => isWall(at(x, south)) && at(x + 1, south).paved);
  const north = columns(top, south).find((z) => isWall(at(east, z)) && at(east, z + 1).paved);
  if (!west || !north) return null;

  const find = (test) => commonest(types, tiles, test);
  const tile = {
    wall: find(({ thing }) => thing === 'wall'),
    tower: find(({ thing }) => thing === 'square tower'),
    house: find(({ thing, paved }) => thing === 'house' && paved),
    street: find(({ paved, thing }) => paved && !thing),
    meadow: find(({ ground, thing, wood }) => ground === 'grass' && !thing && !wood),
    frame: find(({ thing }) => thing === 'boundary'),
  };
  if (Object.values(tile).includes(-1)) return null;

  const [farEast, farSouth] = [east + DEPTH, south + DEPTH];
  const road = columns(west + 1, east).filter((x) => at(x, north).paved && !isWall(at(x, north)));
  const beside = [Math.min(...road) - 1, Math.max(...road) + 1];

  const ring = (x, z) => {
    if (z === farSouth && road.includes(x)) return tile.street;
    const isCorner = (x === west || x === farEast) && (z === north || z === farSouth);
    const isGate = z === farSouth && beside.includes(x);
    const isMiddle = (x === farEast ? z - north : x - west) % TOWERS === 0;
    return isCorner || isGate || isMiddle ? tile.tower : tile.wall;
  };
  const town = (x, z) => {
    if (x === west || x === farEast || z === north || z === farSouth) return ring(x, z);
    const isStreet = (z - south) % ROWS === 1 || z === north + 1 || road.includes(x) || (x - west) % ALLEYS === 0;
    return isStreet || hash(x, z, seed + 41) > DENSE ? tile.street : tile.house;
  };
  const beyond = (x, z) => {
    if (x > farEast + 1 || z > farSouth + 1 || z < top) return tile.frame;
    if (z > farSouth) return road.includes(x) ? tile.street : tile.meadow;
    if (x > farEast) return tile.meadow;
    if (x >= west && z >= north) return town(x, z);
    const edge = tiles[(Math.min(z, south) - 1) * w + Math.min(x, east) - 1];
    return types[edge].tree || types[edge].wood ? edge : tile.meadow;
  };

  // a strip of open land around the walls, then the frame
  const [width, height] = [farEast + 2, farSouth + 2];
  const larger = Uint16Array.from({ length: width * height }, (_, i) => {
    const [x, z] = [(i % width) + 1, Math.floor(i / width) + 1];
    const isInside = x <= east && z <= south;
    if (isInside) return tiles[(z - 1) * w + x - 1];
    return x < left ? tile.frame : beyond(x, z);
  });
  return { w: width, h: height, tiles: larger };
}

const columns = (from, to) => Array.from({ length: Math.max(0, to - from + 1) }, (_, i) => from + i);
