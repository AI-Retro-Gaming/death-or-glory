import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const THREE = await import('three');
const { metres } = await import('../js/figures/model.js');

test('a shape that is turned in its file is lit from the side the sun is on', () => {
  const packed = new THREE.PlaneGeometry(2, 2); // looks to +z
  packed.setAttribute('normal', new THREE.BufferAttribute(new Int8Array([0, 0, 127, 0, 0, 127, 0, 0, 127, 0, 0, 127]), 3, true)); // prettier-ignore
  const inFile = new THREE.Matrix4().makeRotationY(Math.PI / 2).scale(new THREE.Vector3(0.5, 0.5, 0.5));
  const shape = metres(packed, inFile);
  const [a, b, c] = [...shape.index.array]
    .slice(0, 3)
    .map((i) => new THREE.Vector3().fromBufferAttribute(shape.attributes.position, i));
  const outwards = b.sub(a).cross(c.sub(a)).normalize();
  const normal = new THREE.Vector3().fromBufferAttribute(shape.attributes.normal, 0);
  assert.ok(outwards.x > 0.99, 'the points are turned');
  assert.ok(normal.dot(outwards) > 0.99, 'and what they look at with them');
  assert.equal(packed.attributes.normal.getZ(0), 1, 'the file stays as it is');
});
