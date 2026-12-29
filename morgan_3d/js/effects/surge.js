import { DataTexture, FloatType, LinearFilter, RGBAFormat } from 'three';

// The scenery grid has one vertex per metre. An inactive texel must stay ahead of the clock.
const lift = 0.42;
export class Surge {
  #uniforms;
  #previous;
  #state;
  #start;
  #end;
  #texture;
  /** `old(x, z)` tells whether there was water before, which stays at its level. */
  constructor(stage, start, duration, old) {
    const { world, water } = stage;
    const u = water?.U;
    if (!u?.tFl || !u?.uFl || u.uFl.value.x > 0 || !water.mesh.visible) return;
    const w = (world.w + 1) * 4 + 1,
      h = (world.h + 1) * 4 + 1;
    const field = new Float32Array(w * h * 4);
    for (let i = 0; i < field.length; i += 4) {
      field[i] = 99;
      const at = i / 4;
      field[i + 1] = world.water.level + (old(at % w, Math.floor(at / w)) ? 0 : lift);
    }
    const tex = (this.#texture = new DataTexture(field, w, h, RGBAFormat, FloatType));
    if (stage.renderer.extensions.has('OES_texture_float_linear')) tex.minFilter = tex.magFilter = LinearFilter;
    this.#uniforms = u;
    this.#previous = u.tFl.value;
    this.#state = u.uFl.value.clone();
    this.#start = start;
    this.#end = duration;
    u.tFl.value = tex;
    tex.needsUpdate = true;
  }

  add(x, z, t, u, v) {
    if (!this.#texture) return;
    const { width, height, data } = this.#texture.image;
    for (let j = -9; j <= 9; j++)
      for (let i = -9; i <= 9; i++) {
        const a = Math.round(x) + i,
          b = Math.round(z) + j;
        if (a <= 0 || b <= 0 || a >= width || b >= height) continue;
        const offset = 4 * (a + width * b);
        // Continue the wake beyond cell boundaries with increasing travel time.
        const distance = Math.sqrt(i * i + j * j);
        const fringe = Math.max(0, distance - 1.92);
        const ripple = 0.13 * Math.sin(a * 1.34 + b * 1.64) + 0.08 * Math.cos(a * 0.41 - b * 1.29);
        const arrival = t + 0.32 + (i * u + j * v) * 0.084 + ripple + fringe * (0.32 + 0.102 * fringe);
        if (data[offset] <= arrival) continue;
        data[offset] = arrival;
        data[offset + 2] = u;
        data[offset + 3] = v;
      }
  }

  update(now) {
    if (!this.#texture) return false;
    const time = now - this.#start;
    const fade = Math.max(0, Math.min(1, (time - this.#end - 0.81) / 0.94));
    if (fade >= 1) {
      this.dispose();
      return false;
    }
    this.#uniforms.uFl.value.set(time + 0.7, (fade * lift) / 2.6, (1 - fade) * 0.42, 0);
    return true;
  }

  dispose() {
    if (!this.#texture) return;
    const u = this.#uniforms;
    if (u.tFl.value === this.#texture) {
      u.tFl.value = this.#previous;
      u.uFl.value.copy(this.#state);
    }
    this.#texture.dispose();
    this.#texture = null;
  }
}
