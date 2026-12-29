import assert from 'node:assert/strict';
import test from 'node:test';
import './three.mjs';

const THREE = await import('three');
const { Ground, levelsAhead } = await import('../js/figures/ground.js');
const { Half } = await import('../js/figures/piece.js');

test('who falls comes down as far as he gets, who flies meanwhile does not', () => {
  assert.deepEqual(levelsAhead([0, 0.1, 0.5, 0.2, 0.1, 0.1]), [0, 0.1, 0.1, 0.1, 0.1, 0.1], 'thrown and lying');
  assert.deepEqual(levelsAhead([0.9, 0.4, 0]), [0, 0, 0], 'a bird that is shot');
  assert.deepEqual(levelsAhead([0.3, -0.1, -0.2, -0.1]), [0, -0.1, -0.2, -0.1], 'raised only where he is in it');
});

test('a body lies on the ground however thick it is', () => {
  const [bone, box] = [new THREE.Bone(), new THREE.BoxGeometry(0.4, 1.8, 0.3).translate(0, 0.9, 0)];
  const { count } = box.attributes.position;
  box.setAttribute('skinIndex', new THREE.BufferAttribute(new Uint8Array(count * 4), 4));
  const weights = Float32Array.from({ length: count * 4 }, (_, i) => +(i % 4 === 0));
  box.setAttribute('skinWeight', new THREE.BufferAttribute(weights, 4));
  const liesAt = (clip) => ({ fall: 'end' })[clip] ?? null;
  const ground = new Ground({ bones: [bone], inverses: [new THREE.Matrix4()], shape: box, height: 1.8, liesAt });
  // it falls onto its back, and its middle comes to lie a metre above the ground
  const show = (moment) => {
    bone.rotation.x = (moment * Math.PI) / 4;
    bone.position.y = moment / 2;
    bone.updateMatrixWorld(true);
  };
  const sinks = ground.over('fall', 3, show);
  assert.ok(Math.abs(sinks[0]) < 1e-6 && Math.abs(sinks[2] - 0.85) < 1e-6, sinks.join(' '));
  assert.equal(ground.over('stand', 3, show), null);
  assert.ok(ground.isIn('fall') && !ground.isIn('stand'));
});

test('the upper half of a body falls beside the lower one and bleeds for a while', () => {
  const position = new THREE.Vector3();
  const copy = { position, shown: [], show: (parts) => copy.shown.push(parts), spot: (at, out) => out };
  let drops = 0;
  const half = new Half(copy, { way: { x: 1, z: 0 }, cut: {}, drips: () => drops++ });
  const body = { position: new THREE.Vector3(5, 0, 2), yaw: 1 };
  for (let i = 0; i < 60; i++) {
    half.step(0.05, 0);
    half.follow(['falls'], body);
  }
  assert.ok(position.x > 5.6 && position.x < 6 && position.y === 0 && position.z === 2, position.toArray().join(' '));
  assert.equal(copy.yaw, 1);
  assert.equal(copy.shown.length, 60);
  assert.ok(drops > 8 && drops < 20, `${drops}`);
});
