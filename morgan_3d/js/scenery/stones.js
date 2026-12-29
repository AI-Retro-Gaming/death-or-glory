import * as THREE from 'three';
import { VIS } from './gl.js';
import { rot, patchPair } from './flora.js';
import { scree } from './scree.js';
/** Batch boulders and shoreline stones by mesh and detail. */
export function stones(world, { shape, rc, rn }, uni, land) {
  const group = new THREE.Group();
  const Q = Float32Array.from(
    scree(world, land).concat(world.stones.flatMap((t) => [t.x, t.y, t.z, t.size, t.yaw, t.tilt, t.flat, t.kind])),
  );
  const ns = Q.length / 8;
  const m = new THREE.MeshStandardMaterial({ roughness: 0.8 }),
    d = new THREE.MeshDepthMaterial();
  if (world.palette.includes('ash')) m.defines.BASALT = 1;
  patchPair(m, d, (s, depth) => {
    Object.assign(s.uniforms, uni, { rc: { value: rc }, rn: { value: rn } });
    s.vertexShader = s.vertexShader
      .replace(
        '#include <common>',
        `
#include <common>
attribute vec4 iA;
attribute vec4 iB;
varying vec3 vO, vON, vP;
varying float vR;
` + rot,
      )
      .replace(
        '#include <beginnormal_vertex>',
        `
vec3 objectNormal = turn(normalize(normal / vec3(1, iB.z, 1)), iB.x);
`,
      )
      .replace(
        '#include <begin_vertex>',
        `
vO = position * iA.w + iB.x * 3.0;
vON = normal;
vR = fract(iB.x * 7.3);
vec3 body = position;
if (iA.w > .64) {
  body.xz *= vec2(.73, .56) * (1.0 - body.y * .91);
  body.x += body.y * iB.y * .54;
  body.y += .06 * sin(body.x * 27. + body.z * 17.);
}
vec3 transformed = iA.xyz + turn(body * vec3(1, iB.z * 1.25, 1), iB.x) * iA.w;
vP = transformed;
`,
      );
    if (!depth)
      s.fragmentShader = s.fragmentShader
        .replace(
          '#include <common>',
          `
#include <common>
varying vec3 vO, vON, vP;
varying float vR;
uniform sampler2D rc, rn;
` +
            VIS +
            rot,
        )
        .replace(
          '#include <map_fragment>',
          `
vec3 w3 = pow(abs(normalize(vON)), vec3(4.0));
w3 /= w3.x + w3.y + w3.z;
float sc = .55;
vec3 tx = texture2D(rc, vO.zy * sc).rgb * w3.x + texture2D(rc, vO.xz * sc).rgb * w3.y + texture2D(rc, vO.xy
  * sc).rgb * w3.z, tn = texture2D(rn, vO.zy * sc).rgb * w3.x + texture2D(rn, vO.xz * sc).rgb * w3.y
  + texture2D(rn, vO.xy * sc).rgb * w3.z;
float L = dot(tx, vec3(.2126, .7152, .0722)) / .16;
diffuseColor.rgb = mix(vec3(.235, .222, .198), vec3(.30, .275, .235), vR) * mix(vec3(L), tx / vec3(.234,
  .144, .080), .18) * (.8 + .4 * fract(vR * 9.0));
float wet = smoothstep(- .98, - 1.12, vP.y) * step(vP.y, .0);
float moss = smoothstep(.55, .95, vON.y) * smoothstep(.45, .8, fract(vR * 5.0)) * (1.0 - wet);
diffuseColor.rgb = mix(diffuseColor.rgb, vec3(.085, .095, .035) * L, moss * .7);
#ifdef BASALT
diffuseColor.rgb = vec3(.054,.041,.034)*L;
#endif
diffuseColor.rgb *= mix(1.0, .50, wet);
gVis = mix(landVis(vP.xz), landAround(vP.xz), .7) * (.6 + .4 * smoothstep(-.5, .5, vON.y));
`,
        )
        .replace('#include <roughnessmap_fragment>', 'float roughnessFactor = mix( tn.b, .28, wet * .8 );')
        .replace(
          '#include <normal_fragment_begin>',
          `
#include <normal_fragment_begin>
normal = normalize(normal + (tn.xyx * 2.0 - 1.0) * vec3(.5, .5, 0));
`,
        );
  });
  for (let k = 0; k < 4; k++)
    for (const big of [1, 0]) {
      const l = [];
      for (let i = 0; i < ns; i++) if (Q[i * 8 + 7] === k && (Q[i * 8 + 3] > 0.26 ? 1 : 0) === big) l.push(i);
      if (!l.length) continue;
      const g = shape(`stone${k}${['_low', '_mid'][big]}`),
        A = new Float32Array(l.length * 4),
        B = new Float32Array(l.length * 4);
      l.forEach((i, j) => {
        A.set([Q[i * 8], Q[i * 8 + 1], Q[i * 8 + 2], Q[i * 8 + 3]], j * 4);
        B.set([Q[i * 8 + 4], Q[i * 8 + 5], Q[i * 8 + 6], 0], j * 4);
      });
      g.setAttribute('iA', new THREE.InstancedBufferAttribute(A, 4));
      g.setAttribute('iB', new THREE.InstancedBufferAttribute(B, 4));
      g.instanceCount = l.length;
      const mesh = new THREE.Mesh(g, m);
      mesh.customDepthMaterial = d;
      mesh.castShadow = mesh.receiveShadow = true;
      mesh.frustumCulled = false;
      if (big) mesh.layers.enable(1);
      group.add(mesh);
    }
  return { group };
}
