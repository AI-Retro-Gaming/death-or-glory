import * as THREE from 'three';

const stride = 20;
const attributes = ['aStart', 'aMotion', 'aStyle', 'aTint', 'aMore'];

export const vertex = `
uniform float clock;
attribute vec4 aStart, aMotion, aStyle, aTint, aMore;
bool expired(float age) {
  if (age >= 0.0 && age < aMotion.w) return false;
  gl_Position = vec4(2, 2, 2, 1);
  return true;
}
`;

export const depth = `
uniform highp sampler2D terrain;
uniform mat4 uPI;
uniform vec2 pixel;
vec3 surface() {
  vec2 uv = gl_FragCoord.xy * pixel;
  vec4 q = uPI * vec4(vec3(uv, texture2D(terrain, uv).r) * 2.0 - 1.0, 1);
  return q.xyz / q.w;
}
`;

export const noise = `
float hash(vec2 p) {
  vec3 q = fract(p.xyx * vec3(.1031, .1030, .0973));
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}
uniform sampler2D turbulence;
float fbm(vec2 p) {
  return texture2D(turbulence, p / 16.0).r;
}
`;

// One append-only ring per material. Motion, fades and future births run on the card.
export class Batch {
  #buffer;
  #next = 0;
  #pruneAt = 0;
  #first = Infinity;
  #last = 0;
  #dirty = Infinity;
  #end = 0;

  constructor(uniforms, shape, capacity, order, vs, fs, options = {}) {
    const geometry = new THREE.InstancedBufferGeometry();
    geometry.index = shape.index;
    geometry.attributes = shape.attributes;
    this.data = new Float32Array(capacity * stride);
    const buffer = (this.#buffer = new THREE.InstancedInterleavedBuffer(this.data, stride));
    buffer.setUsage(THREE.DynamicDrawUsage);
    attributes.forEach((key, i) => geometry.setAttribute(key, new THREE.InterleavedBufferAttribute(buffer, 4, i * 4)));
    const material = new THREE.ShaderMaterial({
      uniforms,
      vertexShader: vertex + vs,
      fragmentShader: depth + fs,
      depthTest: false,
      depthWrite: false,
      transparent: true,
      toneMapped: false,
      blending: THREE.CustomBlending,
      blendSrc: THREE.OneFactor,
      blendDst: THREE.OneMinusSrcAlphaFactor,
      blendSrcAlpha: THREE.ZeroFactor,
      blendDstAlpha: THREE.OneFactor,
      ...options,
    });
    this.mesh = new THREE.Mesh(geometry, material);
    this.mesh.frustumCulled = false;
    this.mesh.renderOrder = order;
    geometry.instanceCount = 1;
  }

  push(
    x,
    y,
    z,
    start,
    dx,
    dy,
    dz,
    life,
    r,
    end,
    slow,
    pull,
    color,
    type,
    alpha = 1,
    own = 1,
    turn = 0,
    seed = Math.random(),
  ) {
    const i = this.#next;
    const d = this.data;
    d[i] = x;
    d[i + 1] = y;
    d[i + 2] = z;
    d[i + 3] = start;
    d[i + 4] = dx;
    d[i + 5] = dy;
    d[i + 6] = dz;
    d[i + 7] = life;
    d[i + 8] = r;
    d[i + 9] = end;
    d[i + 10] = slow;
    d[i + 11] = pull;
    d[i + 12] = color[0];
    d[i + 13] = color[1];
    d[i + 14] = color[2];
    d[i + 15] = type;
    d[i + 16] = alpha;
    d[i + 17] = own;
    d[i + 18] = turn;
    d[i + 19] = seed;
    this.#dirty = Math.min(this.#dirty, i);
    this.#end = Math.max(this.#end, i + stride);
    this.#first = Math.min(this.#first, start);
    this.#last = Math.max(this.#last, start + life);
    this.#next = (i + stride) % d.length;
    this.mesh.geometry.instanceCount = Math.max(this.mesh.geometry.instanceCount, i / stride + 1);
  }

  // A permanent aura must not keep an entire battle's expired vertices in the draw list.
  #compact(t) {
    const d = this.data,
      geometry = this.mesh.geometry;
    const limit = geometry.instanceCount * stride;
    let out = 0;
    for (let i = 0; i < limit; i += stride) {
      if (d[i + 3] + d[i + 7] <= t) continue;
      if (i !== out) d.copyWithin(out, i, i + stride);
      out += stride;
    }
    if (out === limit) return;
    this.#dirty = 0;
    this.#end = out;
    this.#next = out;
    geometry.instanceCount = out / stride;
  }

  prepare(t) {
    if (t >= this.#last) {
      if (this.mesh.geometry.instanceCount) this.clear();
      return false;
    }
    if (this.#end && t >= this.#pruneAt && this.mesh.geometry.instanceCount >= 256) {
      this.#compact(t);
      this.#pruneAt = t + 1;
    }
    const show = (this.mesh.visible = t >= this.#first);
    if (show && this.#end) {
      this.#buffer.addUpdateRange(this.#dirty, this.#end - this.#dirty);
      this.#buffer.needsUpdate = true;
      this.#dirty = Infinity;
      this.#end = 0;
    }
    return show;
  }

  clear() {
    this.#pruneAt = this.#next = this.#end = this.#last = this.mesh.geometry.instanceCount = 0;
    this.#dirty = this.#first = Infinity;
    this.mesh.visible = false;
  }

  dispose() {
    this.mesh.geometry.dispose();
    this.mesh.material.dispose();
  }
}
