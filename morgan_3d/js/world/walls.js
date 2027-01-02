import { cell, dirs } from './math.js';

const stone = ['wall', 'round tower', 'square tower', 'gate', 'door', 'masonry', 'stairs'];
const join = (a, b) => a === b || (stone.includes(a) && stone.includes(b)) || (a === 'bulkhead' && b === 'stairs');
export const isWall = (id) => stone.includes(id) || ['fence', 'palisade', 'bridge', 'plank', 'bulkhead'].includes(id);

/** So high stands a throne at the end of a flight of steps, metres. */
export const THRONE = 1.2;

/** Which way a throne looks down the steps that lead up to it: 1 to the south, -1 to the north, 0 when there are none. */
export const stepsOf = (w, x, z) =>
  [1, -1].find((dz) => {
    const { thing, rise = 'north' } = cell(w, x, z + dz) ?? {};
    return thing === 'stairs' && rise === (dz > 0 ? 'north' : 'south');
  }) ?? 0;

export function wall(w, c, x, z, i, stand) {
  const id = c.thing,
    tower = id.endsWith('tower');
  const bridge = ['plank', 'bridge'].includes(id),
    fence = ['fence', 'palisade'].includes(id);
  const gate = ['gate', 'door'].includes(id),
    stairs = id === 'stairs';
  let links = 0,
    inner = 0,
    outer = 0;
  for (let j = 0; j < 4; j++) {
    const [dx, dz] = dirs[j],
      next = cell(w, x + dx, z + dz);
    if (join(id, next?.thing)) links |= 1 << j;
    else if (next?.paved || next?.ground === 'dungeon floor') inner |= 1 << j;
    else outer |= 1 << j;
  }
  const count = dirs.filter((_, j) => links & (1 << j)).length;
  const straight = links === 5 || links === 10;
  const shape = ['post', 'end', straight ? 'straight' : 'corner', 'tee', 'cross'][count];
  const dir = c.axis
    ? +(c.axis === 'z')
    : links === 5
      ? 1
      : links === 10
        ? 0
        : dirs.findIndex((_, j) => links & (1 << j) && !(links & (1 << ((j + 3) % 4))));
  let y = stand.y,
    h = 3.5;
  if (bridge) {
    h = 0.32;
    stand.y = id === 'plank' ? 1.2 : 0;
    y = stand.y - h;
    stand.surface = id;
  } else if (fence) {
    h = id === 'palisade' ? 1.9 : 1.12;
  } else if (stairs) {
    const leadsToThrone = cell(w, x, z + (c.rise === 'south' ? 1 : -1))?.thing === 'throne';
    h = leadsToThrone ? THRONE : w.kind === 'ships' ? 2 : w.closed ? 1.6 : 2.4;
    y = w.kind === 'ships' ? (w.decks[i] > 3 ? 3.2 : 1.2) : 0;
    stand.y = y + h / 2;
    stand.surface = 'stairs';
    stand.ramp = { from: y, to: y + h, run: 4, rise: c.rise ?? 'north' };
  } else if (id === 'bulkhead') {
    y = w.decks[i];
    h = 2;
  } else if (gate) {
    h = id === 'door' ? 2.7 : w.closed ? 3.5 : 5;
    if (c.open) stand.surface = 'passage';
  } else {
    y = 0;
    h = tower ? 5 : w.closed ? 3.5 : c.style === 'outer' ? 4.6 : 3.2;
    if (c.walk) {
      stand.y = h;
      stand.surface = tower ? 'platform' : 'rampart';
    }
  }
  const direction = stairs ? (c.rise === 'south' ? 2 : 0) : Math.max(0, dir);
  return {
    id,
    shape,
    x: 4 * x + 2,
    y,
    z: 4 * z + 2,
    yaw: (direction * Math.PI) / 2,
    direction,
    height: h,
    length: 4,
    links,
    open: 15 ^ links,
    inner,
    outer,
    side: c.style ?? (inner ? 'inner' : 'outer'),
    battlements: !w.closed && (tower || id === 'wall'),
    passage: !!c.open,
    torch: !!c.torch,
    round: c.round,
    segment: c.segment,
    bastion: c.bastion,
    cell: i,
  };
}
