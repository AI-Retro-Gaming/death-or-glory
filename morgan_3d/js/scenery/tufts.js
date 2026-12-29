import * as THREE from 'three';
import { VIS, NOISE } from './gl.js';
import { rot, sway } from './flora.js';

/** Scatter tall cards along banks and ferns around tree roots. */
export function tufts(world, land, { J, grassTex }, uni) {
  const group = new THREE.Group();
  const [bx0, bz0, bx1, bz1] = world.mask;
  // ---- tufts, ferns and tall grass as crossed photographs
  {
    const spots = [];
    let s = (world.seed & 65535) + 1;
    const rnd = () => (s = (s * 16807) % 2147483647) / 2147483647,
      trees = world.trees.filter((t) => t.near).map((t) => [t.x, t.z]);
    for (let i = 0; i < 90000 && spots.length < 15000; i++) {
      const x = bx0 + rnd() * (bx1 - bx0),
        z = bz0 + rnd() * (bz1 - bz0),
        w = land.water(x, z),
        p = land.paved(x, z),
        y = land.floor(x, z);
      if (
        w < 0.3 ||
        p < 0.5 ||
        y > 8 ||
        Math.hypot(land.floor(x + 0.4, z) - land.floor(x - 0.4, z), land.floor(x, z + 0.4) - land.floor(x, z - 0.4)) >
          0.62 ||
        land.bare(x, z) > 0.5
      )
        continue;
      const pen = land.pasture(x, z) > 0.5,
        bank = w < 1.5;
      if (!bank && rnd() > (pen ? 0.06 : 0.26)) continue;
      spots.push([
        x,
        y,
        z,
        bank ? 0.55 + rnd() * 0.5 : !pen && rnd() < 0.22 ? 0.85 + rnd() * 0.7 : 0.35 + rnd() * 0.35,
        rnd() * 6.28,
        Math.floor(rnd() * 5),
        rnd(),
        0,
      ]);
    }
    for (let i = 0; i < Math.min(2600, trees.length * 8); i++) {
      const t = trees[Math.floor(rnd() * trees.length)],
        a = rnd() * 6.28,
        d = 0.7 + rnd() * 2.2,
        x = t[0] + Math.cos(a) * d,
        z = t[1] + Math.sin(a) * d;
      if (land.water(x, z) < 0.6 || land.paved(x, z) < 0.8) continue;
      spots.push([x, land.floor(x, z), z, 0.55 + rnd() * 0.5, rnd() * 6.28, 5, rnd(), 0]);
    }
    const g = new THREE.InstancedBufferGeometry(),
      P = [],
      N = [],
      UV = [],
      F = [],
      I = [];
    const quad = (a, bend, fern) => {
      const b = P.length / 3;
      for (let j = 0; j < 3; j++)
        for (const i of [-1, 1]) {
          const t = j / 2,
            l = fern ? t : 0,
            r = fern ? Math.sin(t * 2.2) * 0.62 : t,
            w = fern ? 0.16 : 1;
          P.push(
            Math.cos(a) * i * w + Math.sin(a) * (l * 0.95 + bend * t * t * 0.3),
            r,
            -Math.sin(a) * i * w + Math.cos(a) * (l * 0.95 + bend * t * t * 0.3),
          );
          N.push(Math.sin(a) * 0.3, 1, Math.cos(a) * 0.3);
          UV.push(i * 0.5 + 0.5, 1 - t);
          F.push(fern ? 1 : 0);
        }
      for (let j = 0; j < 2; j++)
        I.push(b + j * 2, b + j * 2 + 1, b + j * 2 + 3, b + j * 2, b + j * 2 + 3, b + j * 2 + 2);
    };
    for (let k = 0; k < 3; k++) quad(k * 1.047 + 0.2, k - 1, false);
    for (let k = 0; k < 9; k++) quad(k * 0.698, 0, true);
    g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(P), 3));
    g.setAttribute('normal', new THREE.BufferAttribute(new Float32Array(N), 3));
    g.setAttribute('uv', new THREE.BufferAttribute(new Float32Array(UV), 2));
    g.setAttribute('aF', new THREE.BufferAttribute(new Float32Array(F), 1));
    const A = new Float32Array(spots.length * 4),
      B = new Float32Array(spots.length * 4);
    spots.forEach((p, i) => {
      A.set(p.slice(0, 4), i * 4);
      B.set(p.slice(4), i * 4);
    });
    for (const fern of [false, true]) {
      const own = spots.map((p, i) => i).filter((i) => (spots[i][5] === 5) === fern),
        pick = (a) => {
          const o = new Float32Array(own.length * 4);
          own.forEach((i, j) => o.set(a.subarray(i * 4, i * 4 + 4), j * 4));
          return new THREE.InstancedBufferAttribute(o, 4);
        },
        g2 = new THREE.InstancedBufferGeometry();
      for (const k of ['position', 'normal', 'uv', 'aF']) g2.setAttribute(k, g.getAttribute(k));
      const cards = fern ? I.slice(36) : I.slice(0, 36);
      g2.setIndex(cards);
      g2.setAttribute('iA', pick(A));
      g2.setAttribute('iB', pick(B));
      g2.instanceCount = own.length;
      const m = new THREE.MeshStandardMaterial({
        map: grassTex,
        alphaTest: 0.4,
        alphaToCoverage: true,
        side: THREE.DoubleSide,
        roughness: 0.7,
      });
      m.defines = { THROUGH: 1, ...m.defines };
      m.onBeforeCompile = (s) => {
        Object.assign(s.uniforms, uni, { cells: { value: J.grass.map((c) => new THREE.Vector4(...c)) } });
        s.vertexShader = s.vertexShader
          .replace(
            '#include <common>',
            `
#include <common>
attribute vec4 iA;
attribute vec4 iB;
attribute float aF;
uniform vec4 cells[6];
varying vec3 vP;
varying vec2 vK;
` +
              NOISE +
              rot +
              sway,
          )
          .replace(
            '#include <uv_vertex>',
            `
#include <uv_vertex>
vec4 ce = cells[int(iB.y + .5)];
vMapUv = mix(ce.xy, ce.zw, uv);
`,
          )
          .replace('#include <beginnormal_vertex>', 'vec3 objectNormal = turn( normalize( normal ), iB.x );')
          .replace(
            '#include <begin_vertex>',
            `
float wide = aF > .5 ? 1.0 : .5 * (cells[int(iB.y + .5)].z - cells[int(iB.y + .5)].x) / .234;
float q = near_(iA.xyz), sink = 1.0 - smoothstep(.55, 1.0, q / (aF > .5 ? 100.0 + iB.z * 30.0 : 48.0 + iB.z
  * 24.0));
vec3 transformed = iA.xyz + turn(position * vec3(wide, 1, wide), iB.x) * iA.w * (aF > .5 ? .9 : .62) * sink
  - vec3(0, .03, 0);
transformed.xz += vec2(.78, .62) * position.y * position.y * (gust(iA.xz, uTime) - .3) * .16 * uWind * iA.w;
if (sink <= 0.0) transformed = vec3(0, -1e4, 0);
vP = transformed;
vK = vec2(position.y, iB.z);
`,
          );
        s.fragmentShader = s.fragmentShader
          .replace('#include <common>', '#include <common>\nvarying vec3 vP; varying vec2 vK;\n' + VIS)
          .replace(
            '#include <color_fragment>',
            `
diffuseColor.rgb *= mix(vec3(.62, .80, .55), vec3(.92, .96, .62), vK.y);
float ao = mix(.3, 1.0, smoothstep(0.0, .6, vK.x));
gVis = landVis(vP.xz) * ao;
gSpecVis = ao * .12;
diffuseColor.rgb = min(diffuseColor.rgb * vec3(.72, .74, .50), vec3(.20, .24, .08));
gThrough = diffuseColor.rgb * vec3(.34, .38, .14) * ao;
gSun = mix(.5, 1.0, ao);
`,
          )
          .replace(
            '#include <normal_fragment_begin>',
            `
vec3 normal = normalize(vNormal);
vec3 nonPerturbedNormal = normal;
`,
          );
      };
      const mesh = new THREE.Mesh(g2, m);
      mesh.receiveShadow = true;
      mesh.frustumCulled = false;
      group.add(mesh);
    }
  }
  return { group };
}
