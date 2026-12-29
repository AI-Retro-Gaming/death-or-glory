import * as THREE from 'three';

/** What the sky is drawn with: the photograph, and colours that daylight.js finds for time and weather. */
export function skyUniforms(uSunDir) {
  const color = () => ({ value: new THREE.Vector3() });
  return {
    uSky: { value: null },
    uSunDir,
    uZenith: color(),
    uHorizon: color(),
    uGlow: color(),
    uClouds: color(),
    uDeck: color(),
    /** Haze away from the sun and towards it. */
    uCool: color(),
    uWarm: color(),
    /** Colour of dust in the air and its share of the haze. */
    uDust: { value: new THREE.Vector4() },
    /** Shares of the photograph, of closed clouds, of the stars and of the sun itself. */
    uShare: { value: new THREE.Vector4(1, 0, 0, 1) },
    /** How far the photograph is turned, and the angle between the moons; 0 = there are none. */
    uTurn: { value: new THREE.Vector2() },
    /** Haze: thickness per metre, metres until it begins, how fast it thins out upwards. */
    uAir: { value: new THREE.Vector3(0.00125, 45, 0.0045) },
  };
}

export const SKY = /* glsl */ `
uniform sampler2D uSky;
uniform vec3 uSunDir, uZenith, uHorizon, uGlow, uClouds, uDeck, uCool, uWarm, uAir;
uniform vec4 uShare, uDust;
uniform vec2 uTurn;
const vec3 BRIGHT = vec3(.2126, .7152, .0722);
vec3 skyPhoto(vec3 d, float turn) {
  float y = max(d.y, .004);
  vec2 u = vec2(.5 + (atan(d.x, - d.z) - turn) / 6.2831853, acos(clamp(y, - 1.0, 1.0)) / 3.14159265 * 1024.0 / 543.0);
  vec3 c = textureGrad(uSky, u, vec2(.0006, 0), vec2(0, .0006)).rgb;
  return c * c * 4.0;
}
float cloudy(vec3 d, vec3 photo) {
  float most = max(photo.r, max(photo.g, photo.b)), least = min(photo.r, min(photo.g, photo.b));
  return smoothstep(.62, .22, 1.0 - least / max(most, 1e-4)) * smoothstep(.015, .13, d.y);
}
/** Air and clouds in the colours of the hour, the clouds shaped like the photographed ones. */
vec3 skyPaint(vec3 d, vec3 photo) {
  float y = max(d.y, 0.0), near = max(dot(d, uSunDir), 0.0);
  float under = max(dot(normalize(vec3(d.x, 0.0, d.z) + 1e-5), normalize(vec3(uSunDir.x, 0.0, uSunDir.z))), 0.0);
  float low = exp(- y * 7.0) * pow(under, 3.0);
  vec3 air = mix(uZenith, uHorizon, exp(- y * 4.2)) + uGlow * (pow(near, 6.0) * .22 + low * .5);
  float l = min(dot(photo, BRIGHT) * 1.3, 1.2);
  vec3 cloud = uClouds * (.28 + .9 * l) + uGlow * (pow(near, 4.0) * .4 + low * .3) * (.3 + l);
  return mix(air, cloud, cloudy(d, photo) * .92);
}
vec3 skyOf(vec3 d) {
  vec3 photo = skyPhoto(d, uTurn.x), c = photo;
  if (uShare.x < 1.0) {
    vec3 other = skyPhoto(d, uTurn.x + 2.3); // its own sun stands behind the viewer then
    c = mix(skyPaint(d, other), photo, uShare.x);
  }
  if (uShare.y > 0.0) {
    float l = dot(skyPhoto(d, uTurn.x + 1.1), BRIGHT) + dot(skyPhoto(d, uTurn.x - 1.9), BRIGHT);
    c = mix(c, uDeck * (.72 + .42 * min(l, 1.6)) * (1.0 + .3 * exp(- max(d.y, 0.0) * 6.0)), uShare.y);
  }
  return c;
}
vec3 haze(vec3 d) {
  float s = max(dot(normalize(vec3(d.x, 0.0, d.z)), normalize(vec3(uSunDir.x, 0.0, uSunDir.z))), 0.0);
  return mix(uCool, uWarm, .08 + .45 * pow(s, 5.0)) * (.58 + .20 * pow(s, 9.0));
}
/** What thick air looks like in a direction, on the land and in the sky. */
vec3 airOf(vec3 d) {
  return mix(haze(d), uDust.rgb, uDust.a) * vec3(.92, .98, 1.08) * .92;
}
`;

/** Stars, the sun and the three moons. */
const LIGHTS = /* glsl */ `
float hash(vec3 p) {
  p = fract(p * vec3(.1031, .1030, .0973));
  p += dot(p, p.yxz + 33.33);
  return fract((p.x + p.y) * p.z);
}
vec3 stars(vec3 d) {
  vec3 q = d * 150.0, cell = floor(q);
  float h = hash(cell);
  float size = smoothstep(.36, .05, length(fract(q) - .5));
  return mix(vec3(.75, .85, 1.1), vec3(1.1, .95, .8), fract(h * 91.0)) * size * smoothstep(.985, 1.0, h) * 1.6;
}
vec4 moon(vec3 d, vec3 at, float radius) {
  vec3 right = normalize(cross(at, vec3(0, 1, 0))), up = cross(right, at);
  vec2 q = vec2(dot(d, right), dot(d, up)) / radius;
  float r = dot(q, q);
  if (r > 1.0 || dot(d, at) < 0.0) return vec4(0.0);
  vec3 n = vec3(q, sqrt(1.0 - r));
  float spots = .82 + .18 * sin(n.x * 7.0 + sin(n.y * 9.0) * 1.7) * sin(n.y * 6.0 + n.x * 3.0);
  float lit = smoothstep(- .15, .75, dot(n, normalize(vec3(- .55, .25, .75))));
  return vec4(vec3(.86, .92, 1.0) * spots * (.05 + 1.5 * lit), smoothstep(1.0, .93, r));
}
void lights(inout vec3 c, vec3 d) {
  float open = 1.0 - uShare.y;
  if (uShare.z > .0) c += stars(d) * uShare.z * smoothstep(.02, .3, d.y) * (1.0 - cloudy(d, skyPhoto(d, uTurn.x + 2.3)));
  if (uTurn.y > 0.0) {
    vec3 side = normalize(cross(uSunDir, vec3(0, 1, 0))), up = cross(side, uSunDir);
    float a = tan(uTurn.y);
    vec4 m = moon(d, uSunDir, .042);
    vec4 b = moon(d, normalize(uSunDir + a * (.95 * side - .3 * up)), .028);
    vec4 e = moon(d, normalize(uSunDir + a * (- .55 * side + .62 * up)), .019);
    c = mix(mix(mix(c, m.rgb, m.a * open), b.rgb, b.a * open), e.rgb, e.a * open);
    c += uGlow * pow(max(dot(d, uSunDir), 0.0), 60.0) * open;
  }
  float s = max(dot(d, uSunDir), 0.0);
  c += uGlow * uShare.w * (smoothstep(.99994, .99998, s) * 40.0 + pow(s, 900.0) * 1.6 + pow(s, 60.0) * .22);
}
`;

/** Draw a sky panorama behind the terrain. */
export function makeSky(scene, tex, uniforms) {
  tex.wrapS = THREE.RepeatWrapping;
  tex.wrapT = THREE.ClampToEdgeWrapping;
  tex.flipY = false;
  tex.generateMipmaps = false;
  tex.minFilter = THREE.LinearFilter;
  tex.colorSpace = THREE.NoColorSpace;
  tex.needsUpdate = true;
  uniforms.uSky.value = tex;
  const m = new THREE.Mesh(
    new THREE.PlaneGeometry(2, 2),
    new THREE.ShaderMaterial({
      depthWrite: false,
      depthTest: true,
      depthFunc: THREE.LessEqualDepth,
      uniforms,
      vertexShader: `
varying vec3 vD;
void main() {
  vec4 p = vec4(position.xy, 1.0, 1.0);
  vec3 v = vec3((p.x + projectionMatrix[2][0]) / projectionMatrix[0][0], (p.y + projectionMatrix[2][1])
    / projectionMatrix[1][1], -1.0);
  vD = mat3(inverse(viewMatrix)) * v;
  gl_Position = p;
}
`,
      fragmentShader:
        SKY +
        LIGHTS +
        `
varying vec3 vD;
void main() {
  vec3 d = normalize(vD);
  vec3 c = skyOf(d);
  c = mix(vec3(dot(c, BRIGHT)), c, 1.02) * vec3(.99, 1.0, 1.03);
  c = mix(haze(d), c, smoothstep(-.005, .11, d.y));
  c = mix(c, uDust.rgb, uDust.a * (.93 - .52 * max(0., d.y)));
  // thick haze hides the sky as well, most of all where it is low
  c = mix(airOf(d), c, exp(- max(uAir.x - .0013, 0.0) * 60.0 / (max(d.y, 0.0) + .05)));
  lights(c, d);
  gl_FragColor = vec4(c, 1.0);
}
`,
    }),
  );
  m.frustumCulled = false;
  m.renderOrder = 999;
  scene.add(m);
  return m;
}

const WIDE = 512;
const HIGH = 256;

/** The light that comes from the sky and back from the land, prepared for matt and shining surfaces. */
export class SkyLight {
  #renderer;
  #generator;
  #around = new THREE.WebGLRenderTarget(WIDE, HIGH, { type: THREE.HalfFloatType, depthBuffer: false });
  #result = null;
  #camera = new THREE.Camera();
  #quad;

  /** @param {object} sky the uniforms of the sky */
  constructor(renderer, sky) {
    this.#renderer = renderer;
    this.#generator = new THREE.PMREMGenerator(renderer);
    this.#around.texture.mapping = THREE.EquirectangularReflectionMapping;
    const material = new THREE.ShaderMaterial({
      depthTest: false,
      depthWrite: false,
      uniforms: { ...sky, uGround: { value: new THREE.Vector3() }, uRim: { value: 1 } },
      vertexShader: `
varying vec2 vUv;
void main() {
  vUv = uv;
  gl_Position = vec4(position.xy, 0.0, 1.0);
}
`,
      fragmentShader:
        SKY +
        `
uniform vec3 uGround;
uniform float uRim;
varying vec2 vUv;
void main() {
  float y = sin((vUv.y - .5) * 3.14159265), a = (vUv.x - .5) * 6.2831853, r = sqrt(1.0 - y * y);
  vec3 d = vec3(cos(a) * r, y, sin(a) * r), c;
  if (y < - .01) c = mix(vec3(uRim), uGround, min(1.0, - y * 5.0));
  else {
    c = min(skyOf(d), vec3(8.0));
    c = mix(vec3(dot(c, BRIGHT)), c, .7);
  }
  gl_FragColor = vec4(c, 1.0);
}
`,
    });
    this.#quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), material);
    this.#quad.frustumCulled = false;
  }

  /**
   * @param {number[]} ground colour of the land
   * @param {number} rim brightness of the horizon
   * @returns {THREE.Texture} always the same one, filled anew
   */
  fill(ground, rim) {
    const { uGround, uRim } = this.#quad.material.uniforms;
    uGround.value.fromArray(ground);
    uRim.value = rim;
    const target = this.#renderer.getRenderTarget();
    this.#renderer.setRenderTarget(this.#around);
    this.#renderer.render(this.#quad, this.#camera);
    this.#renderer.setRenderTarget(target);
    this.#result = this.#generator.fromEquirectangular(this.#around.texture, this.#result);
    return this.#result.texture;
  }

  dispose() {
    this.#generator.dispose();
    this.#around.dispose();
    this.#result?.dispose();
    this.#quad.geometry.dispose();
    this.#quad.material.dispose();
  }
}
