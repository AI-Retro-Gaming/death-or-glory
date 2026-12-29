import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import { load, missions } from './missions.mjs';

const { build, heightAt } = await import('../js/world/world.js');
const { CELL, Posts } = await import('../js/figures/posts.js');
const { Arenas } = await import('../js/scene/arena.js');

const cellOf = (at) => Math.floor(at / CELL);

/** The cells men stand on in a place, seen from its middle: two rows of five. */
function cellsOf({ x, z, yaw }) {
  const [sin, cos] = [Math.sin((yaw * Math.PI) / 180), Math.cos((yaw * Math.PI) / 180)];
  return [-2, -1, 0, 1, 2].flatMap((right) =>
    [-0.5, 0.5].map((near) => [
      cellOf(x + (right * cos + near * sin) * CELL),
      cellOf(z + (-right * sin + near * cos) * CELL),
    ]),
  );
}

test('in every mission there is open, level ground for a fight, wherever it is', () => {
  for (const mission of missions) {
    const world = build(load(mission));
    const posts = new Posts(world);
    const arenas = new Arenas(world, posts);
    const [w, h] = world.play;
    const stand = (x, y) => world.stand[(y - 1) * world.w + x - 1];
    let [open, all] = [0, 0];
    for (let y = 2; y <= h; y += 7)
      for (let x = 2; x <= w; x += 7) {
        const place = arenas.find({ cell: [x, y] });
        const cells = cellsOf(place);
        const heights = cells.map(([a, b]) => heightAt(world, (a + 0.5) * CELL, (b + 0.5) * CELL));
        const name = `mission ${mission}, fight at ${x},${y}`;
        assert.ok(Math.max(...heights) - Math.min(...heights) < 1.6, `${name}: no slope`);
        assert.ok(
          cells.every(([a, b]) => !posts.at(a, b)),
          `${name}: no houses`,
        );
        all += cells.length;
        open += cells.filter(([a, b]) => stand(a, b)?.walk).length;
      }
    assert.ok(open / all > 0.97, `mission ${mission}: men can stand on ${open} of ${all} cells`);
  }
});

test('of two places as good, the one the player has seen is taken; whoever lives in the water stays there', () => {
  const world = build(load(1));
  const arenas = new Arenas(world, new Posts(world));
  const cell = [8, 10];
  const usual = arenas.find({ cell });
  const [x] = cellsOf(usual)[0];
  const isHidden = (a) => a >= x;
  const hidden = (place) => cellsOf(place).filter(([a]) => isHidden(a)).length;
  assert.ok(hidden(arenas.find({ cell, isHidden })) < hidden(usual));
  const wet = world.cells.findIndex(({ wet }) => wet);
  const cells = cellsOf(arenas.find({ cell: [(wet % world.w) + 1, Math.floor(wet / world.w) + 1], isAfloat: true }));
  const swims = cells.filter(([a, b]) => world.cells[(b - 1) * world.w + a - 1]?.wet).length;
  assert.ok(swims >= 7, `${swims} of ${cells.length} cells are water`);
});

test('a place tells for how many metres nothing hides the men', () => {
  const world = build(load(12));
  const arenas = new Arenas(world, new Posts(world));
  const { z, yaw, open } = arenas.find({ cell: [9, 8] });
  assert.equal(yaw, 0);
  assert.deepEqual([z, open], [32, 8], 'the passage is three cells wide');
  const meadow = build(load(1));
  assert.equal(new Arenas(meadow, new Posts(meadow)).find({ cell: [8, 10] }).open > 4, true);
});
