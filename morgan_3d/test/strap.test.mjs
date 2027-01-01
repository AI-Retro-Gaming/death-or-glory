import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const THREE = await import('three');
const { STRAP, backOf, strapTo } = await import('../js/figures/strap.js');
const { bandsOf } = await import('../js/figures/bands.js');

const [FORE, THICK] = [0.26, 0.05];

/** A left forearm with its hand, somewhere and turned, and its surface: a tube as long as both. */
function arm() {
  const root = new THREE.Group();
  const fore = Object.assign(new THREE.Bone(), { name: 'forearm_L' });
  fore.position.set(0.4, 1.3, 0.1);
  fore.rotation.set(0.4, -0.9, 0.3);
  const hand = Object.assign(new THREE.Bone(), { name: 'hand_L' });
  hand.position.set(FORE, 0, 0);
  root.add(fore.add(hand));
  root.updateMatrixWorld(true);
  const long = 1.4 * FORE;
  const shape = new THREE.CylinderGeometry(THICK, THICK, long, 24, 12).rotateZ(Math.PI / 2).translate(long / 2, 0, 0);
  shape.applyMatrix4(fore.matrixWorld);
  const { count } = shape.attributes.position;
  const four = (first) => new Float32Array(count * 4).map((_, i) => (i % 4 ? 0 : first));
  shape.setAttribute('skinIndex', new THREE.BufferAttribute(four(0), 4));
  shape.setAttribute('skinWeight', new THREE.BufferAttribute(four(1), 4));
  return { root, fore, bones: [fore, hand], shape };
}

test('a shield lies on the outer side of the forearm and goes with it', () => {
  const { root, fore, bones, shape } = arm();
  strapTo(root, bones, shape);
  const strap = root.getObjectByName(STRAP);
  const seen = (v) => strap.localToWorld(v);
  const [middle, front] = [new THREE.Vector3(), new THREE.Vector3(0, 0, 1)].map(seen);
  const inArm = fore.worldToLocal(middle.clone());
  assert.ok(inArm.x > FORE / 2 && inArm.x < FORE, 'behind it are elbow and fist');
  assert.ok(Math.abs(inArm.y - THICK) < 0.005, `on the arm, not in it: ${inArm.y.toFixed(3)} m`);
  const outer = new THREE.Vector3(0, 1, 0).transformDirection(fore.matrixWorld);
  assert.ok(front.sub(middle).angleTo(outer) < 1e-3, 'it looks where the outer side looks');
  fore.rotation.set(1, 0.2, -0.7);
  root.updateMatrixWorld(true);
  assert.ok(fore.worldToLocal(seen(new THREE.Vector3())).distanceTo(inArm) < 1e-6);
});

test('nobody gets two straps, and nobody without an arm gets one', () => {
  const { root, fore, bones, shape } = arm();
  strapTo(root, bones, shape);
  strapTo(root, bones, shape);
  assert.equal(fore.children.filter(({ name }) => name === STRAP).length, 1);
  const beast = new THREE.Group();
  strapTo(beast, [], shape);
  assert.equal(beast.children.length, 0);
});

test('the back of a shield is where the arm lies, not where its grip ends', () => {
  const at = (...points) => new THREE.BufferGeometry().setFromPoints(points.map((p) => new THREE.Vector3(...p)));
  const [grip, back, front, rim] = [
    [0, 0.02, -0.05],
    [0.15, 0, 0.04],
    [0.15, 0, 0.09],
    [0, 0.38, 0.01],
  ];
  assert.ok(Math.abs(backOf(at(grip, back, front, rim)) - 0.04) < 1e-6);
  assert.equal(backOf(at(grip)), 0);
});

test('two leather bands go round the arm, and their ends are in the shield', () => {
  const { root, fore, bones, shape } = arm();
  strapTo(root, bones, shape);
  const [back, front] = [0.01, 0.05];
  const shield = new THREE.CylinderGeometry(0.38, 0.38, front - back, 32).rotateX(Math.PI / 2);
  const bands = bandsOf(root, bones, shape, shield.translate(0, 0, (back + front) / 2));
  const strap = root.getObjectByName(STRAP);
  const { position, normal } = bands.attributes;
  const places = [];
  for (let i = 0; i < position.count; i++) {
    const p = new THREE.Vector3().fromBufferAttribute(position, i);
    assert.ok(p.z < front, 'nothing looks out of the front');
    assert.ok(new THREE.Vector3().fromBufferAttribute(normal, i).length() > 0.99);
    const inArm = fore.worldToLocal(strap.localToWorld(p.clone()));
    places.push({ x: inArm.x / FORE, far: Math.hypot(inArm.y, inArm.z), z: p.z });
  }
  const isBelow = ({ x }) => x < 0.6;
  for (const band of [places.filter(isBelow), places.filter((place) => !isBelow(place))]) {
    assert.ok(band.length > 0);
    assert.ok(Math.max(...band.map(({ x }) => x)) - Math.min(...band.map(({ x }) => x)) < 0.2, 'it is a band');
    assert.ok(
      band.every(({ far }) => far > THICK * 0.95),
      'it lies round the arm, not in it',
    );
    assert.ok(
      band.every(({ far }) => far < THICK * 2),
      'and close to it',
    );
    assert.ok(Math.max(...band.map(({ z }) => z)) > back, 'it is fastened in the shield');
  }
});
