import test from 'node:test';
import assert from 'node:assert/strict';
import './three.mjs';

const THREE = await import('three');
const { UNMARKED, injuriesOn } = await import('../js/figures/injuries.js');
const { Crowd } = await import('../js/figures/crowd.js');

const WAIST = 0.15;
const JOINTS = { head_joint: 1.6, spine_003: 1.4, spine_002: 1.2, spine_001: 1.05 };

/** Somebody as round as a barrel, without arms and legs, and a cloak behind him. */
function barrel({ cloak = 0, names = Object.keys(JOINTS) } = {}) {
  const bones = names.map((name) => Object.assign(new THREE.Bone(), { name }));
  const boneInverses = names.map((name) => new THREE.Matrix4().makeTranslation(0, -JOINTS[name], 0));
  const shape = new THREE.CylinderGeometry(WAIST, WAIST, 1.8, 32, 1, true).translate(0, 0.9, 0);
  if (!cloak) return [{ bones, boneInverses }, shape];
  const behind = new THREE.PlaneGeometry(1, 1.5).translate(0, 0.9, -cloak);
  const points = [...shape.attributes.position.array, ...behind.attributes.position.array];
  const corners = [...shape.index.array, ...[...behind.index.array].map((i) => i + shape.attributes.position.count)];
  const both = new THREE.BufferGeometry().setAttribute('position', new THREE.Float32BufferAttribute(points, 3));
  return [{ bones, boneInverses }, both.setIndex(corners)];
}
const wounds = ({ uHurtAt, uHurtAlong, uHurtAcross }) =>
  uHurtAt.value
    .map((at, i) => ({ at, lost: at.w, along: uHurtAlong.value[i], across: uHurtAcross.value[i] }))
    .filter(({ lost }) => lost < 100);

test('wounds lie on the skin, the first ones in front, as long as they are meant to be', () => {
  const found = wounds(injuriesOn(...barrel(), { height: 1.8, blood: 'red' }));
  assert.ok(found.length >= 6, `${found.length} on head and body`);
  for (const { at, along, across } of found) {
    const out = new THREE.Vector3(at.x, 0, at.z);
    assert.ok(Math.abs(out.length() - WAIST) < 0.01, `${out.length()} from the middle`);
    const [a, b] = [along, across].map(({ x, y, z }) => new THREE.Vector3(x, y, z));
    assert.ok(Math.abs(a.dot(b)) / a.length() / b.length() < 1e-6, 'across is not along');
    assert.ok(Math.abs(a.dot(out)) / a.length() / out.length() < 0.15, 'it does not stand out of him');
    assert.ok(a.length() < b.length(), 'longer than wide');
  }
  const [first] = found.sort((a, b) => a.lost - b.lost);
  assert.ok(first.at.z > 0);
  const [twice] = wounds(injuriesOn(...barrel(), { height: 3.6, blood: 'red' })).filter(({ lost }) => lost === 3);
  const [once] = found.filter(({ lost }) => lost === 3);
  assert.ok(Math.abs(once.along.y / twice.along.y - 2) < 0.01, 'a giant has larger ones');
});

test('behind a cloak there is no skin, and who has no head is not wounded there', () => {
  const back = (figure) => wounds(injuriesOn(...figure, { height: 1.8, blood: 'red' })).find(({ at }) => at.z < 0);
  assert.ok(Math.abs(back(barrel({ cloak: 0.3 })).at.z + 0.3) < 1e-6, 'the cloak is torn');
  assert.equal(back(barrel({ cloak: 0.3 })).along.w, 0);
  const headless = barrel({ names: ['spine_003', 'spine_002', 'spine_001'] });
  assert.ok(wounds(injuriesOn(...headless, { height: 1.8, blood: 'red' })).every(({ at }) => at.y < 1.5));
});

test('bones and stones show none', () => {
  assert.equal(injuriesOn(...barrel(), { height: 1.8, blood: 'bone' }), UNMARKED);
  assert.equal(wounds(UNMARKED).length, 0);
});

test('a wound opens and closes before the eyes, and who comes wounded is so at once', () => {
  const copy = new Crowd([]).add({}, { size: 1, tint: [1, 1, 1] });
  copy.injured = 3;
  copy.steps(5, 0);
  assert.equal(copy.hurt, 3);
  copy.injured = 5;
  copy.steps(5, 0.1);
  assert.ok(copy.hurt > 3 && copy.hurt < 5, `${copy.hurt}`);
  copy.steps(5, 1);
  assert.equal(copy.hurt, 5);
  copy.injured = 0;
  copy.steps(5, 2);
  assert.equal(copy.hurt, 0, 'healed');
});
