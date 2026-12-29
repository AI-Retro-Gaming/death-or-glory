import * as THREE from 'three';
import { VIS, NOISE } from './gl.js';
import { rot, sway, patchPair } from './flora.js';
import { SHOW, FADE, Copies, Sight, smooth } from './lod.js';
import { distant } from './distant.js';

/** Visible share of a tree that stands before somebody, and how fast it changes, per second. */
const VEIL = 0,
  FADING = 5;
/** Pictures for maps show every tree as a model: so far away the models end. */
const WHOLE = [300, 340];

/** Select complementary tree silhouettes for each camera and cascade. */
export function trees(world, data, sun, shared) {
  const { KIND, SOFT, FULL, LEAST, GROW, FAR0, FAR1, DIM, PART, shape } = data;
  const group = new THREE.Group();
  const list = KIND.map(() => []);

  for (const t of world.trees) {
    if (t.kind === 'palm') continue;
    const k = t.type === 5 ? Math.floor(t.tint * 3) % 3 : t.type;
    list[k].push([t.x, t.y - 0.06, t.z, t.height / KIND[k][1], t.yaw, t.tint, t.height, 1]);
  }
  const uni = {
    uTime: shared.uTime,
    uWind: shared.uWind,
    uSun: shared.uSun,
    uEye: shared.uEye,
    uZoom: shared.uZoom,
    uVis: shared.uVis,
    uVisBox: shared.uVisBox,
    uVisOn: shared.uVisOn,
    uFar: { value: new THREE.Vector2(FAR0, FAR1) },
  };
  const headTree =
    `
attribute vec4 iA;
attribute vec4 iB;
attribute vec4 aX;
attribute vec2 aux;
varying vec4 vT;
varying float vShow;
` +
    NOISE +
    rot +
    sway; // iB: turn, hue, share of parts, visible share
  // a lighter tree shades itself less and a picture not at all: measured differences to the full tree with the
  // sun behind the viewer, at the side and ahead, taken back here (spruce, broadleaf)
  const FIX = [
      {
        least: [
          [0.946, 0.943, 0.945],
          [0.868, 0.89, 0.813],
          [0.716, 0.808, 0.575],
        ],
        pic: [
          [0.925, 0.921, 1.315],
          [0.754, 0.777, 1.168],
          [0.438, 0.528, 1.045],
        ],
      },
      {
        least: [
          [0.971, 0.976, 1.056],
          [0.956, 0.959, 1.088],
          [0.765, 0.816, 0.835],
        ],
        pic: [
          [0.811, 0.793, 1.538],
          [0.646, 0.645, 1.465],
          [0.493, 0.502, 1.848],
        ],
      },
    ],
    v3 = (a) => `vec3( ${a.map((v) => v.toFixed(3)).join(', ')} )`,
    sunny = (t, c) =>
      `mix( mix( ${v3(t[0])}, ${v3(t[1])}, clamp( ( ${c} + .97 ) / .80, 0.0, 1.0 ) ),
       ${v3(t[2])}, clamp( ( ${c} + .17 ) / .80, 0.0, 1.0 ) )`;
  function treeMat(tex, broad) {
    // one shader for both, the differences are numbers
    const mat = new THREE.MeshStandardMaterial({
        map: tex,
        alphaTest: 0.5,
        alphaToCoverage: true,
        side: THREE.DoubleSide,
        roughness: broad ? 0.62 : 0.74,
        metalness: 0,
      }),
      dep = new THREE.MeshDepthMaterial({ map: tex, alphaTest: 0.4, side: THREE.DoubleSide });
    mat.defines = { THROUGH: 1, ...mat.defines };
    const own = {
      grow: { value: GROW[broad ? 3 : 0] },
      uFix: { value: FIX[broad ? 1 : 0].least.map((a) => new THREE.Vector3(...a)) },
      uFixAt: { value: broad ? new THREE.Vector2(1, 0.55) : new THREE.Vector2(0.64, 0.47) },
    };
    patchPair(mat, dep, (s, depth) => {
      Object.assign(s.uniforms, uni, own);
      s.vertexShader = s.vertexShader
        .replace(
          '#include <common>',
          `
#include <common>
uniform float grow;
uniform vec3 uSun;
uniform vec2 uFixAt;
uniform vec3 uFix[3];
` + headTree,
        )
        .replace('#include <beginnormal_vertex>', 'vec3 objectNormal = turn( normal, iB.x );')
        .replace(
          '#include <begin_vertex>',
          `
${PART('iB.z')} vec3 transformed = iA.xyz + turn(part, iB.x) * iA.w;
transformed = windy(transformed, iA.xyz, part.y / 10.0, aux.y * iA.w, iB.y);
vT = vec4(aux.x, iB.y, iB.z, part.y);
vShow = iB.w;
`,
        );
      s.fragmentShader = s.fragmentShader
        .replace(
          '#include <common>',
          '#include <common>\nvarying vec4 vT; varying float vShow;\n' +
            SHOW +
            (depth ? '' : VIS + 'varying vec3 vRoot, vFix;'),
        )
        .replace(
          '#include <map_fragment>',
          `
#include <map_fragment>
{
  vec2 tx = vMapUv * 2048.0, a = dFdx(tx), b = dFdy(tx);
  diffuseColor.a *= 1.0 + .22 * max(0.0, .5 * log2(max(dot(a, a), dot(b, b)) + 1e-6));
}
`,
        );
      s.fragmentShader = s.fragmentShader.replace(...(depth ? DIM : FADE));
      if (!depth) {
        s.vertexShader = s.vertexShader
          .replace('varying float vShow;', 'varying float vShow; varying vec3 vRoot;')
          .replace('vShow = iB.w', 'vRoot = transformed; vShow = iB.w')
          .replace('varying vec3 vRoot;', 'varying vec3 vRoot; varying vec3 vFix;')
          .replace(
            'vRoot = transformed;',
            `
vRoot = transformed;
{
  float c = dot(normalize(iA.xyz + vec3(0, 4.5, 0) - uEye), uSun), a = clamp((c + .97) / .80, 0.0, 1.0),
    b = clamp((c + .17) / .80, 0.0, 1.0);
  vFix = mix(vec3(1.0), mix(mix(uFix[0], uFix[1], a), uFix[2], b), clamp((uFixAt.x - iB.z) / (uFixAt.x
    - uFixAt.y), 0.0, 1.0));
}
`,
          );
        s.fragmentShader = s.fragmentShader
          .replace(
            '#include <color_fragment>',
            `
float wood = step(.925, vMapUv.x);
diffuseColor.rgb *= mix(mix(vec3(.82, .98, .86), vec3(1.12, 1.06, .78), vT.y) * 1.25, vec3(1.0), wood);
float shade = vT.x;
diffuseColor.rgb *= mix(.42, 1.0, shade) * vFix;
vec3 lv = landVis(vRoot.xz);
gVis = mix(lv, vec3(1.0), smoothstep(0.0, 5.0, vT.w)) * shade * mix(vec3(.82, .95, .72), vec3(1.0), shade);
gSpecVis = shade * .6;
gThrough = diffuseColor.rgb * vec3(1.25, 1.35, .55) * (1.0 - wood) * shade * .55;
`,
          )
          .replace(
            '#include <normal_fragment_begin>',
            `
vec3 normal = normalize(vNormal);
vec3 nonPerturbedNormal = normal;
`,
          );
      }
    });
    return [mat, dep];
  }
  const mats = [treeMat(KIND[0][2], false), treeMat(KIND[3][2], true)];
  // drawn in steps of the share, each step a shorter run of the same triangles; and per shadow map with fewer
  // parts still. Distant trees all have the least share: a step of its own that sends no part of size zero
  const STEP = [1, 0.8, 0.64, 0.5, 0],
    cascades = sun.lights;
  const near = KIND.map(([name], k) => {
    const g = shape(name),
      M = mats[k > 2 ? 1 : 0],
      all = g.index.count,
      cutTo = (c, share) => {
        c.g.setDrawRange(0, Math.min(all, Math.ceil((all * share * (1 + SOFT)) / 3) * 3));
        group.add(c.mesh);
        return c;
      };
    const low = LEAST[k],
      shade = (v) =>
        cascades.map((l, i) =>
          cutTo(new Copies(g, M[0], { depth: M[1], cascade: l, max: 512 }), Math.min(v, [0.7, 0.5, 0.34][i])),
        );
    return {
      view: [...STEP.slice(0, 4), low].map((v) => cutTo(new Copies(g, M[0], { layers: [1] }), v)),
      cast: shade(1),
      thin: shade(low),
    };
  });

  const far = distant(group, list, uni, data, { FIX, sunny });
  // ---- what is drawn from this eye, and what throws a shadow into each of the three maps
  const sight = new Sight(),
    order = [];
  let lastZ = 0;
  // ---- whoever must be seen: trees between him and the eye become a veil
  let seen = [],
    isFading = false,
    before = 0;

  /** @param {{ x: number, y: number, z: number }[]} points */
  function reveal(points) {
    const isSame =
      points.length === seen.length &&
      points.every((p, i) => Math.abs(p.x - seen[i].x) + Math.abs(p.z - seen[i].z) < 0.3);
    if (isSame) return;
    seen = points.map(({ x, y, z, wide = 1 }) => ({ x, y, z, wide }));
    isFading = true;
  }

  /** Whether a tree stands between the eye and somebody: what is `wide` metres around a point must be seen. */
  function covers([x, y, z, , , , height], eye) {
    const [ex, ez] = [x - eye.x, z - eye.z];
    return seen.some((p) => {
      const [dx, dz] = [p.x - eye.x, p.z - eye.z];
      const u = (ex * dx + ez * dz) / (dx * dx + dz * dz);
      if (u <= 0 || u >= 1.01) return false;
      const up = (eye.y + u * (p.y - eye.y) - y) / height;
      return up < 1 && Math.hypot(ex - u * dx, ez - u * dz) < p.wide + height * 0.22 * (1 - Math.max(0, up));
    });
  }
  near.forEach((o, i) => {
    o.pool = list[i];
  });
  const share = (k, q) => Math.max(LEAST[k], Math.min(1, FULL / q));
  function update(cam, eye, zoom, amount, isPhoto) {
    const [f0, f1] = isPhoto ? WHOLE : [FAR0, FAR1];
    uni.uFar.value.set(f0, f1);
    cascades.forEach((l, i) => {
      if (!l.shadow.needsUpdate) return;
      const B = l.userData.box;
      near.forEach(({ cast, thin, pool }, k) => {
        const full = cast[i],
          few = thin[i];
        full.clear();
        few.clear();
        for (const t of pool) {
          const dx = t[0] - eye.x,
            dy = t[1] - eye.y,
            dz = t[2] - eye.z,
            q = Math.sqrt(dx * dx + dy * dy + dz * dz) * zoom;
          if (q > f1) continue;
          const y = t[1] + t[6] * 0.5,
            r = t[6] * 0.62;
          if (
            Math.abs(t[0] * B.X.x + y * B.X.y + t[2] * B.X.z - B.x) > B.h + r ||
            Math.abs(t[0] * B.Y.x + y * B.Y.y + t[2] * B.Y.z - B.y) > B.h + r
          )
            continue;
          const s = Math.max(LEAST[k], Math.min([0.7, 0.5, 0.34][i], share(k, q))),
            c = s > LEAST[k] ? full : few,
            j = c.next() * 4;
          c.iA[j] = t[0];
          c.iA[j + 1] = t[1];
          c.iA[j + 2] = t[2];
          c.iA[j + 3] = t[3];
          c.iB[j] = t[4];
          c.iB[j + 1] = t[5];
          c.iB[j + 2] = s;
          c.iB[j + 3] = 1 - smooth(f0, f1, q);
        }
        full.done();
        few.done();
      });
    });
    const isStill = !sight.set(cam, world.water.level) && zoom === lastZ,
      now = performance.now(),
      step = Math.min(0.1, (now - before) / 1000) * FADING;
    before = now;
    if (isStill && !isFading) return;
    lastZ = zoom;
    isFading = false;

    near.forEach(({ view, pool }, k) => {
      view.forEach((c) => c.clear());
      order.length = 0;
      for (const t of pool) {
        const dx = t[0] - eye.x,
          dy = t[1] - eye.y,
          dz = t[2] - eye.z,
          q = Math.sqrt(dx * dx + dy * dy + dz * dz) * zoom;
        if (q < f1 && sight.has(t[0], t[1] + t[6] * 0.5, t[2], t[6] * 0.64)) order.push([q, t]);
      }
      order.sort((a, b) => a[0] - b[0]); // nearest first: what is hidden costs little
      for (const [q, t] of order) {
        const goal = seen.length && covers(t, eye) ? VEIL : 1,
          s = share(k, q);
        if (t[7] !== goal) {
          t[7] = goal > t[7] ? Math.min(goal, t[7] + step) : Math.max(goal, t[7] - step);
          isFading = true;
        }
        if (t[7] <= 0) continue;
        let i = 3;
        while (i && s > STEP[i]) i--;
        if (s <= LEAST[k]) i = 4;
        const c = view[i],
          j = c.next() * 4;
        c.iA[j] = t[0];
        c.iA[j + 1] = t[1];
        c.iA[j + 2] = t[2];
        c.iA[j + 3] = t[3];
        c.iB[j] = t[4];
        c.iB[j + 1] = t[5];
        c.iB[j + 2] = s;
        c.iB[j + 3] = (1 - smooth(f0, f1, q)) * t[7];
      }
      view.forEach((c) => c.done());
    });
    for (const m of far.children) m.renderOrder = 10 + Math.min(80, m.userData.mid.distanceTo(eye) / 20);
  }
  return { group, update, reveal };
}
