import { dimensions } from './dimensions.js';
import { dirs, heightAt, cell, each, hash, rect } from './math.js';
import { wall, isWall, stepsOf, THRONE } from './walls.js';
import { scatter, woods } from './plants.js';

function prop(id, x, y, z, yaw, i, size = 1) {
  const [width, depth] = dimensions[id] ?? [1, 1];
  return { id, x, y, z, yaw, size, w: width * size, d: depth * size, cell: i };
}

function groupThings(w) {
  const out = [];
  for (const g of w.groups) {
    if (!g.id || g.cells.some((j) => w.cells[j].relief || w.cells[j].tree)) continue;
    const c = w.cells[g.cells[0]],
      i = g.cells[0];
    const y = c.wet ? w.water.level : heightAt(w, g.x, g.z);
    const a = prop(g.id, g.x, y, g.z, 0, i);
    a.cells = g.cells;
    a.variant = g.group;
    if (g.id === 'sandbar') {
      a.w = g.w;
      a.d = g.d;
    }
    if (g.id === 'dais') {
      a.w = g.w;
      a.d = g.d;
    }
    if (g.id === 'helm') a.y = w.decks[i] + 0.25;
    if (g.id === 'city house') {
      a.modules = g.cells.map((j) => {
        const x = (j % w.w) + 1,
          z = Math.floor(j / w.w) + 1;
        let links = 0;
        dirs.forEach(([dx, dz], k) => {
          if (cell(w, x + dx, z + dz)?.cluster === c.cluster) links |= 1 << k;
        });
        return { x: 4 * x + 2, z: 4 * z + 2, links };
      });
      a.w = g.w;
      a.d = g.d;
    }
    if (g.id === 'gate') {
      const piece = wall(w, c, g.l, g.t, i, { y, surface: 'ground' });
      w.walls.push({ ...piece, x: g.x, z: g.z, length: g.w, cells: g.cells });
    } else out.push(a);
  }
  return out;
}

function small(w, c, x, z, i, stand) {
  const id = c.thing,
    yaw = c.axis === 'z' ? Math.PI / 2 : 0;
  let u = x * 4 + 2,
    v = z * 4 + 2,
    y = stand.y;
  if (id === 'dais') {
    stand.y += 0.6;
    stand.surface = 'dais';
  }
  if (id === 'throne' && stepsOf(w, x, z))
    Object.assign(stand, { y: THRONE, surface: 'dais', front: stepsOf(w, x, z) });
  if (['house', 'hut', 'chapel', 'barn', 'ship'].includes(id)) stand.surface = 'interior';
  if (
    ['bush', 'sheep', 'cactus', 'tree stump', 'trough', 'graves', 'barrel', 'chest', 'bones', 'camp fire'].includes(id)
  ) {
    const sign = hash(x, z, w.seed + 29) < 0.5 ? -1 : 1;
    u += sign * 1.28;
    v += 1.36;
    y = w.decks?.[i] || heightAt(w, u, v);
  }
  const a = prop(id, u, y, v, yaw, i);
  a.open = !!c.open;
  if (id === 'cannon') a.yaw = cell(w, x - 1, z)?.wet ? Math.PI : 0;
  return a;
}

function place(w, c, x, z, i) {
  const trees = [],
    stones = [],
    things = [],
    walls = [];
  const y = heightAt(w, x * 4 + 2, z * 4 + 2);
  const stand = { y, walk: c.walk, room: c.walk ? 3 : 0, surface: 'ground' };
  if (w.decks?.[i]) {
    stand.y = w.decks[i];
    stand.surface = 'deck';
  }
  if (c.thing === 'shaft') stand.surface = 'shaft';
  if (c.thing === 'bridge' || c.thing === 'plank') stand.surface = c.thing;
  if (c.thing && !c.part && !c.relief && !c.cluster && !c.tree) {
    if (isWall(c.thing)) walls.push(wall(w, c, x, z, i, stand));
    else if (!['boundary', 'shaft', 'stones'].includes(c.thing)) things.push(small(w, c, x, z, i, stand));
  }
  if (c.cluster === 'dais') {
    stand.y = 0.6;
    stand.surface = 'dais';
  }
  if (c.part && c.thing === 'ship') {
    stand.y = 0.4;
    stand.surface = 'deck';
  }
  if (c.thing === 'gate' && c.open) stand.surface = 'passage';
  if (c.decor) things.push(prop(c.decor, 4 * x + 2, y + 1.3, 4 * z + 3.9, 0, i));
  if (c.torch) things.push(prop('torch', 4 * x + 2, y + 2.25, 4 * z + 4.14, 0, i));
  scatter(w, c, x, z, i, trees, stones);
  for (const o of [...trees, ...stones]) {
    const radius = o.kind === 'fir' || typeof o.kind === 'string' ? 0.24 : o.size / 2;
    if (stand.walk) stand.room = Math.min(stand.room, 2 * (Math.hypot(o.x - x * 4 - 2, o.z - z * 4 - 2) - radius));
  }
  w.stand[i] = stand;
  w.instances[i] = { trees, stones, things, walls };
}

export function populate(w, r, exterior = false) {
  if (!r || exterior) w.outside = woods(w);
  each(w, r ?? rect(w), (c, x, z, i) => place(w, c, x, z, i));
  for (const key of ['trees', 'stones', 'things', 'walls']) {
    w[key] = w.instances.flatMap((item) => item[key]);
  }
  w.trees.push(...w.outside);
  w.things.push(...groupThings(w));
  for (const ship of w.ships) w.walls.push(...ship.rails);
  w.light.torches = w.things.filter((p) => ['torch', 'fire', 'camp fire'].includes(p.id));
}
