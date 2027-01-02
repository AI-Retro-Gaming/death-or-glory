import { finishMaterial } from './material.js';
import { library } from './library.js';
import { plan } from './plan.js';
import { STONES } from './terrace.js';
import { townFor } from './town.js';

const isTop = ({ walk, surface }) => walk && ['platform', 'rampart'].includes(surface);

/** Open a reusable building kit. Base is the site root, as for the landscape. */
export async function makeKit({ base = './', renderer, stage }) {
  const root = new URL(String(base).replace(/\/?$/, '/') + 'assets/kit/', document.baseURI).href;
  const material = await finishMaterial(root, stage.shared);
  const stocks = library(root, material);
  return {
    /** Load just the families used by this world and attach them to the scene. */
    async raise(world) {
      const layout = plan(world);
      const stones = world.stand.some(isTop) ? STONES.map((name) => ({ name })) : [];
      await stocks.need([...layout.items, ...stones]);
      return townFor(stage, stocks, material, world, layout);
    },
    /** Release the shared texture arrays after disposing the last town. */
    dispose() {
      material.dispose();
      stocks.parts.clear();
    },
  };
}
