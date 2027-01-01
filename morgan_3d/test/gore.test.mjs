import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const { bleed, burst } = await import('../js/effects/gore.js');

const WOUND = { x: 0, y: 1.3, z: 0 };
const WAY = { x: 1, z: 0 };
const TIMES = 40;

/** What blood does that leaves a wound again and again, metres: how wide it gets in the air and on the ground, how far it comes. */
function widest(bleeds) {
  const seen = { air: 0, ground: 0, far: 0 };
  const most = (name, value) => (seen[name] = Math.max(seen[name], value));
  const e = new Proxy(
    {
      water: -1,
      top: () => 0,
      floor: () => 0,
      emit: (kind, x, y, z, t, life, first, last) => most('air', 2 * Math.max(first, last)),
      stain(x, y, z, t, stays, r, ink, [dx, dz]) {
        most('ground', 2 * r * (1 + Math.hypot(dx, dz)));
        most('far', Math.hypot(x, z));
      },
    },
    { get: (known, name) => known[name] ?? (() => {}) },
  );
  for (let i = 0; i < TIMES; i++) bleeds(e);
  return seen;
}

test('blood stays in proportion to the body it comes from', () => {
  const blow = widest((e) => bleed(e, 'red', WOUND, { way: WAY, much: 0.5 }));
  assert.ok(blow.air > 0.2 && blow.air < 0.5, `a blow: ${blow.air.toFixed(2)} m wide`);
  assert.ok(blow.ground < 0.7, `on the ground ${blow.ground.toFixed(2)} m`);
  assert.ok(blow.far < 2, `${blow.far.toFixed(2)} m away`);
  const death = widest((e) => bleed(e, 'red', WOUND, { way: WAY, much: 1.5 }));
  assert.ok(death.air > blow.air && death.air < 0.65, `a death: ${death.air.toFixed(2)} m wide`);
  assert.ok(death.far < 3, `${death.far.toFixed(2)} m away`);
  const half = widest((e) => burst(e, 'red', WOUND, { much: 1.3 }));
  assert.ok(
    half.air < 0.65 && half.far < 2.5,
    `a body cut in two: ${half.air.toFixed(2)} m, ${half.far.toFixed(2)} m away`,
  );
});

test('a bad wound bleeds more than a light one', () => {
  const count = (much) => {
    let drops = 0;
    const e = { water: -1, top: () => 0, floor: () => 0, emit: () => drops++, stain() {} };
    bleed(e, 'red', WOUND, { way: WAY, much });
    return drops;
  };
  assert.ok(count(0) < count(0.5) && count(0.5) < count(1.5));
});

test('a body that bursts bleeds about as much as one that dies of a blow, and less far', () => {
  const spilt = (bleeds) => {
    let [area, far] = [0, 0];
    const stain = (x, y, z, t, stays, r) => {
      area += r * r;
      far += Math.hypot(x, z) * r * r;
    };
    const e = { water: -1, top: () => 0, floor: () => 0, emit() {}, chips() {}, stain };
    for (let i = 0; i < 5 * TIMES; i++) bleeds(e);
    return { area, far: far / area };
  };
  const death = spilt((e) => bleed(e, 'red', WOUND, { way: WAY, much: 1.5 }));
  const half = spilt((e) => burst(e, 'red', WOUND, { much: 1.3 }));
  assert.ok(half.area < 1.2 * death.area, `${(half.area / death.area).toFixed(2)} of the blood`);
  assert.ok(half.far < 0.8 * death.far, `${(half.far / death.far).toFixed(2)} of the way`);
});
