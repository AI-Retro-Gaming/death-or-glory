import test from 'node:test';
import assert from 'node:assert/strict';
import './three.mjs';
import { load } from './missions.mjs';
import { CELL, ORDERS, Posts, middle } from '../js/figures/posts.js';

const { build } = await import('../js/world/world.js');

const OPEN = { walk: true, surface: 'ground' };

/** A land of 5 x 5 cells; `built` puts something else on cells, "x,y" -> what one stands on there. */
function land(built = {}, { walls = [], things = [] } = {}) {
  const stand = Array.from({ length: 25 }, (_, i) => built[`${(i % 5) + 1},${Math.floor(i / 5) + 1}`] ?? OPEN);
  return new Posts({ w: 5, h: 5, stand, walls, things, water: { level: -1 } });
}
const place = (x, y) => ({ x: middle(x), z: middle(y) });
const inCell = ({ x, z }, [cx, cy]) => Math.abs(x - middle(cx)) < CELL / 2 && Math.abs(z - middle(cy)) < CELL / 2;
const apart = (a, b) => Math.hypot(a.x - b.x, a.z - b.z);
const closest = (men) => Math.min(...men.flatMap((a, i) => men.slice(i + 1).map((b) => apart(a, b))), Infinity);

test('nine men share an open cell without touching', () => {
  for (const face of [0, 0.7, Math.PI]) {
    const men = land().places(3, 3, 9, face);
    assert.equal(men.length, 9);
    assert.ok(men.every((man) => inCell(man, [3, 3]) && man.y === null));
    assert.ok(closest(men) > 0.9, `${closest(men)} m`);
  }
  assert.equal(land().places(3, 3, 4, 0, ORDERS.wide).length, 4);
});

test('on a tower everybody stands on its platform', () => {
  const posts = land({ '3,3': { walk: true, surface: 'platform', y: 6 } });
  assert.equal(posts.height(3, 3), 6);
  assert.ok(posts.places(3, 3, 9, 0).every((man) => man.y === 6 && inCell(man, [3, 3])));
  const [leader] = posts.places(3, 3, 1, Math.PI); // looks north and stands at that side
  assert.ok(leader.z < middle(3) - 0.5);
});

test('on a wall the men stand in two rows and look over it', () => {
  const posts = land({ '3,3': { walk: true, surface: 'rampart', y: 4 } }, { walls: [{ ...place(3, 3), links: 10 }] });
  const men = posts.places(3, 3, 8, Math.PI);
  assert.ok(men.every((man) => man.y === 4 && man.look === Math.PI));
  assert.equal(new Set(men.map((man) => man.z.toFixed(2))).size, 2);
});

test('at a house the men stand outside, along its open sides', () => {
  const inside = { walk: true, surface: 'interior', y: 0 };
  const solid = { walk: false, surface: 'ground' };
  const built = { '3,3': inside, '4,3': solid, '2,3': solid, '3,2': solid };
  const men = land(built, { things: [{ id: 'house', ...place(3, 3) }] }).places(3, 3, 4, 0);
  assert.ok(men.every((man) => man.z > middle(3) + CELL / 2));
  assert.ok(
    men.every((man) => Math.abs(man.look) < 0.01),
    'they look away from the wall',
  );
});

test('whoever has a throne stands before it, at the top of its steps', () => {
  const world = build(load(6));
  const posts = new Posts(world);
  const [lord] = posts.places(18, 6, 1, 0);
  const inFront = lord.z - middle(6);
  assert.ok(inFront > 0.8 && inFront < CELL / 2, `${inFront} m`);
  assert.equal(lord.y, null); // he can walk there
  const top = posts.floor(lord.x, lord.z);
  assert.ok(top > 1, `${top} m`);
  assert.ok(Math.abs(posts.floor(middle(18), 7 * CELL + 0.01) - top) < 0.05, 'the steps end where he stands');
  assert.ok(posts.floor(middle(18), 8 * CELL - 0.01) < 0.05, 'and begin on the ground');
});

test('the way to a tower leads up inside it, the way back down again', () => {
  const posts = land({ '3,3': { walk: true, surface: 'platform', y: 6 } });
  const [goal] = posts.places(3, 3, 1, 0);
  const up = posts.route([[1, 3], [2, 3], [3, 3]], [0, 0], goal); // prettier-ignore
  assert.deepEqual(up.map((step) => step.y), [null, null, 6, 6]); // prettier-ignore
  assert.deepEqual(up.at(-1), { x: goal.x, z: goal.z, y: 6 });
  const down = posts.route([[3, 3], [4, 3]], [0, 0], { ...place(4, 3), y: null }); // prettier-ignore
  assert.deepEqual(down.map((step) => step.y), [6, null, null]); // prettier-ignore
});

test('what is shot into the water comes down on its ground and not in the air above it', () => {
  const world = build(load(8));
  const posts = new Posts(world);
  const deep = world.cells.findIndex(({ wet }, i) => {
    const [x, y] = [(i % world.w) + 1, Math.floor(i / world.w) + 1];
    return wet && !posts.at(x, y) && posts.floor(middle(x), middle(y)) < posts.waterLevel;
  });
  const [x, z] = [middle((deep % world.w) + 1), middle(Math.floor(deep / world.w) + 1)];
  assert.equal(posts.top(x, z), posts.floor(x, z));
});
