import * as THREE from 'three';
const bitmap = async (u) =>
  createImageBitmap(await (await fetch(u)).blob(), {
    premultiplyAlpha: 'none',
    colorSpaceConversion: 'none',
  });
/** Decode a local texture without automatic colour conversion. */
export const picture = async (u, o = {}) => {
  const t = new THREE.Texture(await bitmap(u));
  t.flipY = false;
  t.wrapS = t.wrapT = o.repeat ? THREE.RepeatWrapping : THREE.ClampToEdgeWrapping;
  t.colorSpace = o.color ? THREE.SRGBColorSpace : THREE.NoColorSpace;
  t.generateMipmaps = o.mip !== false;
  t.minFilter = o.mip === false ? THREE.LinearFilter : THREE.LinearMipmapLinearFilter;
  t.magFilter = THREE.LinearFilter;
  t.anisotropy = o.aniso || 1;
  t.needsUpdate = true;
  return t;
};

export const pause = () => new Promise((resolve) => setTimeout(resolve, 0));

/** Dispose map geometry and materials once, preserving shared textures. */
export function release(group) {
  group.removeFromParent();
  const all = new Set();
  group.traverse((o) => {
    if (o.isInstancedMesh) o.dispose();
    if (o.geometry) all.add(o.geometry);
    if (o.material) all.add(o.material);
    if (o.customDepthMaterial) all.add(o.customDepthMaterial);
  });
  for (const resource of all) resource.dispose();
  group.clear();
}

/** Release both the bitmap and the uploaded texture. */
export function freeTexture(t) {
  t.image?.close?.();
  t.dispose();
}
