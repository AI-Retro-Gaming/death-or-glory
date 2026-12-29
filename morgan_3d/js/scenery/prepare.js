import * as THREE from 'three';
import { pause } from './assets.js';

// Three compiles surface materials on request. The sun uses a separate set of depth shaders.
function casters(scene) {
  const group = new THREE.Group();
  const seen = new Set();
  scene.traverse((o) => {
    if (!o.castShadow || !o.isMesh || !o.customDepthMaterial || seen.has(o.customDepthMaterial)) return;
    const m = o.customDepthMaterial;
    seen.add(m);
    const face = o.material.side;
    m.side = o.material.shadowSide ?? [THREE.BackSide, THREE.FrontSide, THREE.DoubleSide][face];
    m.map = o.material.map;
    m.alphaTest = o.material.alphaToCoverage ? 0.5 : o.material.alphaTest;
    const shadow = o.isInstancedMesh ? new THREE.InstancedMesh(o.geometry, m, 0) : new THREE.Mesh(o.geometry, m);
    group.add(shadow);
  });
  return group;
}

/** Things to compile, without taking them from where they are. */
const gather = (things) => Object.assign(new THREE.Group(), { children: things });

/** `scene`: whose lights shine on them, if not their own. */
async function compile(renderer, things, scene = null) {
  const camera = new THREE.PerspectiveCamera();
  camera.layers.enableAll();
  if (renderer.extensions.has('KHR_parallel_shader_compile')) await renderer.compileAsync(things, camera, scene);
  else renderer.compile(things, camera, scene);
}

/** Pictures that come from outside; what the renderer draws itself is on the card anyway. */
const isPicture = (value) =>
  value?.isTexture && value.image && value.version > 0 && !value.isRenderTargetTexture && !value.isDepthTexture;

/**
 * Brings to the card what these things are drawn with: their programs, compiled already, and their pictures, one at a
 * time with a pause after each. Whatever is seen for the first time without that stops the picture for a tenth of a
 * second or more.
 */
export async function furnish(renderer, things, rest = pause) {
  const materials = new Set();
  things.traverse(({ material }) => material && [material].flat().forEach((one) => materials.add(one)));
  const pictures = new Set();
  for (const material of materials) {
    const { programs, uniforms = {} } = renderer.properties.get(material);
    for (const program of programs?.values() ?? []) {
      program.getUniforms();
      program.getAttributes();
    }
    const values = Object.values(uniforms).map(({ value }) => value);
    [...Object.values(material), ...values].flat().filter(isPicture).forEach((picture) => pictures.add(picture)); // prettier-ignore
  }
  for (const picture of pictures) {
    if (renderer.properties.get(picture).__version === picture.version) continue;
    renderer.initTexture(picture);
    await rest();
  }
}

/** While nothing but the curtain is seen: screen buffers, shadows and everything the land is drawn with. */
export async function prepare({ renderer, scene, pic }) {
  const depth = casters(scene);
  const target = renderer.getRenderTarget();
  try {
    renderer.initRenderTarget(pic.main);
    await pause();
    for (const t of [pic.comp, pic.refl, pic.ldr, pic.edge, pic.ao, pic.ao2, ...pic.bl]) renderer.initRenderTarget(t);
    await pause();
    renderer.setRenderTarget(pic.main);
    await Promise.all([compile(renderer, depth, scene), compile(renderer, scene)]);
  } finally {
    renderer.setRenderTarget(target);
  }
  await furnish(renderer, depth);
  await furnish(renderer, scene);
}

/** Between two pictures while the player looks on. */
const NEXT_PICTURE = 17;
const later = () => new Promise((resolve) => setTimeout(resolve, NEXT_PICTURE));

/**
 * Somebody who is going to be seen while the player looks on.
 * @param {object} stage
 * @param {THREE.Object3D[]} shapes what is drawn of him into the picture
 * @param {THREE.Object3D[]} shades and into the shadow maps
 */
export async function receive({ renderer, scene, pic }, shapes, shades) {
  const [seen, cast] = [gather(shapes), gather(shades)];
  const target = renderer.getRenderTarget();
  renderer.setRenderTarget(pic.main);
  const ready = [compile(renderer, seen, scene), compile(renderer, cast)];
  renderer.setRenderTarget(target);
  await Promise.all(ready);
  await furnish(renderer, seen, later);
  await furnish(renderer, cast, later);
}
