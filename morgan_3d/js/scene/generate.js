import { build } from '../world/world.js';

/** Runs beside the page: makes the landscape of a battlefield from its tiles, their meaning and their pictures. */
self.onmessage = async ({ data: { base, map } }) => {
  try {
    self.postMessage({ world: await generate(base, map) });
  } catch (error) {
    self.postMessage({ error: String(error.stack ?? error) });
  }
};

async function generate(base, map) {
  const load = async (name) => {
    const answer = await fetch(`${base}data/tiles/${map.set}.${name}`);
    if (!answer.ok) throw new Error(`No land for the tile set ${map.set}`);
    return answer;
  };
  const [meaning, picture] = await Promise.all([
    load('json').then((answer) => answer.json()),
    load('png').then(async (answer) => createImageBitmap(await answer.blob())),
  ]);
  const { width, height } = picture;
  const pen = new OffscreenCanvas(width, height).getContext('2d');
  pen.drawImage(picture, 0, 0);
  const { data } = pen.getImageData(0, 0, width, height);
  return build({ ...map, meaning, sheet: { width, height, data } });
}
