import * as THREE from 'three';
import { VIS, NOISE } from './gl.js';
import { rot, sway, patchPair } from './flora.js';
import { SHOW, FADE } from './lod.js';

/** Render far woodland as relit, view-dependent cards. */
export function distant(group, list, uni, data, light) {
  const { KIND, DIM, atlas } = data;
  const { FIX, sunny } = light;
  const quad_ = {
      position: new THREE.BufferAttribute(new Float32Array([-1, -1, 0, 1, -1, 0, 1, 1, 0, -1, 1, 0]), 3),
      normal: new THREE.BufferAttribute(new Float32Array([0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1, 0]), 3),
    },
    index_ = new THREE.BufferAttribute(new Uint16Array([0, 1, 2, 0, 2, 3]), 1),
    squares = new Map();
  list.forEach((l, k) =>
    l.forEach((t) => {
      const q = Math.floor(t[0] / 160) + ',' + Math.floor(t[2] / 160);
      if (!squares.has(q)) squares.set(q, []);
      squares.get(q).push([t, k]);
    }),
  );
  const im = new THREE.MeshStandardMaterial({
      alphaTest: 0.36,
      alphaToCoverage: true,
      side: THREE.DoubleSide,
      roughness: 0.8,
    }),
    idp = new THREE.MeshDepthMaterial({ side: THREE.DoubleSide, alphaTest: 0.36 });
  im.defines = { THROUGH: 1, ...im.defines };
  patchPair(im, idp, (s, depth) => {
    Object.assign(s.uniforms, uni, { tA: { value: atlas.textures[0] }, tN: { value: atlas.textures[1] } });
    s.vertexShader = s.vertexShader
      .replace(
        '#include <common>',
        `
#include <common>
attribute vec4 iA;
attribute vec4 iB;
uniform vec2 uFar;
uniform vec3 uSun;
varying float vShow;
varying vec3 vFix;
varying vec2 vC;
varying vec4 vS;
varying vec4 vQ;
varying vec3 vRoot;
` +
          NOISE +
          rot +
          sway,
      )
      .replace('#include <beginnormal_vertex>', 'vec3 objectNormal = vec3( 0, 1, 0 );')
      .replace(
        '#include <begin_vertex>',
        /* glsl */ `
float H = iB.z > 2.5 ? 8.0 : 10.0, S = iA.w * H * (iB.z > 2.5 ? .68 : .56);
vec3 mid = iA.xyz + vec3(0, H * .5 * iA.w, 0);
vec3 eye = (inverse(viewMatrix) * vec4(0, 0, 0, 1)).xyz;
vec3 d = projectionMatrix[2][3] == 0.0 ? (inverse(viewMatrix) * vec4(0, 0, 1, 0)).xyz : normalize(eye - mid);
float el = clamp(asin(clamp(d.y, -1.0, 1.0)) / 0.5235988, 0.0, 3.0), az = atan(d.x, d.z);
vec3 r = vec3(cos(az), 0, - sin(az)), u = cross(d, r);
float a = mod((az - iB.x) / 0.7853982, 8.0);
vS = vec4(floor(a), fract(a), floor(min(el, 2.999)), min(el, 3.0) - floor(min(el, 2.999)));
vQ = vec4(iB.x, iB.y, iB.z, 0);
vC = position.xy * .5 + .5;
vec3 transformed = mid + (r * position.x + u * position.y) * S;
vRoot = iA.xyz;
float q = near_(iA.xyz);
vShow = - smoothstep(uFar.x, uFar.y, q);
{
  float c = dot(normalize(mid - uEye), uSun);
  vFix = iB.z > 2.5 ? ${sunny(FIX[1].pic, 'c')} : ${sunny(FIX[0].pic, 'c')};
}
if (q < uFar.x) transformed = vec3(0, -1e4, 0);
`,
      )
      .replace(
        '#include <shadowmap_vertex>',
        depth
          ? ''
          : `
worldPosition.xyz += uSun * S * .75;
#include <shadowmap_vertex>
`,
      );
    const sample =
      `
varying float vShow;
uniform sampler2D tA, tN;
varying vec2 vC;
varying vec4 vS;
varying vec4 vQ;
varying vec3 vRoot;
vec2 cell(float a, float e) {
  return (vec2(mod(floor(a + .5), 8.0), floor(vQ.z * 4.0 + e + .5)) + clamp(vC, .004, .996)) / vec2(8.0,
` +
      4 * KIND.length +
      '.0 ); }\n';
    const body = `
float wa = smoothstep(.25, .75, vS.y), we = smoothstep(.2, .8, vS.w);
vec2 c0 = cell(vS.x, vS.z), c1 = cell(vS.x + 1.0, vS.z), c2 = cell(vS.x, vS.z + 1.0), c3 = cell(vS.x + 1.0,
  vS.z + 1.0);
vec4 tx = mix(mix(texture2D(tA, c0), texture2D(tA, c1), wa), mix(texture2D(tA, c2), texture2D(tA, c3), wa), we);
`;
    s.fragmentShader = s.fragmentShader
      .replace(
        '#include <common>',
        '#include <common>\n' + sample + SHOW + (depth ? '' : 'varying vec3 vFix;\n' + VIS + rot),
      )
      .replace(
        '#include <map_fragment>',
        body +
          (depth
            ? 'diffuseColor.a = tx.a;'
            : /* glsl */ `
vec4 nn = mix(mix(texture2D(tN, c0), texture2D(tN, c1), wa), mix(texture2D(tN, c2), texture2D(tN, c3), wa), we);
vec3 kc = tx.rgb / max(tx.a, .05);
diffuseColor = vec4(kc * kc * mix(vec3(.845, .961, 1.049), vec3(1.155, 1.039, .951), vQ.y), tx.a);
diffuseColor.rgb *= vFix;
float shade = clamp(nn.a / max(tx.a, .05), 0.0, 1.0);
gVis = mix(landVis(vRoot.xz), vec3(1.0), smoothstep(.1, .6, vC.y)) * shade;
gSpecVis = shade * .5;
gThrough = diffuseColor.rgb * vec3(1.25, 1.35, .55) * shade * .55;
`),
      );
    if (depth) s.fragmentShader = s.fragmentShader.replace(...DIM);
    else
      s.fragmentShader = s.fragmentShader.replace(...FADE).replace(
        '#include <normal_fragment_begin>',
        `
vec3 normal = normalize((viewMatrix * vec4(turn(normalize(nn.xyz / max(tx.a, .05) * 2.0 - 1.0), vQ.x),
  0.0)).xyz);
vec3 nonPerturbedNormal = normal;
`,
      );
  });
  const far = new THREE.Group();
  for (const l of squares.values()) {
    const g = new THREE.InstancedBufferGeometry(),
      A = new Float32Array(l.length * 4),
      B = new Float32Array(l.length * 4),
      box = new THREE.Box3(),
      v = new THREE.Vector3();
    g.setAttribute('position', quad_.position);
    g.setAttribute('normal', quad_.normal);
    g.setIndex(index_);
    l.forEach(([t, k], i) => {
      A.set([t[0], t[1], t[2], t[3]], i * 4);
      B.set([t[4], t[5], k, 0], i * 4);
      box.expandByPoint(v.set(t[0], t[1], t[2]));
      box.expandByPoint(v.set(t[0], t[1] + t[6], t[2]));
    });
    box.expandByScalar(6);
    g.setAttribute('iA', new THREE.InstancedBufferAttribute(A, 4));
    g.setAttribute('iB', new THREE.InstancedBufferAttribute(B, 4));
    g.instanceCount = l.length;
    g.boundingBox = box;
    g.boundingSphere = box.getBoundingSphere(new THREE.Sphere());
    const m = new THREE.Mesh(g, im);
    box.getCenter((m.userData.mid = new THREE.Vector3()));
    m.customDepthMaterial = idp;
    m.castShadow = m.receiveShadow = true;
    m.layers.enable(1);
    m.matrixAutoUpdate = false;
    far.add(m);
  }
  group.add(far);
  return far;
}
