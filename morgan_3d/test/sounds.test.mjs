import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const THREE = await import('three');
const { Clock } = await import('../js/play/clock.js');
const { Sounds } = await import('../js/scene/sounds.js');
const { Marching } = await import('../js/scene/marching.js');

/** The eye stands at the origin and looks north. */
function heard() {
  const told = [];
  const clock = new Clock();
  const camera = new THREE.PerspectiveCamera();
  return { told, clock, sounds: new Sounds({ clock, camera: () => camera, tell: (cue) => told.push(cue) }) };
}
const at = (x, z) => new THREE.Vector3(x, 0, z);

test('the game hears what happens, to whom, how near and on which side', async () => {
  const { told, sounds } = heard();
  await sounds.make('clash', at(3, -4), { by: 'ol0', of: 'ea2', own: undefined });
  await sounds.make('cry', at(-60, 0), { by: 'ea2' });
  assert.deepEqual([told[0].what, told[0].by, told[0].of, told[0].loud], ['clash', 'ol0', 'ea2', 1]);
  assert.ok(Math.abs(told[0].side - 0.6) < 1e-6);
  assert.ok(told[1].loud < 0.4 && told[1].side === -1);
});

test('a blow is heard when it lands, and the game knows how fast time goes', async () => {
  const { told, clock, sounds } = heard();
  clock.rate = 2;
  const later = sounds.make('clash', at(0, -5), {}, 0.5);
  clock.tick(0.2);
  await Promise.resolve();
  assert.equal(told.length, 0);
  clock.tick(0.1);
  await later;
  assert.equal(told[0].rate, 2);
});

test('a troop that walks is heard at once and then every few metres, one that stands is not', () => {
  const { told, sounds } = heard();
  const marching = new Marching(sounds);
  const posts = { floor: () => 0, isHard: (x) => x > 5 };
  const man = { x: 0, z: 0 };
  const troop = { look: 'oa0', isWalking: true, alive: [man] };
  for (; man.x <= 10; man.x += 0.5) marching.update([troop], posts);
  assert.deepEqual(
    told.map(({ what, by, hard }) => [what, by, hard]),
    [
      ['step', 'oa0', false],
      ['step', 'oa0', false],
      ['step', 'oa0', true],
    ],
  );
  troop.isWalking = false;
  marching.update([troop], posts);
  assert.equal(told.length, 3);
});
