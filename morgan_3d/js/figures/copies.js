import * as THREE from 'three';

/** Many copies of one shape in one drawing order. What is drawn is chosen anew for every picture. */
export class Copies {
  #count = 0;
  #room = 0;
  #widths;
  #geometry;

  /**
   * @param {THREE.BufferGeometry} geometry
   * @param {THREE.Material} material
   * @param {object} options
   * @param {Record<string, number>} options.widths numbers per copy, by attribute
   * @param {number[]} [options.layers] further layers, like the one of the mirror in the water
   */
  constructor(geometry, material, { widths, room = 8, layers = [] }) {
    this.#widths = widths;
    const own = (this.#geometry = new THREE.InstancedBufferGeometry());
    for (const name in geometry.attributes) own.setAttribute(name, geometry.attributes[name]);
    own.setIndex(geometry.index);
    own.boundingSphere = new THREE.Sphere(new THREE.Vector3(), 1e6);
    this.#grow(room);
    const mesh = (this.mesh = new THREE.Mesh(own, material));
    mesh.receiveShadow = true;
    layers.forEach((layer) => mesh.layers.enable(layer));
    mesh.matrixAutoUpdate = false;
    // the copies are chosen by hand: nothing to test
    mesh.intersectsFrustum = () => this.#count > 0;
  }

  clear() {
    this.#count = 0;
  }

  /** One more copy: `values` holds four numbers for every attribute, in their order. */
  put(values) {
    if (this.#count === this.#room) this.#grow(this.#room * 2);
    let from = 0;
    for (const name in this.#widths) {
      const width = this.#widths[name];
      const { array } = this.#geometry.attributes[name];
      for (let i = 0; i < width; i++) array[this.#count * width + i] = values[from + i];
      from += width;
    }
    this.#count++;
  }

  /** The choice is made. */
  done() {
    this.#geometry.instanceCount = this.#count;
    if (!this.#count) return;
    for (const name in this.#widths) {
      const attribute = this.#geometry.attributes[name];
      attribute.clearUpdateRanges();
      attribute.addUpdateRange(0, this.#count * this.#widths[name]);
      attribute.needsUpdate = true;
    }
  }

  dispose() {
    this.mesh.removeFromParent();
    this.#geometry.dispose();
  }

  #grow(room) {
    for (const name in this.#widths) {
      const width = this.#widths[name];
      const array = new Float32Array(room * width);
      const old = this.#geometry.attributes[name];
      if (old) array.set(old.array);
      const attribute = new THREE.InstancedBufferAttribute(array, width);
      attribute.setUsage(THREE.DynamicDrawUsage);
      this.#geometry.setAttribute(name, attribute);
    }
    this.#room = room;
    this.#geometry._maxInstanceCount = undefined;
  }
}

/** What an eye and its mirror picture below the water can see. */
export class Sight {
  #direct = new THREE.Frustum();
  #mirrored = new THREE.Frustum();
  #matrix = new THREE.Matrix4();
  #flip = new THREE.Matrix4();
  #sphere = new THREE.Sphere();

  set(camera, waterLevel) {
    this.#matrix.multiplyMatrices(camera.projectionMatrix, camera.matrixWorldInverse);
    this.#direct.setFromProjectionMatrix(this.#matrix);
    this.#matrix.multiply(this.#flip.makeScale(1, -1, 1).setPosition(0, 2 * waterLevel, 0));
    this.#mirrored.setFromProjectionMatrix(this.#matrix);
  }

  has(x, y, z, radius) {
    this.#sphere.center.set(x, y, z);
    this.#sphere.radius = radius;
    return this.#direct.intersectsSphere(this.#sphere) || this.#mirrored.intersectsSphere(this.#sphere);
  }
}
