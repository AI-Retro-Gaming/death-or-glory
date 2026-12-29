import assert from 'node:assert/strict';
import test from 'node:test';
import './three.mjs';

const THREE = await import('three');
const { Piece } = await import('../js/figures/piece.js');

const flown = (level, seconds = 4) => {
  const copy = { position: new THREE.Vector3(), turn: 0 };
  const how = { middle: new THREE.Vector3(0, 1.4, 0), radius: 0.05, speed: new THREE.Vector3(1.9, 3.1, 0), spin: 9 };
  const piece = new Piece(copy, { ...how, level, floor: () => 0, drips: () => {} });
  for (let time = 0; time < seconds; time += 1 / 60) piece.step(1 / 60, 0);
  return copy;
};

test('a part that was struck off comes to rest on the ground', () => {
  assert.ok(Math.abs(flown(null).position.y - (0.05 - 1.4)) < 1e-6);
});

test('an arm lies flat in the end, on one side or the other', () => {
  for (const level of [0.4, -1.2, 2.9]) {
    const turns = (flown(level).turn - level) / Math.PI;
    assert.ok(Math.abs(turns - Math.round(turns)) < 1e-3, `${level}: ${turns}`);
  }
});

test('a head may lie any way round', () => {
  const turns = flown(null).turn;
  assert.ok(Number.isFinite(turns) && turns > 1);
});
