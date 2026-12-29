import * as THREE from 'three';
import { pause } from './assets.js';

/** Render tree views into a reusable colour and normal atlas. */
export async function makeAtlas(renderer, { KIND, PART, shape, GROW }) {
  // ---- distant trees: each kind photographed from 8 sides and 4 heights, colour and direction of its surface
  const TILE = 160,
    atlas = new THREE.WebGLRenderTarget(TILE * 8, TILE * 4 * KIND.length, {
      count: 2,
      type: THREE.UnsignedByteType,
      minFilter: THREE.LinearMipmapLinearFilter,
      magFilter: THREE.LinearFilter,
      generateMipmaps: true,
      samples: 0,
    });
  atlas.textures[0].colorSpace = THREE.NoColorSpace;
  {
    const cam = new THREE.OrthographicCamera(-1, 1, 1, -1, 0.1, 100),
      sc = new THREE.Scene(),
      pm = new THREE.RawShaderMaterial({
        glslVersion: THREE.GLSL3,
        side: THREE.DoubleSide,
        uniforms: { t: { value: null }, grow: { value: 0 }, share: { value: 1 } },
        vertexShader:
          `
precision highp float;
in vec3 position;
in vec3 normal;
in vec2 uv;
in vec2 aux;
in vec4 aX;
uniform float grow, share;
uniform mat4 projectionMatrix, modelViewMatrix;
out vec2 u;
out vec3 n;
out float a;
void main() {
  u = uv;
  n = normal;
  a = aux.x;
` +
          PART('share') +
          `
gl_Position = projectionMatrix * modelViewMatrix * vec4(part, 1.0);
}
`,
        fragmentShader: `
precision highp float;
in vec2 u;
in vec3 n;
in float a;
uniform sampler2D t;
layout(location = 0) out vec4 o0;
layout(location = 1) out vec4 o1;
void main() {
  vec4 c = texture(t, u);
  if (c.a < .4) discard;
  float w = step(.925, u.x);
  vec3 k = c.rgb * mix(vec3(1.2125, 1.275, 1.025), vec3(1.0), w) * mix(.42, 1.0, a);
  o0 = vec4(sqrt(k), 1.0);
  o1 = vec4(normalize(n) * .5 + .5, a);
}
`,
      });
    const old = renderer.getRenderTarget(),
      ac = renderer.autoClear;
    const clear = renderer.getClearColor(new THREE.Color()),
      alpha = renderer.getClearAlpha();
    renderer.setClearColor(0x000000, 0);
    renderer.setRenderTarget(atlas);
    renderer.clear();
    for (const t of atlas.textures) t.generateMipmaps = false;
    renderer.autoClear = false;
    for (const [k, [name, H, tex]] of KIND.entries()) {
      const g = shape(name),
        m = new THREE.Mesh(g, pm);
      g.instanceCount = 1;
      const gg = new THREE.BufferGeometry();
      for (const a of ['position', 'normal', 'uv', 'aux', 'aX']) gg.setAttribute(a, g.getAttribute(a));
      gg.setIndex(g.getIndex());
      m.geometry = gg;
      m.frustumCulled = false;
      sc.add(m);
      pm.uniforms.t.value = tex;
      pm.uniforms.grow.value = GROW[k];
      pm.uniforms.share.value = 1;
      const h = H * (k > 2 ? 0.68 : 0.56);
      cam.left = cam.bottom = -h;
      cam.right = cam.top = h;
      cam.updateProjectionMatrix();
      for (let e = 0; e < 4; e++)
        for (let a = 0; a < 8; a++) {
          const el = (e * Math.PI) / 6,
            az = (a * Math.PI) / 4,
            d = new THREE.Vector3(Math.sin(az) * Math.cos(el), Math.sin(el), Math.cos(az) * Math.cos(el)),
            r = new THREE.Vector3(Math.cos(az), 0, -Math.sin(az)),
            u = new THREE.Vector3().crossVectors(d, r);
          cam.matrixAutoUpdate = false;
          cam.matrix.makeBasis(r, u, d).setPosition(
            d
              .clone()
              .multiplyScalar(40)
              .add(new THREE.Vector3(0, H / 2, 0)),
          );
          cam.matrixWorld.copy(cam.matrix);
          cam.matrixWorldInverse.copy(cam.matrix).invert();
          cam.matrixWorldAutoUpdate = false;
          atlas.viewport.set(a * TILE, (k * 4 + e) * TILE, TILE, TILE);
          renderer.setRenderTarget(atlas);
          if (k === KIND.length - 1 && a === 7 && e === 3) for (const t of atlas.textures) t.generateMipmaps = true;
          renderer.render(sc, cam);
        }
      sc.remove(m);
      gg.dispose();
      renderer.setRenderTarget(old);
      await pause();
    }
    pm.dispose();
    atlas.viewport.set(0, 0, TILE * 8, TILE * 4 * KIND.length);
    renderer.setRenderTarget(old);
    renderer.autoClear = ac;
    renderer.setClearColor(clear, alpha);
  }
  return atlas;
}
