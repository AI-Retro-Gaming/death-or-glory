import test from 'node:test';
import assert from 'node:assert/strict';
import './three.mjs';

const { Crowd } = await import('../js/figures/crowd.js');
const { Troop } = await import('../js/figures/troop.js');

const still = [{ clip: 'stand', duration: 2, loop: true }];
const poses = { sockets: {}, bone: () => 0, row: () => 0, point: (joint, row, out) => out.set(0, 0, 0) };
const model = { height: 1.8, poses, parts: {}, isRobed: false };
const posts = {
  waterLevel: -50,
  floor: () => 0,
  top: () => 0,
  height: () => 0,
  at: () => null,
  places: (x, y, count) => Array.from({ length: count }, (_, i) => ({ x: i, z: 0, y: null })),
};

/** A figure of the game on the map, and the life points each of its men seems to have lost. */
function onMap(kind, le) {
  const crowd = new Crowd([]);
  const copies = [];
  const keeping = { add: (...how) => copies[copies.push(crowd.add(...how)) - 1] };
  const moves = Object.fromEntries(['stand', 'run', 'walk', 'ready', 'death', 'idle'].map((role) => [role, still]));
  const outfit = { model, family: 'man', moves, size: 1, hover: 0, tint: [1, 1, 1] };
  const figure = { id: 7, x: 2, y: 2, side: 'own', look: 'ol0', kind, le, move_class: 'foot' };
  return { troop: new Troop({ figure, outfits: [outfit], crowd: keeping, posts }), lost: () => copies.map(({ injured }) => injured) }; // prettier-ignore
}

test('a leader shows what he has lost: when he comes, when he is weakened and when he recovers', () => {
  const { troop, lost } = onMap('lead', 6);
  assert.deepEqual(lost(), [3]);
  troop.setStrength(4);
  assert.deepEqual(lost(), [5]);
  troop.setStrength(9);
  assert.deepEqual(lost(), [0]);
  troop.strength = 2; // a fight has been decided and is not shown yet
  assert.deepEqual(lost(), [0]);
  troop.suffer();
  assert.deepEqual(lost(), [7]);
});

test('men who are left when others have fallen are whole', () => {
  const { troop, lost } = onMap('unit', 4);
  troop.setStrength(3);
  troop.suffer();
  assert.deepEqual(lost(), [0, 0, 0, 0]);
});
