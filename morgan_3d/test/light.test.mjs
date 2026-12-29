import test from 'node:test';
import assert from 'node:assert/strict';
import { build } from '../js/world/world.js';
import { load, missions } from './missions.mjs';
import './three.mjs';

const { BOUNCE } = await import('../js/scenery/light.js');

test('steel mirrors the ground of its own mission, not a meadow everywhere', () => {
  for (const mission of missions) {
    const { base, kind } = build(load(mission));
    if (kind !== 'cave') assert.ok(BOUNCE[base], `mission ${mission}: ${base}`);
  }
});
