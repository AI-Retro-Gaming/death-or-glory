// The original's missions as the world gets them (js/scene/generate.js): from the game's data and data/tiles/.
import { readFileSync } from 'node:fs';
import { inflateSync } from 'node:zlib';

const GAME = new URL('../../morgan_godot/data/dog_extracted/', import.meta.url);
const TILES = new URL('../data/tiles/', import.meta.url);
const STRIDE = 64;

/** The game's own table `name`. */
export const table = (name) => JSON.parse(readFileSync(new URL(`${name}.json`, GAME), 'utf8').replace(/^\uFEFF/, ''));

const levels = table('levels');

/** The numbers of all missions. */
export const missions = levels.map(({ level }) => level);

/** What build() of js/world/world.js takes. */
export function load(mission) {
  const { width: w, height: h } = levels.find(({ level }) => level === mission);
  const map = readFileSync(new URL(`mapdat/MAPDAT${mission}.DAT`, GAME));
  const tiles = new Uint8Array(w * h);
  for (let y = 1; y <= h; y++) tiles.set(map.subarray(y * STRIDE + 1, y * STRIDE + 1 + w), (y - 1) * w);
  const meaning = JSON.parse(readFileSync(new URL(`${mission}.json`, TILES), 'utf8'));
  return { w, h, tiles, set: mission, sheet: picture(new URL(`${mission}.png`, TILES)), meaning };
}

/** A PNG with 8 bits for each of red, green, blue and alpha, not interlaced. */
function picture(file) {
  const bytes = readFileSync(file);
  const [width, height] = [bytes.readUInt32BE(16), bytes.readUInt32BE(20)];
  if (bytes[24] !== 8 || bytes[25] !== 6 || bytes[28] !== 0) throw new Error(`${file} is another kind of PNG`);
  const parts = [];
  for (let at = 8; at < bytes.length;) {
    const size = bytes.readUInt32BE(at);
    if (bytes.toString('ascii', at + 4, at + 8) === 'IDAT') parts.push(bytes.subarray(at + 8, at + 8 + size));
    at += size + 12;
  }
  return { width, height, data: unfilter(inflateSync(Buffer.concat(parts)), 4 * width, height) };
}

function unfilter(source, stride, height) {
  const data = new Uint8Array(stride * height);
  let at = 0;
  for (let y = 0; y < height; y++) {
    const filter = source[at++];
    for (let x = 0; x < stride; x++) {
      const k = y * stride + x;
      const left = x < 4 ? 0 : data[k - 4];
      const up = y ? data[k - stride] : 0;
      const corner = y && x >= 4 ? data[k - stride - 4] : 0;
      data[k] = source[at++] + [0, left, up, (left + up) >> 1, paeth(left, up, corner)][filter];
    }
  }
  return data;
}

function paeth(left, up, corner) {
  const [a, b, c] = [left, up, corner].map((value) => Math.abs(left + up - corner - value));
  return a <= b && a <= c ? left : b <= c ? up : corner;
}
