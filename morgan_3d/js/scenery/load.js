import { prepareGround } from './mesh.js';
import { excavate, minerals, caveLand } from './cave.js';
import { makeLand } from './land.js';
import { makeWater } from './water.js';
import { palette, surface } from './textures.js';
import { flora } from './flora.js';
import { plants } from './plants.js';
import { picture, pause } from './assets.js';
import { visibility } from './light.js';

/** Decode the active landscape and upload its textures between main-thread yields. */
export async function load(stage, world, light, step) {
  step(0);
  const { base, renderer, scene, shared } = stage;
  const aniso = Math.min(8, renderer.capabilities.getMaxAnisotropy());
  const indices = palette(world);
  if (stage.layers?.indices.join() !== indices.join()) stage.freeLayers();
  const outdoor = !world.closed && world.kind !== 'ships';
  const cave = world.closed && world.kind === 'cave';
  const work = [
    cave ? excavate(world) : prepareGround(world),
    cave ? minerals(base) : stage.layers || surface(base, indices, aniso),
    stage.rip || (cave ? null : picture(base + 'ripples.webp', { repeat: true, aniso })),
    stage.data || (outdoor ? flora(base) : null),
  ];
  stage.light = visibility(world, shared);
  step(0.15);
  const [arrays, layers, rip, data] = await Promise.all(work);
  if (!cave) stage.layers = layers;
  stage.rip = rip;
  stage.data = data;
  step(0.46);
  await pause();
  stage.turn = 0;
  stage.mood();
  stage.previous = undefined;
  stage.world = world;
  stage.configureBuffers();
  stage.shine(light);
  if (cave) await pause();
  stage.land = cave ? caveLand(world, shared, layers, arrays) : makeLand(world, shared, layers, rip, arrays);
  scene.add(stage.land.group);
  stage.lights();
  await pause();
  const photos = cave ? Object.values(layers).map((t) => t.value) : [layers.col, layers.nor];
  for (const photo of photos) {
    renderer.initTexture(photo);
    await pause();
  }
  step(0.64);
  await pause();
  stage.water = makeWater(world, stage.land, stage.pic, shared);
  stage.water.mesh.visible = world.water.kind !== 'none';
  scene.add(stage.water.mesh);
  if (outdoor) stage.plants = await plants(stage, world, stage.land);
  step(0.9);
  stage.stale = true;
  stage.pace.forget();
  stage.size(stage.width, stage.height);
  await pause();
}
