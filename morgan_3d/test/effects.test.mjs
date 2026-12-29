import test from 'node:test';
import assert from 'node:assert/strict';
import './three.mjs';

const { PerspectiveCamera, Vector3 } = await import('three');
const { Effects } = await import('../js/effects/effects.js');

const SPELLS = 18;
const HARMS = ['burn', 'blast', 'shock', 'frost', 'acid', 'pierce', null];
const FROM = new Vector3(2, 1, 3);
const TO = new Vector3(14, 0, 6);
const FIELD = { floor: () => 0, top: () => 0, water: -1, cells: [{ wet: true }] };

/** `count` cells in rows of ten. */
const cells = (count) =>
  Array.from({ length: count }, (_, i) => ({ x: 14 + 4 * (i % 10), y: 0, z: 6 + 4 * Math.floor(i / 10), value: 1 }));

/** Effects on a stage that draws nothing but keeps what is to be drawn. */
async function open() {
  const camera = new PerspectiveCamera();
  camera.position.set(0, 38, 36);
  camera.lookAt(0, 0, 0);
  camera.updateMatrixWorld();
  const drawn = { meshes: [] };
  const stage = {
    pic: { main: {}, u: {}, w: 1600, h: 900 },
    world: { w: 48 },
    above: new Set(),
    shared: { uSun: { value: new Vector3(0, 1, 0) } },
    sun: { lights: [{ intensity: 5.6 }] },
    renderer: {
      getRenderTarget() {},
      setRenderTarget() {},
      async compileAsync() {},
      render: ({ children }) => (drawn.meshes = children),
    },
  };
  const effects = await Effects.open({ stage });
  effects.enter(FIELD);
  const draw = () => stage.above.forEach((layer) => layer(stage.renderer, camera));
  draw();
  return { effects, camera, draw, drawn };
}

/** Particles are kept in arrays of a fixed length. */
function assertRoom({ meshes }) {
  for (const { geometry } of meshes) {
    const { aStart } = geometry.attributes;
    assert.ok(geometry.instanceCount < aStart.count, 'Too many particles');
    assert.ok(aStart.data.array.subarray(0, geometry.instanceCount * 20).every(Number.isFinite));
  }
}

test('every spell strikes each of its cells once and is over after 2.6 s', async () => {
  const { effects, camera, draw, drawn } = await open();
  for (let spell = 0; spell < SPELLS; spell++) {
    for (const count of [1, 2, 9, 25, 60]) {
      for (const strength of [1, 2, 3, 4]) {
        effects.clear();
        const struck = [];
        const hit = (index, { from, throws, harm }) => {
          assert.ok((from === null || from.isVector3) && throws >= 0 && throws <= 1 && HARMS.includes(harm));
          struck.push(index);
        };
        const over = effects.spell(spell, { from: FROM, to: TO, cells: cells(count), strength, hit });
        effects.update(1.199, camera);
        draw();
        assertRoom(drawn);
        assert.ok(effects.isBusy);
        effects.update(1.401, camera);
        assert.ok(!effects.isBusy);
        await over;
        assert.deepEqual(
          struck.sort((a, b) => a - b),
          [...cells(count).keys()],
          `spell ${spell}`,
        );
      }
    }
  }
});

test('a shot tells how long it flies; an unknown one flies like an arrow', async () => {
  const { effects, camera } = await open();
  const arrow = effects.shot('arrow', FROM, TO);
  for (const name of ['arrow', 'bolt', 'stone', 'spit', 'star', 'spark', 'ball', 'flame', 'fire', 'bullet', 'other']) {
    effects.clear();
    const seconds = effects.shot(name, FROM, TO, { late: 0.4, misses: true });
    assert.ok(seconds > 0.4, name);
    if (name === 'other') assert.equal(seconds, arrow + 0.4);
    effects.hurry(true);
    effects.update(seconds / 4, camera);
    assert.ok(!effects.isBusy, `${name} is four times as fast in a hurry`);
    effects.hurry(false);
  }
});

test('a new battlefield ends the spell of the old one', async () => {
  const { effects, camera } = await open();
  const over = effects.spell(9, { from: FROM, to: TO, cells: cells(60), hit: () => assert.fail('It strikes nobody') });
  effects.enter(FIELD);
  await over;
  effects.update(20, camera);
});

test('auras, floods and everything small find room beside each other', async () => {
  const { effects, camera, draw, drawn } = await open();
  for (const name of ['shield', 'frozen', 'bound', 'burning', 'blinded']) {
    const aura = effects.aura(name, [TO]);
    aura.move(cells(60));
    effects.update(0.64, camera);
    draw();
    aura.end();
  }
  effects.flood(cells(230).map(({ x, y, z }) => ({ x, y, z, from: 'dry', to: 'water', ground: 0 })));
  effects.clash(TO);
  effects.hit(TO);
  effects.dust(14, 6);
  effects.splash(14, 0, 6);
  effects.camp(cells(60));
  effects.flicker(cells(60));
  effects.quake(2);
  effects.update(0.1, camera);
  draw();
  assertRoom(drawn);
  assert.ok(effects.tremble.length() > 0, 'The earth shakes');
});
