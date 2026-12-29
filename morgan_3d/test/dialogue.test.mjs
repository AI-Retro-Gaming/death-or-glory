import './three.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';

const { Dialogue } = await import('../js/scene/dialogue.js');

test('a guest who arrives when the conversation is over does not call the eye back', async () => {
  let arrive;
  const done = [];
  const note = (name) => () => done.push(name);
  const dialogue = new Dialogue({
    theatre: { at: () => null, troops: [] },
    camera: { look: note('look'), shoot: note('shoot'), release: note('release') },
    stage: { shared: { uLamp: { value: 0 } } },
    wardrobe: { dress: () => new Promise((resolve) => (arrive = resolve)) },
    field: {},
  });
  const shown = dialogue.show({ at: [3, 4], guest: 'ol5' });
  dialogue.close();
  arrive([]);
  await shown;
  assert.deepEqual(done, ['release']);
});
