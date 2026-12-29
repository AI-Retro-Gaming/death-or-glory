import * as THREE from 'three';
import { VIS, NOISE } from './gl.js';
import { smooth } from './lod.js';
/** Place animated grazing sheep and reduce wool shells with distance. */
export function herd(world, { buf, map }, shared, land) {
  const group = new THREE.Group();
  const spots = world.things.filter((t) => t.id === 'sheep').map((t) => [t.x, t.z, t.cell * 2.399]);
  if (!spots.length) return { group };
  const [nv, ni] = new Uint32Array(buf, 0, 2),
    g = new THREE.BufferGeometry(),
    b = new THREE.InterleavedBuffer(new Float32Array(buf, 8, nv * 8), 8);
  g.setAttribute('position', new THREE.InterleavedBufferAttribute(b, 3, 0));
  g.setAttribute('normal', new THREE.InterleavedBufferAttribute(b, 3, 3));
  g.setAttribute('uv', new THREE.InterleavedBufferAttribute(b, 2, 6));
  g.setIndex(new THREE.BufferAttribute(new Uint32Array(buf, 8 + nv * 32, ni), 1));
  const N = spots.length,
    SH = 14,
    shells = SH + 1;
  const hair = /* glsl */ `
uniform float uTime;
varying float vLay;
varying vec3 vRest, vWP;
// The neck: its root, its direction and the side to which it bends; where the bend and where the head begin.
const vec2 ROOT = vec2(.18, .40), ALONG = vec2(.76, .65), ACROSS = vec2(.65, -.76);
const float BEND = .14, HEAD = .27;

vec2 turned(vec2 q, float a) {
  float s = sin(a), k = cos(a);
  return vec2(q.x * k - q.y * s, q.x * s + q.y * k);
}

// A point beside the neck, s along it and t across: the neck bends in an arc and keeps its length.
vec2 arc(float s, float t, float a, float down) {
  float u = clamp(s, 0.0, BEND), r = BEND / max(a, 1e-3), b = u / r;
  vec2 way = turned(ALONG, -b);
  float reach = clamp(s - BEND * .5, 0.0, .16) * .45 * down;
  return ROOT + ALONG * r * sin(b) + ACROSS * r * (1.0 - cos(b)) + way * (s - u + reach) + turned(ACROSS, -b) * t;
}

// The neck goes down by the angle a, the head comes up a little again, the fore part of the body sinks.
vec3 graze(vec3 p, float a, float down, out float turn) {
  float own = smoothstep(.26, .36, p.y), s = dot(p.xy - ROOT, ALONG), t = dot(p.xy - ROOT, ACROSS);
  float nod = smoothstep(.20, .32, s) * own * .2 * down;
  vec2 head = arc(HEAD, 0.0, a, down);
  vec2 q = head + turned(arc(s, t, a * own, down * own) - head, nod);
  turn = nod - a * own * clamp(s / BEND, 0.0, 1.0);
  q.y -= .06 * down * smoothstep(-.12, .16, p.x) * smoothstep(0.0, .26, p.y);
  return vec3(q, p.z);
}
`;
  const move = /* glsl */ `
float id = floor(mod(float(gl_InstanceID), ${N}.0)), lay = floor(float(gl_InstanceID) / ${N}.0) / ${SH}.0;
float cyc = fract(uTime / (13.0 + id) + id * .37), up = smoothstep(.70, .76, cyc) * smoothstep(1.0, .93, cyc);
float s_ = dot(position.xy - vec2(.17, .40), vec2(.72, .69)), nk = smoothstep(.02, .30, s_) * smoothstep(.30,
  .36, position.y);
float ang = mix(1.57 + .05 * sin(uTime * .9 + id * 2.0), .12 + .1 * sin(id * 5.0), up), turn;
float turnH = nk * up * sin(id * 7.0 + floor(uTime / (13.0 + id))) * .7;
vec3 rest = position;
float wool = smoothstep(.27, .33, position.y) * (1.0 - smoothstep(.315, .36, position.x + max(0.0,
  position.y - .58) * .5));
vec3 off = normal * lay * .034 * wool - vec3(0, lay * lay * .014 * wool, 0);
vec3 q = rest + off;
float jaw = smoothstep(.40, .47, position.x) * smoothstep(.60, .55, position.y) * (1.0 - up * .6);
q.y -= jaw * .008 * (.5 + .5 * sin(uTime * 7.0 + id));
q.z *= 1.0 + .012 * sin(uTime * 2.1 + id) * wool;
q = graze(q, ang, 1.0 - up, turn);
{
  float c = cos(turnH), s = sin(turnH);
  vec2 r = q.xz - vec2(.2, 0);
  q.xz = vec2(.2, 0) + vec2(r.x * c - r.y * s, r.x * s + r.y * c);
}
`;
  const mat = new THREE.MeshStandardMaterial({ map, roughness: 0.95 }),
    dep = new THREE.MeshDepthMaterial();
  const patch = (s, depth) => {
    Object.assign(s.uniforms, {
      uTime: shared.uTime,
      uVis: shared.uVis,
      uVisBox: shared.uVisBox,
      uVisOn: shared.uVisOn,
    });
    s.vertexShader = s.vertexShader
      .replace('#include <common>', '#include <common>\n' + hair)
      .replace(
        '#include <beginnormal_vertex>',
        move + '\nvec3 objectNormal = vec3( turned( normal.xy, turn ), normal.z );',
      )
      .replace(
        '#include <begin_vertex>',
        (depth ? move : '') +
          '\nvec3 transformed = q; vLay = lay; vRest = rest;' +
          (depth ? ' if ( lay > .3 ) transformed = vec3( 0, -1e4, 0 );' : ''),
      )
      .replace(
        '#include <project_vertex>',
        `
#include <project_vertex>
vWP = (modelMatrix * instanceMatrix * vec4(transformed, 1.0)).xyz;
`,
      );
    if (!depth)
      s.fragmentShader = s.fragmentShader
        .replace('#include <common>', '#include <common>\n' + hair + VIS + NOISE)
        .replace(
          '#include <color_fragment>',
          /* glsl */ `
float wl = smoothstep(.27, .33, vRest.y) * (1.0 - smoothstep(.315, .36, vRest.x + max(0.0, vRest.y - .58)
  * .5));
vec3 w3 = abs(normalize(cross(dFdx(vRest), dFdy(vRest))));
vec2 hp = w3.x > w3.y && w3.x > w3.z ? vRest.zy : w3.y > w3.z ? vRest.xz : vRest.xy;
float lock = vnoise(hp * 75.0) * .62 + vnoise(hp * 210.0 + 9.0) * .38;
if (vLay > 0.0 && (wl < .05 || lock < vLay * .78 + .12)) discard;
vec3 wool = mix(diffuseColor.rgb, vec3(.56, .50, .40), .45);
diffuseColor.rgb = mix(diffuseColor.rgb * .8, wool * mix(.52, 1.12, pow(vLay, .7)) * (.86 + .28 * lock), wl);
diffuseColor.a = 1.0;
gVis = landVis(vWP.xz) * mix(1.0, mix(.5, 1.05, vLay), wl) * mix(.55, 1.0, smoothstep(.15, .5, vRest.y));
`,
        );
  };
  mat.onBeforeCompile = (s) => patch(s, false);
  dep.onBeforeCompile = (s) => patch(s, true);
  const I = new THREE.InstancedMesh(g, mat, N * shells),
    M = new THREE.Matrix4(),
    Qd = new THREE.Quaternion(),
    Y = new THREE.Vector3(0, 1, 0);
  I.customDepthMaterial = dep;
  for (let k = 0; k < shells; k++)
    spots.forEach(([x, z, a], i) => {
      M.compose(
        new THREE.Vector3(x, land.floor(x, z) - 0.01, z),
        Qd.setFromAxisAngle(Y, a),
        new THREE.Vector3().setScalar(1.13 + 0.05 * Math.sin(i * 9)),
      );
      I.setMatrixAt(k * N + i, M);
    });
  I.castShadow = I.receiveShadow = true;
  I.frustumCulled = false;
  I.onBeforeShadow = () => {
    I.count = N;
  };
  I.onAfterShadow = () => {
    I.count = I.coat;
  };
  I.near = (E, z) => {
    I.coat =
      N *
      Math.round(
        4 +
          (shells - 4) *
            (1 - smooth(20, 65, Math.min(...spots.map((p) => Math.hypot(p[0] - E.x, p[1] - E.z, E.y))) * z)),
      );
    I.count = I.coat;
  };
  group.add(I);
  return { group, update: (cam, eye, zoom) => I.near(eye, zoom) };
}
