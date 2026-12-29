import * as THREE from 'three';
import { SCREEN } from '../scenery/picture.js';

const fragment = /* glsl */ `
uniform highp sampler2D tDepth;
uniform sampler2D tFog;
uniform mat4 uPI, uCW;
uniform vec3 uEye;
uniform vec2 uCells;
uniform float uTime;
varying vec2 vUv;

float grain(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(grain(i), grain(i + vec2(1, 0)), f.x), mix(grain(i + vec2(0, 1)), grain(i + 1.0), f.x), f.y);
}

/** Slow banks of fog, 0 to 1. */
float puffs(vec2 p) {
  vec2 drift = uTime * vec2(0.11, -0.07);
  float wide = noise(p * 0.09 + drift);
  float fine = noise(p * 0.23 - drift * 1.7 + wide * 2.0);
  return wide * 0.55 + fine * 0.3 + noise(p * 0.61 + drift * 2.3 + fine) * 0.15;
}

void main() {
  float z = texture2D(tDepth, vUv).r;
  if (z >= 1.0) discard;
  vec4 q = uPI * vec4(vUv * 2.0 - 1.0, z * 2.0 - 1.0, 1.0);
  vec3 p = uEye + mat3(uCW) * (q.xyz / q.w);
  float n = puffs(p.xz);
  float hidden = texture2D(tFog, (p.xz + (n - 0.5) * 3.0) / 4.0 / uCells).r;
  float cover = smoothstep(0.2, 0.75, hidden);
  if (cover <= 0.0) discard;
  gl_FragColor = vec4(mix(vec3(0.003, 0.004, 0.006), vec3(0.021, 0.024, 0.03), smoothstep(0.25, 0.8, n)) * cover * 0.985, cover * 0.985);
}`;

/** The fog over the land the player has not explored: nothing in these cells can be seen. */
export class Fog {
  #cells;
  #texture;
  #pass;
  #scene = new THREE.Scene();
  #camera = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1);
  #isThere = false;

  /** @param {object} world @param {object} picture the passes of the scenery (stage.pic) */
  constructor(world, picture) {
    const [w, h] = world.play.map((cells) => cells + 2);
    this.#cells = new Uint8Array(w * h);
    this.#texture = new THREE.DataTexture(this.#cells, w, h, THREE.RedFormat);
    this.#texture.minFilter = this.#texture.magFilter = THREE.LinearFilter;
    this.#texture.unpackAlignment = 1;
    this.#pass = new THREE.ShaderMaterial({
      vertexShader: SCREEN,
      fragmentShader: fragment,
      uniforms: {
        tDepth: { value: picture.main.depthTexture },
        tFog: { value: this.#texture },
        uPI: picture.u.uPI,
        uCW: picture.u.uCW,
        uFilled: picture.u.uFilled,
        uEye: picture.u.uEye,
        uCells: { value: new THREE.Vector2(w, h) },
        uTime: { value: 0 },
      },
      depthTest: false,
      depthWrite: false,
      toneMapped: false,
      transparent: true,
      blending: THREE.CustomBlending,
      blendSrc: THREE.OneFactor,
      blendDst: THREE.OneMinusSrcAlphaFactor,
    });
    const quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), this.#pass);
    quad.frustumCulled = false;
    this.#scene.add(quad);
    this.size = [w, h];
  }

  /** @param {(x: number, y: number) => boolean} isFogged */
  show(isFogged) {
    const [w, h] = this.size;
    this.#isThere = false;
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const hidden = isFogged(x, y);
        this.#cells[y * w + x] = hidden ? 255 : 0;
        this.#isThere ||= hidden;
      }
    }
    this.#texture.needsUpdate = true;
  }

  draw(renderer, dt) {
    if (!this.#isThere) return;
    this.#pass.uniforms.uTime.value += dt;
    renderer.render(this.#scene, this.#camera);
  }

  dispose() {
    this.#texture.dispose();
    this.#pass.dispose();
    this.#scene.children[0].geometry.dispose();
  }
}
