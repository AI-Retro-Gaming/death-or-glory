import * as THREE from 'three';

/** Layer of the lights alone: an eye that sees only this layer sees no thing, but the shadow maps are filled for it. */
export const LIGHTS = 3;

/** Whether a map is not used at the moment (sun.js): the finest one holds the whole picture. */
export const rests = ({ shadow }) => !shadow.radius;

/**
 * Fills the shadow maps of the sun. The land is drawn into a map when the sun asks for it, every few pictures, and kept.
 * Who moves is laid over the land for every picture: a figure in the shadow of its last step would flicker.
 */
export class Shadows {
  /** Who moves, for each map: scenes with the shapes that throw the shadow. */
  movers;
  #lights;
  #lands;
  #isLaid;
  #blind = new THREE.Camera();

  /** @param {THREE.DirectionalLight[]} lights */
  constructor(lights) {
    this.#lights = lights;
    this.movers = lights.map(() => new THREE.Scene());
    this.#lands = lights.map(() => null);
    this.#isLaid = lights.map(() => false);
    this.#blind.layers.set(LIGHTS);
    for (const { shadow } of lights) shadow.camera.layers.enable(LIGHTS);
  }

  /** Before a picture of the scene, when the maps have their places. */
  draw(renderer, scene) {
    const { autoClear } = renderer;
    renderer.autoClear = false;
    const fresh = this.#lights.map(({ shadow }) => shadow.needsUpdate);
    if (fresh.includes(true)) this.#drawLand(renderer, scene);
    this.#lights.forEach((light, i) => {
      const { map, camera } = light.shadow;
      if (rests(light) || !map) return;
      const movers = this.movers[i];
      const isEmpty = !movers.visible || !movers.children.some((mesh) => mesh.geometry.instanceCount > 0);
      if (fresh[i]) this.#keep(renderer, i, map);
      else if (this.#isLaid[i]) renderer.copyTextureToTexture(this.#lands[i].depthTexture, map.depthTexture);
      this.#isLaid[i] = !isEmpty;
      if (isEmpty) return;
      renderer.setRenderTarget(map);
      renderer.render(movers, camera);
    });
    renderer.autoClear = autoClear;
  }

  dispose() {
    this.#lands.forEach((land) => land?.dispose());
  }

  #drawLand(renderer, scene) {
    renderer.setRenderTarget(null);
    renderer.shadowMap.needsUpdate = true;
    renderer.render(scene, this.#blind);
  }

  #keep(renderer, i, map) {
    const { width, height } = map;
    if (this.#lands[i]?.width !== width) {
      this.#lands[i]?.dispose();
      const { type, format } = map.depthTexture;
      const depthTexture = new THREE.DepthTexture(width, height, type);
      depthTexture.format = format;
      // only the depth counts: the colours that belong to every target are kept as small as can be
      this.#lands[i] = new THREE.WebGLRenderTarget(width, height, { format: THREE.RedFormat, depthTexture });
      renderer.initRenderTarget(this.#lands[i]);
    }
    renderer.copyTextureToTexture(map.depthTexture, this.#lands[i].depthTexture);
  }
}
