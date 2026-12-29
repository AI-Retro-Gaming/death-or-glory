// How smoothly the view draws: at which beats of the screen, how fine, and which shadow maps in which picture.
import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const THREE = await import('three');
const { Beat } = await import('../js/scene/beat.js');
const { Pace } = await import('../js/scenery/pace.js');
const { Glimpse } = await import('../js/scenery/glimpse.js');
const { makeSun } = await import('../js/scenery/sun.js');
const { Picture } = await import('../js/scenery/picture.js');

/** The beats at which a picture is drawn on a screen with so many a second, where every seventh comes too late. */
function beats(hertz, rate, late = 0) {
  const beat = new Beat();
  const out = [];
  for (let i = 1; i <= 240; i++) out.push(beat.takes((i * 1000) / hertz + (i % 7 ? 0 : late), rate));
  return out.slice(60);
}

test('pictures come evenly: at every second beat of a screen that is twice as fast as wanted', () => {
  assert.deepEqual(beats(120, 60).slice(0, 6), [true, false, true, false, true, false]);
  assert.ok(beats(60, 60).every(Boolean));
  assert.ok(beats(50, 60).every(Boolean), 'a slower screen gets all it can show');
  assert.equal(beats(144, 60).filter(Boolean).length, 90, '72 a second on a screen with 144');
  assert.deepEqual(beats(120, 60, 5).slice(0, 4), [true, false, true, false], 'late beats do not change the rhythm');
});

/** A card that needs `cost()` milliseconds for a picture with all points, and 35 % of that whatever their number. */
class Card {
  QUERY_RESULT = 1;
  QUERY_RESULT_AVAILABLE = 2;
  ANY_SAMPLES_PASSED_CONSERVATIVE = 3;
  cost = () => 0;
  pace = null;

  getExtension = () => ({ TIME_ELAPSED_EXT: 0, GPU_DISJOINT_EXT: 0 });
  createQuery = () => ({});
  beginQuery() {}
  endQuery() {}
  deleteQuery() {}
  deleteSync() {}
  getParameter = () => false;
  getQueryParameter(_query, what) {
    return what === this.QUERY_RESULT_AVAILABLE ? true : 1e6 * this.cost() * (0.35 + 0.65 * this.pace.share ** 2);
  }
}

/** Lets so many seconds pass on a screen with 60 pictures a second; returns how often the share changed. */
function run(card, pace, seconds) {
  let changes = 0;
  for (let time = 0; time < seconds;) {
    const step = Math.ceil((card.cost() * (0.35 + 0.65 * pace.share ** 2)) / (1000 / 60)) / 60;
    pace.begin();
    pace.end();
    if (pace.tick(step, 60)) changes++;
    time += step;
  }
  return changes;
}

function made(milliseconds) {
  const card = new Card();
  const pace = (card.pace = new Pace(card));
  card.cost = () => milliseconds;
  return [card, pace];
}

test('a picture the card has no time for gets fewer points at once, not step by step', () => {
  const [card, pace] = made(18);
  assert.equal(run(card, pace, 10), 1);
  assert.equal(pace.share, 0.53);
});

test('after a dear view the picture gets as fine as it was, but not before it has been even for a while', () => {
  const [card, pace] = made(9);
  assert.equal(run(card, pace, 5), 0);
  card.cost = () => 20;
  assert.equal(run(card, pace, 1), 1);
  assert.ok(pace.share < 0.6);
  card.cost = () => 9;
  assert.equal(run(card, pace, 2), 0);
  assert.equal(run(card, pace, 60), 1);
  assert.equal(pace.share, 1);
});

test('a processor that is late does not make the picture coarse', () => {
  const [, pace] = made(3);
  for (let i = 0; i < 300; i++) {
    pace.begin();
    pace.end();
    pace.tick(1 / 30, 60);
  }
  assert.equal(pace.share, 1);
});

test('what is asked whether it is seen is asked once until the answer is there', () => {
  let answer = null;
  let asked = 0;
  const gl = {
    QUERY_RESULT: 1,
    QUERY_RESULT_AVAILABLE: 2,
    createQuery: () => ({}),
    beginQuery: () => asked++,
    endQuery() {},
    getQueryParameter: (_query, what) => (what === 2 ? answer !== null : answer),
  };
  const glimpse = new Glimpse(gl);
  let drawn = 0;
  const watch = () => glimpse.watch(() => drawn++);
  watch();
  watch();
  assert.deepEqual([asked, drawn, glimpse.isSeen], [1, 2, true]);
  answer = 0;
  watch();
  assert.deepEqual([asked, drawn, glimpse.isSeen], [2, 3, false]);
});

test('every picture draws one of the maps of the sun anew, the near one every second time', () => {
  const sun = makeSun(new THREE.Scene(), new THREE.Vector3(1, 2, 1).normalize());
  const camera = new THREE.PerspectiveCamera(40, 16 / 9, 0.1, 2000);
  camera.position.set(0, 14, 0);
  camera.lookAt(0, 0, 30);
  camera.updateMatrixWorld();
  const drawn = (turn) => {
    sun.lights.forEach(({ shadow }) => (shadow.needsUpdate = false));
    sun.fit(camera, turn);
    return sun.lights.flatMap(({ shadow }, i) => (shadow.needsUpdate ? [i] : []));
  };
  assert.deepEqual(drawn(0), [0, 1, 2], 'all of them at first');
  assert.deepEqual([4, 5, 6, 7].map(drawn), [[0], [1], [0], [2]]);
  camera.position.x += 400;
  camera.updateMatrixWorld();
  assert.deepEqual(drawn(8), [0, 1, 2], 'and when the eye is somewhere else');
});

test('a coarser picture lies in a corner of the same buffers, and its places still lead back to the land', () => {
  const pic = new Picture({}, { sky: {} });
  const camera = new THREE.PerspectiveCamera(40, 16 / 9, 0.1, 2000);
  camera.position.set(3, 8, 20);
  camera.lookAt(0, 0, 0);
  camera.updateMatrixWorld();
  const point = new THREE.Vector3(1, 0.5, -4);
  let thrown = 0;
  pic.main.addEventListener('dispose', () => thrown++);
  for (const points of [
    [1600, 900],
    [944, 531],
    [1600, 900],
  ]) {
    // prettier-ignore
    pic.size(points, [1600, 900], [1600, 900]);
    pic.camera(camera, 1);
    const { x: share, y } = pic.u.uFilled.value;
    assert.ok(Math.abs(share - points[0] / 1600) < 1e-9 && Math.abs(y - points[1] / 900) < 1e-9);
    assert.deepEqual(pic.main.viewport.toArray(), [0, 0, ...points]);
    assert.deepEqual([pic.main.width, pic.ao.width, pic.ao.viewport.z], [1600, 800, points[0] >> 1]);
    const at = point.clone().project(camera);
    const place = new THREE.Vector4(at.x + 1, at.y + 1, 0, 0).multiplyScalar(share).add(new THREE.Vector4(-1, -1, at.z, 1)); // prettier-ignore
    place.applyMatrix4(pic.u.uPI.value);
    const back = new THREE.Vector3(place.x, place.y, place.z).divideScalar(place.w).applyMatrix4(camera.matrixWorld);
    assert.ok(back.distanceTo(point) < 1e-3, `${back.toArray()}`);
    assert.equal(pic.grows, points[0] < 1600);
  }
  assert.equal(thrown, 1, 'the buffers are made once');
  pic.size([800, 450], [800, 450], [1600, 900]);
  assert.deepEqual([pic.main.width, pic.u.uFilled.value.x], [800, 1], 'the player has chosen half of the points');
});
