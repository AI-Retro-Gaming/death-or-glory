import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const THREE = await import('three');
const { Flight, eyeOf } = await import('../js/scene/flight.js');
const { arrival, visit } = await import('../js/scene/routes.js');

const end = { target: new THREE.Vector3(60, 1, 130), distance: 52, yaw: 0, tilt: 46, lens: 38 };
const size = { width: 130, depth: 170 };
const flat = () => 0;
const air = { top: flat, isClear: () => true };
const over = (more = {}, top = flat) =>
  new Flight(arrival({ end, size, isKnown: true, places: [], air: { ...air, top }, ...more }), top);
const place = (x, z, more) => ({ target: new THREE.Vector3(x, 1, z), reach: 4.6, ...more });
const away = (a, b) => Math.hypot(a.x - b.x, a.z - b.z);

function isSame(a, b) {
  assert.ok(a.target.distanceTo(b.target) < 0.01);
  for (const name of ['distance', 'yaw', 'tilt', 'lens']) assert.ok(Math.abs(a[name] - b[name]) < 0.01, name);
}

/** Flies all the way; returns the views, one for each sixtieth of a second. */
function views(flight) {
  const out = [flight.step(0)];
  while (!flight.isOver) out.push(flight.step(1 / 60));
  return out;
}

test('the flight begins at the other end of the land, low, and ends where the player looks from', () => {
  const flight = over();
  const first = flight.at(0);
  assert.ok(first.target.z < 30 && first.tilt < 25);
  isSame(flight.at(flight.seconds), end);
});

test('it goes on for some seconds, without a jump, and comes to rest', () => {
  for (const places of [[], [place(20, 20), place(100, 60), place(30, 95)]]) {
    const flight = over({ places });
    const eyes = views(flight).map(eyeOf);
    const steps = eyes.slice(1).map((eye, i) => eye.distanceTo(eyes[i]));
    assert.ok(Math.max(...steps) < 1.6, `${Math.max(...steps)} m in a picture`);
    const jerks = steps.slice(1).map((step, i) => Math.abs(step - steps[i]));
    assert.ok(Math.max(...jerks) < 0.12, `${Math.max(...jerks)} m faster from picture to picture`);
    assert.ok(steps.at(-1) < 0.05);
    assert.ok(flight.seconds > 6 && flight.seconds < 22, `${flight.seconds} s`);
  }
});

test('it keeps above a tower in its way', () => {
  const tower = (x, z) => (Math.hypot(x - 80, z - 95) < 9 ? 34 : 0);
  const flight = over({}, tower);
  for (let t = 0; t <= 0.98; t += 0.01) {
    const eye = eyeOf(flight.at(t * flight.seconds));
    assert.ok(eye.y > tower(eye.x, eye.z) + 2, `at ${t.toFixed(2)}: ${eye.y.toFixed(1)}`);
  }
});

test('where the land is hidden the eye stays with the heroes', () => {
  for (const { target } of views(over({ isKnown: false }))) assert.ok(target.distanceTo(end.target) < 0.01);
});

test('it goes round every place from nearby, the furthest first, and says when it is there', () => {
  const seen = [];
  const near = place(40, 90, { reached: () => seen.push('near'), left: () => seen.push('left') });
  const far = place(100, 20, { reached: () => seen.push('far') });
  const all = views(over({ places: [near, far] }));
  assert.deepEqual(seen, ['far', 'near', 'left']);
  for (const { target } of [near, far]) {
    const here = all.filter((view) => away(view.target, target) < 1);
    assert.ok(here.length > 120 && Math.min(...here.map(({ distance }) => distance)) < 18);
    const yaws = here.map(({ yaw }) => yaw);
    assert.ok(Math.max(...yaws) - Math.min(...yaws) > 70, 'it goes round');
  }
});

test('a place is shown from where nothing hides it', () => {
  const isClear = (from, to) => from.x > to.x + 3; // a wall in the west
  const all = views(over({ places: [place(60, 40)], air: { top: flat, isClear } }));
  const here = all.filter((view) => away(view.target, { x: 60, z: 40 }) < 0.5);
  const clear = here.filter((view) => isClear(eyeOf(view), view.target));
  assert.ok(clear.length > here.length * 0.75, `${clear.length} of ${here.length}`);
});

test('who leaves out the flight misses nothing that was to happen', () => {
  let count = 0;
  const flight = new Flight(visit(end, [place(100, 20, { reached: () => count++, seconds: 5 })], end, air), flat);
  flight.step(0.5);
  assert.equal(count, 0);
  flight.finish();
  flight.finish();
  assert.equal(count, 1);
  assert.ok(flight.isOver);
});

test('a visit begins and ends at rest where the eye was', () => {
  const flight = new Flight(visit(end, [place(100, 20)], end, air), flat);
  isSame(flight.at(0), end);
  isSame(flight.at(flight.seconds), end);
  const [a, b] = [eyeOf(flight.at(0)), eyeOf(flight.at(1 / 60))];
  assert.ok(a.distanceTo(b) < 0.05);
});
