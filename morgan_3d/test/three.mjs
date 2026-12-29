// Lets tests import parts of the view that draw: what the page's import map does for the browser.
import { registerHooks } from 'node:module';

const LIB = new URL('../lib/', import.meta.url);

registerHooks({
  resolve(name, context, next) {
    if (name === 'three') return { shortCircuit: true, url: new URL('three.module.js', LIB).href };
    if (name.startsWith('three/addons/')) return { shortCircuit: true, url: new URL(name.slice(6), LIB).href };
    return next(name, context);
  },
});
