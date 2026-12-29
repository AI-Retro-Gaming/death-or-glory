import * as THREE from 'three';

/** Colour of the light that comes back from the land, by what most of it is made of (world.base). */
export const BOUNCE = {
  grass: [0.085, 0.105, 0.045],
  sand: [0.2, 0.15, 0.085],
  'brown rock': [0.12, 0.095, 0.065],
  "ship's deck": [0.13, 0.095, 0.06],
  'dungeon floor': [0.09, 0.085, 0.075],
};
const HORIZON = 0.5;

/** Puts the light over a land (world/daylight.js) into everything the scenery is drawn with. */
export function shine(stage, light) {
  const { scene, shared, sky, sun, pic, world } = stage;
  const { sky: colors, air } = light;
  const land = BOUNCE[world?.base] ?? BOUNCE.grass;
  const [key, weather] = sun.lights;
  shared.uSun.value.fromArray(light.sun.direction).normalize();
  key.color.setRGB(...light.sun.color);
  key.intensity = light.sun.power;
  // read by what lies under the open sky, see gl.js
  weather.color.setRGB(light.wet, light.snow, world?.water?.level ?? -Infinity);
  weather.intensity = light.wet || light.snow ? 1 : 0;
  shared.uFill.value = light.fill;
  shared.uWind.value = light.wind;
  shared.uSkyLight.value.fromArray(light.skyLight);

  const u = shared.sky;
  u.uZenith.value.fromArray(colors.zenith);
  u.uHorizon.value.fromArray(colors.horizon);
  u.uGlow.value.fromArray(colors.glow);
  u.uClouds.value.fromArray(colors.clouds);
  u.uDeck.value.fromArray(colors.deck);
  u.uShare.value.set(colors.photo, colors.closedBy, colors.stars, colors.disc);
  u.uTurn.value.set(colors.turn, colors.moons);
  u.uCool.value.fromArray(air.cool);
  u.uWarm.value.fromArray(air.warm);
  u.uDust.value.set(...air.dust, air.dusty);
  u.uAir.value.set(air.density, air.near, air.thin);
  pic.u.uTone.value.fromArray(light.tone);
  pic.u.uColour.value = light.colour;

  sky.visible = !light.closed;
  scene.background = null;
  // The cave has diffuse bounce from the walls. Skip the outdoor environment capture.
  scene.environment =
    world?.closed && world.kind === 'cave'
      ? null
      : stage.skyLight.fill(
          land.map((c) => c * colors.level),
          HORIZON * colors.level,
        );
  scene.environmentIntensity = light.ambient;
  sun.invalidate();
}

/** Irradiance at half-metre spacing. Alpha records hot ground. */
export function visibility(w, shared) {
  const { nx, nz, offset, heights, mask } = w;
  const width = nx - 2 * offset,
    height = nz - 2 * offset;
  const rgba = new Uint8Array(width * height * 4);
  const tex = new THREE.DataTexture(rgba, width, height);
  tex.minFilter = tex.magFilter = THREE.LinearFilter;
  shared.uVis.value = tex;
  shared.uVisOn.value = 1;
  shared.uVisBox.value.set(mask[0] - 0.25, mask[1] - 0.25, mask[2] + 0.25, mask[3] + 0.25);

  function stamp(x, z, r, shade, fire = 0, lava = false) {
    const cx = (x - mask[0]) * 2,
      cz = (z - mask[1]) * 2,
      radius = r * 2;
    const x1 = Math.min(width, cx + radius),
      z1 = Math.min(height, cz + radius);
    for (let j = Math.max(0, Math.floor(cz - radius)); j < z1; j++) {
      for (let i = Math.max(0, Math.floor(cx - radius)); i < x1; i++) {
        const d = ((i - cx) ** 2 + (j - cz) ** 2) / (radius * radius);
        if (d > 1) continue;
        const k = (i + j * width) * 4;
        const a = (1 - d) ** 2,
          s = 1 - shade * a;
        rgba[k] = Math.min(255, rgba[k] * s + fire * a * 147);
        rgba[k + 1] = Math.min(255, rgba[k + 1] * s + fire * a * 47);
        rgba[k + 2] *= s;
        if (lava) rgba[k + 3] = Math.min(255, rgba[k + 3] + 255 * Math.min(1, 2.3 * a));
      }
    }
  }
  function update(lights = w.light.torches, pools = []) {
    for (let j = 0; j < height; j++)
      for (let i = 0; i < width; i++) {
        const k = (j * width + i) * 4,
          n = (j + offset) * nx + i + offset;
        const d = Math.min(i + offset, j + offset, nx - 1 - i - offset, nz - 1 - j - offset, 8);
        const horizon = heights[n - d] + heights[n + d] + heights[n - nx * d] + heights[n + nx * d] - 4 * heights[n];
        const openness = Math.max(0.51, 1 - 0.048 * Math.max(0, horizon));
        rgba[k] = 112 * openness;
        rgba[k + 1] = 129 * openness;
        rgba[k + 2] = 154 * openness;
        rgba[k + 3] = 0;
      }
    for (const t of w.trees)
      if (t.near) {
        stamp(t.x, t.z, t.height * 0.43, 0.25);
        stamp(t.x, t.z, 1, 0.49);
      }
    for (const a of w.walls) if (!a.passage) stamp(a.x, a.z, Math.min(4, a.height * 1.6), 0.43);
    for (const a of w.things) {
      if (a.id === 'lava') stamp(a.x, a.z, 3.5, 0, 0.6, true);
      else if (a.id !== 'fire') stamp(a.x, a.z, Math.max(0.6, Math.min(a.w, a.d) * 0.88), 0.32);
    }
    for (const g of w.groups)
      if (g.id === 'volcano') {
        stamp(g.x, g.z, Math.max(2, g.w * 0.21), 0, 1, true);
        for (const i of g.cells)
          if (w.cells[i].vent) {
            stamp((i % w.w) * 4 + 6, Math.floor(i / w.w) * 4 + 6, 3, 0, 0.75, true);
          }
      }
    for (const { x, z, strength = 1 } of lights) stamp(x, z, 8, 0, Math.min(1.6, strength));
    for (const a of pools) stamp(a.x, a.z, a.r, 0, 0, true);
    tex.needsUpdate = true;
  }
  return {
    update,
    dispose() {
      tex.dispose();
      shared.uVis.value = null;
      shared.uVisOn.value = 0;
    },
  };
}
