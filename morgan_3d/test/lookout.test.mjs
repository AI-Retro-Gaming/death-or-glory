import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import { load, missions } from './missions.mjs';

const { build, heightAt } = await import('../js/world/world.js');
const { Posts } = await import('../js/figures/posts.js');
const { lookout, isOn } = await import('../js/scene/lookout.js');
const { terrace, sizeOf, STONES } = await import('../js/kit/terrace.js');

/** Every wall and tower of all missions somebody can stand on. */
function* sites() {
  for (const mission of missions) {
    const world = build(load(mission));
    const posts = new Posts(world);
    const size = world.play.map((cells) => (cells + 2) * 4);
    for (let y = 1; y <= world.h; y++)
      for (let x = 1; x <= world.w; x++) {
        const site = posts.at(x, y);
        if (site?.h) yield { name: `mission ${mission}, ${site.kind} at ${x},${y}`, site, world, size };
      }
  }
}

test('a fight on any wall or tower gets a terrace there, above the land and along the wall', () => {
  let count = 0;
  for (const { name, site, world, size } of sites()) {
    const ground = (x, z) => heightAt(world, x, z);
    const place = lookout(site, (x, z) => ({ top: ground(x, z), ground: ground(x, z) }), size);
    assert.ok(Number.isFinite(place.y) && Number.isFinite(place.ground), name);
    assert.ok(place.y >= site.h && place.y > place.ground, `${name}: the floor is not under the wall's`);
    if (site.along) assert.equal(place.yaw % 180 === 0, site.along === 'x', `${name}: seen from the side`);
    const items = terrace(place);
    assert.ok(items.length < 120, `${name}: ${items.length} stones`);
    for (const { x, y, z, name: stone } of items) {
      assert.ok([x, y, z].every(Number.isFinite), name);
      assert.ok(STONES.includes(stone), stone);
    }
    count++;
  }
  assert.ok(count > 50, `${count} places`);
});
