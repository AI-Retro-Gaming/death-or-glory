import * as THREE from 'three';

/** The space before the eye in which something falls, metres; what leaves it on one side comes back on the other. */
const SPACE = [76, 44, 76];
const AHEAD = 34;
/** Direction of the wind, the same as for grass and trees. */
const WIND = [0.78, 0.62];

/**
 * What comes down: how many pieces, metres a second downwards and with the wind, length of the streak in seconds, width
 * in metres, how far it is blown about, how solid it looks, and how much of the light of the air it has.
 */
const KINDS = {
  rain: { count: 9000, down: 19, along: 2.6, streak: 0.036, width: 0.011, sway: 0, solid: 0.42, bright: 1.25 },
  snow: { count: 9000, down: 1.5, along: 0.9, streak: 0, width: 0.055, sway: 0.5, solid: 0.9, bright: 1.7 },
  ash: { count: 2600, down: 0.6, along: 0.5, streak: 0, width: 0.06, sway: 0.6, solid: 0.75, color: [0.5, 0.33, 0.21] },
  sand: { count: 6500, down: 0.5, along: 5.5, streak: 0.05, width: 0.013, sway: 0.25, solid: 0.3, bright: 1.15 },
};

const vertexShader = /* glsl */ `
attribute vec4 iSeed;
uniform vec3 uSpace, uMiddle, uSpeed;
uniform vec4 uLook; // seconds of a streak, width, sway, metres one point of the picture covers at one metre
uniform float uTime;
varying vec2 vAt;
varying float vShow, vDepth;
void main() {
  float own = .8 + .4 * iSeed.w;
  vec3 p = iSeed.xyz * uSpace + uSpeed * own * uTime;
  float t = uTime * (.7 + iSeed.w) + iSeed.x * 40.0;
  p += uLook.z * vec3(sin(t * 1.3), .4 * sin(t * 1.9), cos(t * 1.1 + iSeed.z * 9.0));
  p = mod(p - uMiddle, uSpace) - .5 * uSpace + uMiddle;
  vec4 head = viewMatrix * vec4(p, 1.0), tail = viewMatrix * vec4(p - uSpeed * own * uLook.x, 1.0);
  float away = max(-head.z, .1), thin = uLook.w * away, wide = max(uLook.y, thin * .75);
  vec2 along = head.xy / away - tail.xy / max(-tail.z, .1);
  along = length(along) > 1e-5 ? normalize(along) : vec2(0.0, 1.0);
  vec4 at = mix(tail, head, position.y);
  at.xy += vec2(along.y, - along.x) * (position.x - .5) * 2.0 * wide + along * (position.y - .5) * 2.0 * wide;
  gl_Position = projectionMatrix * at;
  vAt = position.xy * 2.0 - 1.0;
  vDepth = - at.z;
  // thinner than a point of the picture: paler instead; none right before the eye, none at the edge of the space
  vec3 edge = abs(p - uMiddle) / (.5 * uSpace);
  vShow = uLook.y / wide * smoothstep(1.5, 5.0, away) * smoothstep(1.0, .8, max(edge.x, max(edge.y, edge.z)));
}`;

const fragmentShader = /* glsl */ `
uniform sampler2D tDepth;
uniform mat4 uUnproject;
uniform vec2 uPixel;
uniform vec4 uColor;
uniform float uRound;
varying vec2 vAt;
varying float vShow, vDepth;
void main() {
  vec2 u = gl_FragCoord.xy * uPixel;
  vec4 land = uUnproject * vec4(u * 2.0 - 1.0, texture2D(tDepth, u).r * 2.0 - 1.0, 1.0);
  if (- land.z / land.w < vDepth) discard;
  float shape = mix(1.0 - abs(vAt.x), smoothstep(1.0, .3, length(vAt)), uRound);
  gl_FragColor = vec4(uColor.rgb, uColor.a * vShow * shape);
}`;

/** Rain, snow, ash or sand in the air. All of its movement happens on the graphics card. */
export class Falling {
  #mesh;
  #scene = new THREE.Scene();
  #uniforms;
  #kind = null;

  /** @param {object} parts { pic, uTime }: the picture whose depth it is hidden by, and the clock */
  constructor({ pic, uTime }) {
    const most = Math.max(...Object.values(KINDS).map(({ count }) => count)) * 1.6;
    const geometry = new THREE.InstancedBufferGeometry();
    geometry.setAttribute('position', new THREE.Float32BufferAttribute([0, 0, 0, 1, 0, 0, 1, 1, 0, 0, 1, 0], 3));
    geometry.setIndex([0, 1, 2, 0, 2, 3]);
    const seeds = Float32Array.from({ length: most * 4 }, () => Math.random());
    geometry.setAttribute('iSeed', new THREE.InstancedBufferAttribute(seeds, 4));
    this.#uniforms = {
      uTime,
      uSpace: { value: new THREE.Vector3(...SPACE) },
      uMiddle: { value: new THREE.Vector3() },
      uSpeed: { value: new THREE.Vector3() },
      uLook: { value: new THREE.Vector4() },
      uColor: { value: new THREE.Vector4() },
      uRound: { value: 0 },
      uPixel: pic.u.uPx,
      tDepth: { value: pic.main.depthTexture },
      uUnproject: pic.u.uPI,
    };
    const material = new THREE.ShaderMaterial({
      ...{ vertexShader, fragmentShader, uniforms: this.#uniforms, side: THREE.DoubleSide },
      ...{ transparent: true, depthTest: false, depthWrite: false },
    });
    this.#mesh = new THREE.Mesh(geometry, material);
    this.#mesh.frustumCulled = false;
    this.#scene.add(this.#mesh);
  }

  /** @param {object} light what daylight.js found */
  set({ falls, falling, wind, air }) {
    this.#kind = KINDS[falls] ?? null;
    if (!this.#kind) return;
    const { count, down, along, streak, width, sway, solid, bright, color } = this.#kind;
    const { uSpeed, uLook, uColor, uRound } = this.#uniforms;
    uSpeed.value.set(WIND[0] * along * wind, -down, WIND[1] * along * wind);
    uLook.value.set(streak, width, sway, 0);
    const own = color ?? air.cool.map((c, i) => ((c + air.warm[i]) / 2) * bright);
    uColor.value.set(...own, solid);
    uRound.value = streak ? 0 : 1;
    this.#mesh.geometry.instanceCount = Math.round(count * falling);
  }

  /** Into the picture that is being made, over the land. */
  draw(renderer, camera, { h }) {
    if (!this.#kind) return;
    const { uMiddle, uLook } = this.#uniforms;
    camera.getWorldDirection(uMiddle.value).multiplyScalar(AHEAD).add(camera.position);
    uLook.value.w = 2 / (camera.projectionMatrix.elements[5] * h);
    renderer.render(this.#scene, camera);
  }

  dispose() {
    this.#mesh.geometry.dispose();
    this.#mesh.material.dispose();
  }
}
