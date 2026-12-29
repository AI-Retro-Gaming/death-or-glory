import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const THREE = await import('three');
const { Shadows, rests } = await import('../js/scenery/shadows.js');

/** Notes what is drawn instead of drawing it. */
function renderer(log, scene, lights) {
  return {
    autoClear: true,
    shadowMap: {},
    setRenderTarget() {},
    initRenderTarget() {},
    copyTextureToTexture: (from, to) =>
      log.push(lights.some(({ shadow }) => shadow.map?.depthTexture === to) ? 'laid' : 'kept'),
    render(what) {
      if (what !== scene) return log.push('movers');
      log.push('land');
      for (const { shadow } of lights) {
        if (!shadow.needsUpdate) continue;
        shadow.map ??= { width: 4, height: 4, depthTexture: new THREE.DepthTexture(4, 4) };
        shadow.needsUpdate = false;
      }
    },
  };
}

const someone = () => ({ geometry: { instanceCount: 1 } });

test('who moves is drawn into the shadow map for every picture, the land only when the sun asks for it', () => {
  const lights = [new THREE.DirectionalLight()];
  const [{ shadow }] = lights;
  const scene = new THREE.Scene();
  const shadows = new Shadows(lights);
  shadows.movers[0].children.push(someone());
  const pictures = [true, false, false, true].map((isAsked) => {
    const log = [];
    shadow.needsUpdate = isAsked;
    shadows.draw(renderer(log, scene, lights), scene);
    return log.join(' ');
  });
  assert.deepEqual(pictures, ['land kept movers', 'laid movers', 'laid movers', 'land kept movers']);
});

test('nothing is drawn where nobody moves, and who has left leaves no shadow', () => {
  const lights = [new THREE.DirectionalLight()];
  const scene = new THREE.Scene();
  const shadows = new Shadows(lights);
  const picture = () => {
    const log = [];
    shadows.draw(renderer(log, scene, lights), scene);
    return log.join(' ');
  };
  lights[0].shadow.needsUpdate = true;
  shadows.movers[0].children.push(someone());
  assert.equal(picture(), 'land kept movers');
  shadows.movers[0].visible = false;
  assert.deepEqual([picture(), picture()], ['laid', '']);
});

test('a map that rests is left alone', () => {
  const lights = [new THREE.DirectionalLight(), new THREE.DirectionalLight()];
  const scene = new THREE.Scene();
  const shadows = new Shadows(lights);
  shadows.movers.forEach((movers) => movers.children.push(someone()));
  lights.forEach(({ shadow }) => (shadow.needsUpdate = true));
  lights[1].shadow.radius = 0;
  assert.deepEqual(lights.map(rests), [false, true]);
  const log = [];
  shadows.draw(renderer(log, scene, lights), scene);
  assert.equal(log.join(' '), 'land kept movers');
});
