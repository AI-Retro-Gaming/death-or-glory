import { plan } from './plan.js';
import { batches } from './batches.js';

function standing(world, x, z) {
  const col = Math.floor(x / 4) - 1,
    row = Math.floor(z / 4) - 1;
  if (col < 0 || col >= world.w || row < 0 || row >= world.h) return null;
  const stand = world.stand[row * world.w + col];
  if (!stand?.walk || ['ground', 'shaft'].includes(stand.surface)) return null;
  if (!stand.ramp) return stand.y;
  const { from, to, rise, run } = stand.ramp;
  const u = (x / run) % 1,
    v = (z / run) % 1;
  const t = { north: 1 - v, south: v, east: u, west: 1 - u }[rise];
  return from + (to - from) * t;
}

/** Attach a loaded layout to the stage and maintain its mutable state. */
export function townFor(stage, stocks, material, initial, layout) {
  let world = initial,
    drawn = batches(layout.items, stage, material, stocks.parts, world);
  let generation = 0,
    closed = false,
    occupied = new Set();
  const lights = layout.lights;
  material.userData.cut.value = initial.kind === 'dungeon' ? 1 : 0;
  return {
    lights,
    /** Apply a generator transaction. New families load before the old batch is retired. */
    change(next, change) {
      if (closed || !change?.changed?.length) return;
      const revision = ++generation;
      const replacement = plan(next);
      function commit() {
        if (closed || revision !== generation) return;
        const fresh = batches(replacement.items, stage, material, stocks.parts, next);
        fresh.occupy(occupied);
        drawn.dispose();
        drawn = fresh;
        world = next;
        lights.splice(0, lights.length, ...replacement.lights);
      }
      const loading = stocks.need(replacement.items);
      return loading ? loading.then(commit) : commit();
    },
    /** Advance screen-space detail and occupancy fades before the frame. */
    update(eye, zoom) {
      if (!closed) drawn.update(eye, zoom);
    },
    /** Use one-based tile keys such as "3,5". */
    occupy(cells) {
      occupied = new Set(cells);
      drawn.occupy(occupied);
    },
    /** Return a walkable structure height in metres, otherwise defer to the terrain. */
    top(x, z) {
      return closed ? null : standing(world, x, z);
    },
    /** Whether something built stands between two points. */
    blocks(from, to) {
      return !closed && drawn.blocks(from, to);
    },
    /** The room everything built takes up. */
    boxes() {
      return drawn.boxes();
    },
    /** Detach both render and shadow geometry. Library assets remain reusable. */
    dispose() {
      if (closed) return;
      closed = true;
      drawn.dispose();
      lights.length = 0;
    },
  };
}
