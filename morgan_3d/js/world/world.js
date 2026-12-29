import { catalog } from './meaning.js';
import { bounds } from './outline.js';
import { initTerrain, terrain } from './terrain.js';
import { fleet } from './ship.js';
import { groups, bastions } from './groups.js';
import { populate } from './things.js';
import { suburb } from './suburb.js';
import { expand, index, rect, clip } from './math.js';
export { heightAt } from './math.js';

function palette(types, base) {
  const names = new Set([base]);
  for (const c of types) if (!c.wet && c.ground !== 'nothing') names.add(c.ground);
  if (names.size > 9) {
    for (const id of ['cobbles', 'swamp', 'ash', 'forest floor', 'dry earth']) {
      if (id !== base) names.delete(id);
      if (names.size <= 9) break;
    }
  }
  return [...names];
}

export function build({ w, h, tiles, set, sheet, meaning, seed = 11, rules, lfc }) {
  if (!Number.isInteger(w) || !Number.isInteger(h) || w < 1 || h < 1) throw Error('Invalid grid');
  const input =
    Array.isArray(tiles[0]) || ArrayBuffer.isView(tiles[0])
      ? Array.from(tiles, (row) => Array.from(row)).flat()
      : tiles;
  if (input.length !== w * h || Array.from(input).some((t) => !Number.isInteger(t) || t < 0 || t > 65535)) {
    throw Error('Expected w*h tile indices without the storage frame');
  }
  const info = catalog({ set, sheet, meaning, rules, lfc, tiles: input });
  /** Columns and rows of the map as the game has it; the picture may have more. */
  const play = [w, h];
  const own = Array.from(input, (id) => info.types[id]);
  const larger = suburb({ w, h, tiles: input, types: info.types, bounds: bounds({ w, h, cells: own }), seed });
  if (larger) ({ w, h } = larger);
  const ids = Uint16Array.from(larger?.tiles ?? input),
    cells = Array.from(ids, (id) => info.types[id]);
  const world = {
    ...info,
    w,
    h,
    play,
    tiles: ids,
    seed: seed | 0,
    cells,
    ground: cells.map((c) => c.ground),
    closed: ['cave', 'dungeon'].includes(info.kind),
    palette: palette(info.types, info.base),
    water: { level: -1.15, kind: info.waterKind },
    // Deck slabs, walkable interiors and the terrain remain distinct surfaces.
    stand: new Array(w * h),
    instances: new Array(w * h),
  };
  world.bounds = bounds(world);
  world.light = { kind: world.closed ? world.kind : 'day', torches: [] };
  world.groups = groups(world);
  world.bastions = bastions(world);
  world.ships = world.kind === 'ships' ? fleet(world) : [];
  initTerrain(world);
  terrain(world);
  world.water.flow = world.masks.flow;
  populate(world);
  return world;
}

function material(c) {
  return [
    c.ground,
    c.wood,
    c.wet,
    c.walk,
    c.shore,
    c.pasture,
    c.tone,
    c.wadi,
    c.thing === 'bridge',
    c.thing === 'shaft',
    c.relief,
    c.tree,
  ].join();
}

// Return a half-open replacement region. Keep all buffers and unaffected
// per-cell records alive. Geometry transactions are validated before mutation.
export function change(w, cells) {
  const updates = new Map();
  for (const { x, y, z = y, tile } of cells) {
    const i = index(w, x, z);
    if (!Number.isInteger(x) || !Number.isInteger(z) || i < 0 || !Number.isInteger(tile) || !w.types[tile])
      throw RangeError('Invalid tile change');
    updates.set(i, tile);
  }
  let r = [w.w + 1, w.h + 1, 0, 0],
    dirty = false,
    shape = false,
    frame = false;
  const changed = [];
  for (const [i, id] of updates) {
    const a = w.cells[i],
      b = w.types[id];
    if (a === b) continue;
    const x = (i % w.w) + 1,
      z = Math.floor(i / w.w) + 1;
    r = [Math.min(r[0], x), Math.min(r[1], z), Math.max(r[2], x + 1), Math.max(r[3], z + 1)];
    changed.push(i);
    const gate = a.thing === b.thing && ['gate', 'door', 'chest'].includes(a.thing);
    dirty ||= !gate && (material(a) !== material(b) || !!a.p || !!b.p);
    shape ||= !!(a.relief || b.relief || a.part || b.part || a.cluster || b.cluster);
    frame ||= a.thing === 'boundary' || b.thing === 'boundary';
    w.tiles[i] = id;
    w.cells[i] = b;
    w.ground[i] = b.ground;
  }
  if (!changed.length) return { changed, parts: [] };
  if (frame) w.bounds = bounds(w);
  if (shape) w.groups = groups(w);
  if (w.kind === 'dungeon') w.bastions = bastions(w);
  const ships = w.kind === 'ships';
  if (ships) w.ships = fleet(w);
  const parts = ['ground', 'stand', 'things', 'walls', 'light', 'trees', 'stones'];
  if (ships) parts.push('ships');
  const radius = !dirty ? 1 : shape || w.kind === 'highland' ? 10 : 4;
  const region = expand(r, radius);
  const [l, t, right, bottom] = w.bounds;
  const sides = [region[0] <= l, region[1] <= t, region[2] >= right, region[3] >= bottom];
  const exterior = !!dirty && !w.closed && !ships && (frame || sides.some(Boolean));
  const reset = frame || (exterior && w.kind === 'highland');
  let patch = reset || ships ? rect(w) : clip(region, rect(w));
  let replacements;
  if (dirty && !ships) {
    replacements = terrain(w, reset ? null : patch, exterior ? sides : null);
    patch = clip(
      rect(w),
      replacements.masks.map((v) => v / 4),
    );
    parts.push('height', 'masks');
  }
  if (shape) parts.push('groups');
  if (w.kind === 'dungeon') parts.push('bastions');
  populate(w, patch, exterior);
  return { changed, parts, region: patch, exterior, ...replacements };
}
