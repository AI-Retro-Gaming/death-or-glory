import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readdirSync } from 'node:fs';
import { isDeepStrictEqual } from 'node:util';
import { inside } from '../js/world/math.js';
import { build, change, heightAt } from '../js/world/world.js';
import { load, missions, table } from './missions.mjs';
import './three.mjs';

const CELL = 4;
/** What nobody can walk on costs this much. */
const BARRED = 3000;
const STEEPEST = Math.tan((35 * Math.PI) / 180);
/** The mask, its channel, and whether it holds a distance (or a share) for a kind of ground. */
const MASKS = {
  'paved road': ['mask1', 1, true],
  cobbles: ['mask1', 1, true],
  'dirt path': ['mask1', 2, false],
  sand: ['biome', 0, false],
  'dry earth': ['biome', 1, false],
  swamp: ['biome', 2, false],
  'forest floor': ['mask2', 0, false],
  'deep water': ['mask1', 0, true],
  'shallow water': ['mask1', 0, true],
};

const rules = table('tile_table');
const ruleOf = table('lfc_tables');

for (const mission of missions) {
  test(`mission ${mission} becomes land that fits the rules of its tiles`, () => {
    const input = load(mission);
    const world = build(input);
    checkMeaning(input);
    checkBuildings(world);
    checkMasks(world);
    checkEdges(world, input);
    world.cells.forEach((_, i) => checkCell(world, input, i));
    checkClearance(world);
  });
}

function checkMeaning({ set, meaning }) {
  assert.equal(meaning.tiles.length, ruleOf[set].length);
  ruleOf[set].forEach((rule, tile) => {
    assert.equal(meaning.tiles[tile].rule, rule);
    assert.equal(meaning.tiles[tile].foot, rules[rule].foot.cost);
    assert.ok(meaning.tiles[tile].ground);
  });
}

function checkBuildings({ walls, things, bastions, ships, water }) {
  for (const { id, x, y, z, links, open } of [...walls, ...things, ...bastions]) {
    assert.ok([x, y, z].every(Number.isFinite), id);
    if (links !== undefined) assert.equal(links ^ open, 15, id);
  }
  for (const rings of ships.flatMap(({ sections }) => sections)) {
    assert.ok(rings.every((row) => row.length === rings[0].length));
    assert.ok(rings.at(-1)[0][1] < water.level, 'The keel lies under water');
  }
}

function checkMasks({ masks, channels, heights, lo, hi, palette }) {
  assert.ok(palette.length <= 9);
  assert.ok(heights.every((height) => Number.isFinite(height) && height >= lo && height <= hi));
  for (const [name, { data, width, height }] of Object.entries(masks)) {
    assert.equal(data.length, width * height * 3, name);
    assert.equal(channels[name].length, 3);
  }
}

/** The map stays as the game has it; the picture may go on beyond its eastern and southern edge. */
function checkEdges({ w, h, play, tiles, cells }, input) {
  assert.deepEqual(play, [input.w, input.h]);
  assert.ok(w >= input.w && h >= input.h);
  if (w === input.w) return assert.deepEqual([...tiles], [...input.tiles]);
  const inside = input.tiles.subarray(0, input.w * (input.h - 1)); // the last row lies below the frame
  inside.forEach((tile, i) => {
    const at = Math.floor(i / input.w) * w + (i % input.w);
    if (input.meaning.tiles[tile].thing !== 'boundary') assert.equal(tiles[at], tile, `cell ${i}`);
  });
  assert.ok(cells.filter(({ thing }) => thing === 'house').length > 20, 'a town with houses');
}

function checkCell(world, { set, meaning }, i) {
  const tile = world.tiles[i];
  const cell = meaning.tiles[tile];
  const rule = rules[ruleOf[set][tile]];
  const stand = world.stand[i];
  const [x, z] = [(i % world.w) + 1, Math.floor(i / world.w) + 1];
  const note = `cell ${x},${z}, tile ${tile}`;
  assert.equal(world.ground[i], cell.ground, note);
  assert.ok(showsGround(world, cell.ground, x, z), `${note} shows no ${cell.ground}`);
  assert.equal(stand.walk, rule.foot.cost < BARRED, note);
  assert.ok(Number.isFinite(stand.y), note);
  if (cell.wood || rule.name === 'Wald') assert.ok(world.instances[i].trees.length, `${note} has no trees`);
  (stand.walk ? checkStand : checkObstacle)(world, cell, i, [x, z], note);
}

function checkObstacle({ stand, instances, water }, cell, i, _, note) {
  assert.equal(stand[i].room, 0, note);
  if (cell.ground === 'deep water') assert.ok(stand[i].y < water.level, note);
  if (cell.thing === 'gate') assert.ok(!cell.open, note);
  if (cell.thing === 'masonry') assert.equal(instances[i].walls[0].height, 3.5, note);
  assert.ok(['nothing', 'deep water'].includes(cell.ground) || cell.thing, `${note} has nothing in the way`);
}

function checkStand(world, cell, i, [x, z], note) {
  const { y, room, ramp, surface } = world.stand[i];
  assert.ok(room >= 2.6, note);
  if (ramp) assert.ok((ramp.to - ramp.from) / ramp.run < STEEPEST, note);
  if (surface === 'ground') {
    assert.ok(Math.abs(y - heightAt(world, x * CELL + 2, z * CELL + 2)) < 0.001, note);
    assert.ok(steepness(world, x, z) < STEEPEST, note);
  }
  if (['wall', 'round tower', 'square tower'].includes(cell.thing)) {
    const [wall] = world.instances[i].walls;
    assert.equal(wall.y + wall.height, y, `${note}: one stands on top`);
  }
  if (cell.thing === 'bridge') assert.ok(y > world.water.level, note);
  if (world.decks?.[i]) assert.ok(Math.abs(y - world.decks[i]) < 0.001, note);
}

function steepness({ nx, heights, offset, mask }, x, z) {
  const start = offset + 8 * x + 1 - 2 * mask[0] + (offset + 8 * z + 1 - 2 * mask[1]) * nx;
  let most = 0;
  for (let k = 0; k < 36; k++) {
    const at = start + Math.floor(k / 6) * nx + (k % 6);
    const [a, b, c, d] = [heights[at], heights[at + 1], heights[at + nx], heights[at + nx + 1]];
    most = Math.max(most, 2 * Math.hypot(b - a, c - a), 2 * Math.hypot(b - d, c - d));
  }
  return most;
}

/** Whether the ground of a cell shows anywhere in the mask it is drawn from. */
function showsGround({ masks, mask, bounds }, ground, x, z) {
  if (!MASKS[ground] || !inside(bounds, x, z)) return true;
  const [name, channel, isDistance] = MASKS[ground];
  const { data, width } = masks[name];
  const start = (16 * x - 4 * mask[0] + (16 * z - 4 * mask[1]) * width) * 3 + channel;
  for (let k = 0; k < 256; k++) {
    const value = data[start + 3 * (Math.floor(k / 16) * width + (k % 16))];
    if (isDistance ? value < 128 : value >= 70) return true;
  }
  return false;
}

/** Trees and stones leave the middle of the cells one can walk on free. */
function checkClearance({ trees, stones, stand, w, h }) {
  for (const { x, z, size } of [...trees, ...stones]) {
    const [column, row] = [Math.floor(x / CELL), Math.floor(z / CELL)];
    if (column < 1 || column > w || row < 1 || row > h || !stand[(row - 1) * w + column - 1].walk) continue;
    const away = Math.hypot(x - column * CELL - 2, z - row * CELL - 2);
    assert.ok(away >= 1.3 + (size ? size / 2 : 0.24), `clearance at ${column},${row}`);
  }
}

/** The change of single cells gives the same land as making it anew. */
function assertPatch(world, input, edits) {
  const { heights } = world;
  const result = change(world, edits);
  assert.equal(world.heights, heights, 'The array stays the same');
  const tiles = input.tiles.slice();
  for (const { x, y, tile } of edits) tiles[(y - 1) * input.w + x - 1] = tile;
  const fresh = build({ ...input, tiles });
  for (const key of Object.keys(fresh)) assert.ok(isDeepStrictEqual(world[key], fresh[key]), `${key} differs`);
  return result;
}

for (const mission of [1, 5, 7, 11, 13, 16]) {
  test(`a flood in mission ${mission} changes the land as if it had always been there`, () => {
    const input = load(mission);
    const world = build(input);
    assert.deepEqual(change(world, []), { changed: [], parts: [] });
    const isBarred = ({ ground, foot, thing }) =>
      world.closed ? foot < BARRED : ground === 'deep water' || (foot >= BARRED && thing && thing !== 'boundary');
    const tile = input.meaning.tiles.findIndex(isBarred);
    const [x, y] = [Math.floor(world.w / 2), Math.floor(world.h / 2)];
    assertPatch(world, input, [
      { x, y, tile },
      { x: x + 1, y, tile },
      { x, y: y + 1, tile },
    ]);
  });
}

test('a gate opens without a change of the ground', () => {
  const input = load(missions.find((mission) => load(mission).meaning.tiles.some(isShut)));
  const world = build(input);
  const i = world.cells.findIndex(isShut);
  const tile = input.meaning.tiles.findIndex(({ thing, open }) => thing === 'gate' && open);
  const { parts } = assertPatch(world, input, [{ x: (i % world.w) + 1, y: Math.floor(i / world.w) + 1, tile }]);
  assert.ok(!parts.includes('height'));
  assert.ok(world.stand[i].walk);
});

function isShut({ thing, open, part }) {
  return thing === 'gate' && !open && !part;
}

/** A map of a campaign of its own: of its tiles only the rules are known. */
function ownMap() {
  const [w, h] = [23, 19];
  const tiles = new Uint8Array(w * h);
  tiles[9 * w + 11] = 2;
  tiles[9 * w + 12] = 3;
  const named = ['Wiese', 'Wasser', 'Brücke', 'Wald'].map((name) => ({
    name,
    foot: { cost: name === 'Wasser' ? BARRED : 320 },
  }));
  return { w, h, tiles, seed: 73, set: { rules: named }, sheet: null };
}

test('an own tile set gets its land from the rules alone', () => {
  const world = build(ownMap());
  assert.equal(world.stand[9 * world.w + 11].surface, 'bridge');
  assert.ok(world.instances[9 * world.w + 12].trees.length);
  assert.ok(isDeepStrictEqual(world, build(ownMap())), 'The same map gives the same land');
  assert.ok(isDeepStrictEqual(world, structuredClone(world)), 'It can be sent between threads');
});

test('a change tells whether it reaches the land around the map, and refuses cells outside', () => {
  const input = ownMap();
  const world = build(input);
  assert.ok(!assertPatch(world, input, [{ x: 12, y: 10, tile: 1 }]).exterior);
  assert.ok(!world.stand[9 * world.w + 11].walk);
  assert.ok(assertPatch(world, { ...input, tiles: world.tiles.slice() }, [{ x: 1, y: 10, tile: 1 }]).exterior);
  const before = world.tiles.slice();
  const outside = { x: 0, y: 1, tile: 1 };
  assert.throws(() => change(world, [{ x: 2, y: 2, tile: 3 }, outside]), RangeError);
  assert.deepEqual(world.tiles, before);
});

test('without rules the colour of a tile tells its ground', () => {
  const data = new Uint8Array(4 * 24 * 24).map((_, i) => (i % 4 === 2 ? 210 : 0));
  assert.equal(build({ w: 1, h: 1, tiles: [0], sheet: { width: 24, height: 24, data } }).ground[0], 'shallow water');
});

const kit = new URL('../assets/kit/', import.meta.url);
test('every building the missions need is there', { skip: !existsSync(kit) && 'needs assets/' }, async () => {
  const { plan } = await import('../js/kit/plan.js');
  const there = new Set(readdirSync(kit).map((file) => file.replace(/\..*$/, '')));
  const needed = missions.flatMap((mission) => {
    const { items } = plan(build(load(mission)));
    return items.map(({ name }) => name).filter((name) => typeof name === 'string');
  });
  assert.deepEqual(
    [...new Set(needed)].filter((name) => !there.has(name)),
    [],
  );
});
