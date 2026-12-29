import * as THREE from 'three';
import { hash } from '../world/math.js';
import { VIS } from './gl.js';
import { SHOW, FADE } from './lod.js';
import { specimen } from './botany.js';

function material(kind, shared) {
  const m = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.76, side: THREE.DoubleSide });
  m.shadowSide = THREE.DoubleSide;
  m.customProgramCacheKey = () => kind;
  m.onBeforeCompile = (s) => {
    Object.assign(s.uniforms, shared);
    const fade =
      kind === 'palm'
        ? '1.-smoothstep(70.,110.,dist)'
        : kind === 'palmFar'
          ? '-smoothstep(70.,110.,dist)'
          : kind === 'palmRim'
            ? '1.'
            : '1.-smoothstep(86.,157.,dist)';
    const vary = 'varying vec3 vStem; varying float vShow;\n';
    s.vertexShader =
      vary +
      `uniform vec3 uEye;
      uniform float uTime,uZoom;
    ` +
      s.vertexShader.replace(
        '#include <begin_vertex>',
        `
vStem=instanceMatrix[3].xyz;
float dist=distance(vStem,uEye)*uZoom;
vShow=${fade};
vec3 transformed=position;
float phase=uTime*1.9+vStem.x+vStem.z*.67;
float wind=sin(phase)+.4*sin(phase*2.17+position.z);
transformed.x+=wind*position.y*.012;
if(vShow==0.) transformed=vec3(0.);
`,
      );
    s.fragmentShader =
      vary +
      VIS +
      SHOW +
      '\n' +
      s.fragmentShader
        .replace(
          '#include <color_fragment>',
          `
#include <color_fragment>
gVis=mix(landVis(vStem.xz),vec3(1.),.31);
`,
        )
        .replace(...FADE);
  };
  return m;
}

function batch(kind, items, geometry, surface) {
  const mesh = new THREE.InstancedMesh(geometry, surface, items.length);
  const pose = new THREE.Object3D();
  items.forEach(([x, y, z, yaw, s], i) => {
    pose.position.set(x, y, z);
    pose.rotation.set(0, yaw, 0);
    pose.scale.setScalar(s);
    pose.updateMatrix();
    mesh.setMatrixAt(i, pose.matrix);
    mesh.setColorAt(i, new THREE.Color().setScalar(0.78 + 0.44 * hash(i, i, 43)));
  });
  mesh.castShadow = kind !== 'straw' && kind !== 'palmFar' && kind !== 'reed';
  mesh.receiveShadow = true;
  if (kind !== 'straw') mesh.layers.enable(1);
  return mesh;
}

/** Plant at the generator's sockets and scatter sparse edge vegetation by soil. */
export function scrub(w, land, shared) {
  const group = new THREE.Group();
  const batches = new Map();
  function add(kind, x, z, yaw, s) {
    if (!batches.has(kind)) batches.set(kind, []);
    batches.get(kind).push([x, land.floor(x, z) - 0.04, z, yaw, s]);
  }
  for (const t of w.trees) {
    if (t.kind !== 'palm') continue;
    if (t.near) add('palm', t.x, t.z, t.yaw, t.height / 7);
    add(t.near ? 'palmFar' : 'palmRim', t.x, t.z, t.yaw, t.height / 7);
  }
  for (const { id, x, z, cell } of w.things) {
    if (id === 'cactus' || id === 'bush' || id === 'fire') {
      add(id === 'fire' ? 'char' : id, x, z, cell * 2.4, 0.85 + 0.36 * hash(cell, 0, w.seed));
    }
  }
  for (let i = 0; i < w.cells.length; i++) {
    const c = w.cells[i];
    if (c.paved || c.wet || (c.thing && !c.relief) || c.ground === 'nothing') continue;
    const x0 = ((i % w.w) + 1) * 4,
      z0 = (Math.floor(i / w.w) + 1) * 4;
    const rand = (j) => hash(i, j, w.seed);
    for (let j = 0; j < 6; j++) {
      const x = x0 + rand(j) * 4,
        z = z0 + rand(j + 8) * 4,
        a = rand(j + 16) * 6.28,
        s = 0.6 + 0.64 * rand(j + 24);
      const d = land.water(x, z);
      if (w.kind !== 'coast' && (c.ground === 'swamp' || (d > 0.06 && d < 0.63))) add('reed', x, z, a, s);
      else if (c.ground === 'sand' || c.ground === 'dry earth') {
        if (rand(j + 32) < 0.087 && d > 1.8) add(j === 0 ? 'thorn' : 'straw', x, z, a, s);
      }
    }
  }
  for (const [kind, items] of batches) {
    const geometry = specimen(kind === 'palmRim' ? 'palmFar' : kind);
    const surface = material(kind, shared);
    const blocks = new Map();
    const side = kind === 'palm' ? 26 : 82;
    for (const item of items) {
      const key = Math.floor(item[0] / side) + ',' + Math.floor(item[2] / side);
      if (!blocks.has(key)) blocks.set(key, []);
      blocks.get(key).push(item);
    }
    for (const block of blocks.values()) group.add(batch(kind, block, geometry, surface));
  }
  return { group };
}
