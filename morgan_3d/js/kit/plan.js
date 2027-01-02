import { hull } from './hulls.js';

const quarter = Math.PI / 2;
const dirs = [
  [0, -1],
  [1, 0],
  [0, 1],
  [-1, 0],
];
const furniture = new Set(['bed', 'table', 'chest', 'barrel', 'trough', 'camp fire', 'well', 'throne', 'bones']);
const homes = new Set(['house', 'barn', 'tent', 'chapel', 'hut', 'ship']);
const omit = new Set(['bush', 'sheep', 'cactus', 'sandbar', 'palm', 'fir', 'broadleaf tree', 'stones', 'lava']);
const aliases = { 'tree stump': 'stump', 'camp fire': 'camp', 'cave mouth': 'mouth', hatch: 'grate' };

function random(p, seed) {
  const n = Math.sin(p.x * 13.17 + p.z * 73.19 + seed) * 43758.5453;
  return n - Math.floor(n);
}

function doorway(o, add) {
  const sx = o.length / 4,
    sy = o.height / 5,
    sz = o.id === 'door' ? 0.29 : 1;
  const yaw = o.cells?.length > 1 ? 0 : o.links === 5 ? quarter : o.links === 10 ? 0 : o.yaw;
  add('gate', o, { yaw, sx, sy, sz });
  if (o.height >= 5) {
    for (const s of [-1, 1]) {
      const x = o.x + Math.sin(yaw) * 1.52 * s;
      const z = o.z + Math.cos(yaw) * 1.52 * s;
      add('battlement', o, { yaw, x, z, sx, y: o.y + o.height, loose: true });
    }
  }
  for (const s of [-1, 1]) {
    const x = o.x + Math.cos(yaw) * 1.43 * sx * s;
    const z = o.z - Math.sin(yaw) * 1.43 * sx * s;
    const hinge = yaw + (s === 1 ? Math.PI : 0) + (o.passage ? s * quarter : 0);
    add(o.side === 'barred' ? 'bars' : 'leaf', o, { x, z, yaw: hinge, sx, sy });
  }
}

function span(o, add, world) {
  const stone = world.cells[o.cell].stone || o.side === 'stone';
  const axis = world.cells[o.cell].axis;
  const vertical = axis ? axis === 'z' : (o.links && !(o.links & 10)) || Math.abs(Math.sin(o.yaw)) > 0.5;
  const yaw = vertical ? quarter : 0;
  const y = world.stand[o.cell].y;
  const plank = o.id === 'plank';
  if (plank) return add('plank', o, { y, yaw });
  const worn = world.cells[o.cell].foot > 256;
  add(stone ? 'viaduct' : worn ? 'weathered' : 'bridge', o, { y, yaw });
  for (const d of vertical ? [1, 3] : [0, 2]) {
    if (o.links & (1 << d)) continue;
    const [dx, dz] = dirs[d];
    add(stone ? 'stone' : 'handrail', o, { x: o.x + dx * 1.85, z: o.z + dz * 1.85, y, yaw });
  }
}

function wall(o, add, world) {
  const { id, x, z, y, height: h, links } = o;
  if (id === 'gate' || id === 'door') return doorway(o, add);
  if (id === 'bridge' || id === 'plank') return span(o, add, world);
  if (id === 'rail') return add(id, o, { sx: o.length / 4 });
  if (id === 'bulkhead') {
    const sign = world.cells[o.cell].rise === 'south' ? 1 : -1;
    return add(id, o, { yaw: 0, z: z + sign * 1.84 });
  }
  if (id === 'stairs') return add(world.decks ? 'ladder' : id, o, { sy: h / 2.4 });
  if (id === 'fence' || id === 'palisade') {
    for (let i = 0; i < 4; i++) {
      if (links & (1 << i) || (!links && !i)) add(id, o, { yaw: (1 - i) * quarter, sx: links ? 1 : 0.1 });
    }
    return;
  }
  if (id === 'round tower') return add('round', o, { sy: h / 5, detail: 28 });
  if (id === 'masonry') return add(id, o, { yaw: links === 5 ? quarter : 0, sy: h / 3.5, detail: 23 });
  const line = id === 'wall' && (links === 5 || links === 10);
  const choice = random(o, world.seed) > 0.5 ? 'wall' : 'wall2';
  const tower = id === 'square tower';
  const block = tower ? 'tower' : o.shape;
  const turn = [0, 0, 1, 0, 2, 0, 1, 0, 3, 3, 0, 3, 2, 2, 1, 0][links];
  const reverse = random(o, world.seed + 31) > 0.5 ? Math.PI : 0;
  const yaw = line ? (links === 5 ? quarter : 0) + reverse : tower ? 0 : -quarter * turn;
  add(line ? choice : block, o, { yaw, sy: h / 3.2, detail: 27 });
  if (!o.battlements) return;
  dirs.forEach(([dx, dz], i) => {
    if (links & (1 << i)) return;
    const reach = tower ? 1.79 : 1.5;
    const sx = tower || line ? 1 : 0.85;
    const inner = o.inner & (1 << i) && o.outer;
    const yaw = (2 - i) * quarter;
    const crown = o.side === 'ruin' ? 'ruin' : inner ? 'inner' : 'battlement';
    add(crown, o, { x: x + dx * reach, z: z + dz * reach, y: y + h, yaw, sx });
    if (line && !inner && o.side === 'outer' && random(o, world.seed) < 0.093) {
      add('hoarding', o, { x: x + dx * 1.75, z: z + dz * 1.75, y: y + h, yaw });
    }
    if (o.side === 'banner' && (o.outer || o.open) & (1 << i)) {
      add('banner', o, { x: x + dx * 2.14, z: z + dz * 2.14, y: y + h - 2.35, yaw });
    }
  });
}

function city(o, add, world) {
  o.modules.forEach(({ x, z, links }, i) => {
    const module = { ...o, x, z, cells: [o.cells[i]] };
    add('city', module, { cut: true });
    const r = random(module, world.seed);
    if (r > 0.72) add('chimney', module, { x: x + 0.64, y: o.y + 4.68, z: z - 0.71, cut: true, loose: true });
    for (let d = 0; d < 4; d++) {
      const face = (r + d * 0.35) % 1;
      const front = face < 0.17 ? 'store' : face < 0.6 ? 'facade' : 'shutters';
      add(links & (1 << d) ? 'join' : front, module, { yaw: (2 - d) * quarter, cut: true });
    }
  });
}

function prop(o, add, world, lights) {
  const { id, x, y, z } = o;
  if (omit.has(id)) return;
  if (o.modules) return city(o, add, world);
  let name = aliases[id] ?? id;
  const r = random(o, world.seed);
  const size = o.size || 1;
  const options = { sx: size, sy: size, sz: size, cut: homes.has(id) || furniture.has(id), loose: furniture.has(id) };
  if (id === 'table' || id === 'bed') name = o.variant ?? id;
  if (id === 'chest' && o.open) name = 'opened';
  if (id === 'house') name = ['house', 'farm', 'croft'][Math.floor(r * 3)];
  if (id === 'dais') Object.assign(options, { sx: o.w / 3.8, sz: o.d / 3.8 });
  if (id === 'hatch') options.sx = options.sz = 1.16;
  if (id === 'helm') options.y = world.decks[o.cell];
  if (id === 'mast') {
    Object.assign(options, { sy: 0.88 + 0.24 * r, detail: 64 });
    const ship = world.ships.find((s) => s.cells.includes(o.cell));
    const station = ship?.stations.find((a) => Math.abs(a.z - z) <= 2);
    if (station)
      for (const s of [-1, 1]) {
        const width = (s === 1 ? station.r - x : x - station.l) - 0.55;
        add('shroud', o, { sx: width / 8, sy: options.sy, yaw: s < 0 ? Math.PI : 0, detail: 53 });
      }
  }
  if (id === 'bones' || id === 'shipwreck' || id === 'reef') options.yaw = r * Math.PI * 2;
  if (world.cells[o.cell]?.decor) options.z = z + 0.46;
  if (id === 'statue') add('corbel', o, { z: options.z ?? z });
  if (id === 'throne') {
    const stair = world.walls.find((p) => p.id === 'stairs' && p.x === x && p.z - 4 * Math.cos(p.yaw) === z);
    if (stair) {
      const top = stair.y + stair.height;
      add('plinth', o, { sy: (top - y) / 2.4 });
      // whom it belongs to stands before it: it need not step aside for him
      Object.assign(options, { y: top + 0.05, z: z - 0.7 * Math.cos(stair.yaw), cut: false, loose: false });
    }
  }
  if (id === 'torch' || id === 'camp fire' || id === 'fire') {
    lights.push({ x, y: y + (id === 'torch' ? 0.75 : 0.6), z, strength: id === 'fire' ? 2 : 1 });
  }
  add(name, o, options);
}

/** Turn the generator's world-space sockets into reusable instances. */
export function plan(world) {
  const items = [],
    lights = [];
  const key = (i) => (i % world.w) + 1 + ',' + (Math.floor(i / world.w) + 1);
  function add(name, o, opts = {}) {
    const footprint = o.cells ?? [o.cell];
    const keys = opts.cut ? footprint.map(key) : [];
    const tint = 0.82 + 0.34 * random(o, world.seed);
    const detail = name === 'mast' ? 60 : 24;
    items.push({
      name,
      x: o.x,
      y: o.y,
      z: o.z,
      yaw: o.yaw || 0,
      sx: 1,
      sy: 1,
      sz: 1,
      detail,
      tint,
      keys,
      footprint,
      ...opts,
    });
  }
  for (const o of world.samples ?? []) add(o.id, o, { sample: true });
  const curved = new Set();
  for (const b of world.bastions ?? []) {
    const corners = new Set();
    for (const i of b.cells) {
      curved.add(i);
      const face = world.cells[i].round?.toLowerCase();
      if (!face || corners.has(face)) continue;
      corners.add(face);
      const north = face.startsWith('n');
      const x = b.x + (face.endsWith('w') ? -1 : 1) * (b.w / 2 - 8);
      const z = b.z + (north ? 8 - b.d / 2 : b.d / 2 - 12);
      const footprint = b.cells.filter((j) => world.cells[j].round?.toLowerCase() === face);
      add('bend' + face, b, { x, z, footprint });
    }
  }
  for (const o of world.walls) {
    if (!curved.has(o.cell)) wall(o, add, world);
  }
  for (const o of world.things) prop(o, add, world, lights);
  for (const ship of world.ships) add(hull(ship, world), { x: 0, y: 0, z: 0 }, { detail: 240 });
  return { items, lights };
}
