import { BufferGeometry, Float32BufferAttribute, BoxGeometry, CylinderGeometry, IcosahedronGeometry } from 'three';
import { Batch } from './batch.js';

export const shaft = 1,
  ball = 2,
  blade = 3,
  spear = 4,
  // from here on they turn over and over
  sword = 5,
  axe = 6,
  mace = 7;
const STEEL = [0.7, 0.72, 0.74];
const WOOD = [0.3, 0.16, 0.07];

function geometry() {
  const p = [],
    n = [],
    color = [],
    kind = [];
  function add(g, type, tint) {
    const flat = g.index ? g.toNonIndexed() : g;
    p.push(...flat.attributes.position.array);
    n.push(...flat.attributes.normal.array);
    for (let i = 0; i < flat.attributes.position.count; i++) {
      color.push(...tint);
      kind.push(type);
    }
  }
  add(new CylinderGeometry(0.014, 0.014, 0.83, 7).rotateX(Math.PI / 2), shaft, [0.41, 0.21, 0.076]);
  add(new CylinderGeometry(0, 0.044, 0.16, 5).rotateX(Math.PI / 2).translate(0, 0, 0.47), shaft, [0.66, 0.65, 0.58]);
  for (let i = 0; i < 3; i++) {
    add(
      new BoxGeometry(0.009, 0.069, 0.17).translate(0, 0.03, -0.33).rotateZ((i * Math.PI * 2) / 3),
      shaft,
      [0.87, 0.77, 0.56],
    );
  }
  add(new IcosahedronGeometry(1, 1), ball, [1, 1, 1]);
  for (let i = 0; i < 5; i++) {
    add(
      new CylinderGeometry(0, 0.36, 1, 4)
        .rotateX(Math.PI / 2)
        .translate(0, 0, 0.45)
        .rotateY(i * Math.PI * 0.4),
      blade,
      STEEL,
    );
  }
  add(new CylinderGeometry(0.015, 0.015, 1.7, 7).rotateX(Math.PI / 2).translate(0, 0, -0.15), spear, WOOD);
  add(new CylinderGeometry(0, 0.035, 0.24, 4).rotateX(Math.PI / 2).translate(0, 0, 0.82), spear, STEEL);
  add(new BoxGeometry(0.014, 0.06, 0.62).translate(0, 0, 0.2), sword, STEEL);
  add(new CylinderGeometry(0, 0.03, 0.14, 4).rotateX(Math.PI / 2).translate(0, 0, 0.58), sword, STEEL);
  add(new BoxGeometry(0.03, 0.2, 0.035).translate(0, 0, -0.12), sword, [0.62, 0.5, 0.26]);
  add(new BoxGeometry(0.03, 0.035, 0.18).translate(0, 0, -0.22), sword, WOOD);
  add(new CylinderGeometry(0.02, 0.02, 0.85, 6).rotateX(Math.PI / 2), axe, WOOD);
  add(
    new CylinderGeometry(0.17, 0.05, 0.2, 4, 1)
      .scale(1, 1, 0.12)
      .rotateY(Math.PI / 2)
      .translate(0, 0.12, 0.33),
    axe,
    STEEL,
  );
  add(new CylinderGeometry(0.022, 0.022, 0.7, 6).rotateX(Math.PI / 2).translate(0, 0, -0.08), mace, WOOD);
  add(new IcosahedronGeometry(0.11, 0).translate(0, 0, 0.32), mace, [0.42, 0.42, 0.43]);
  const g = new BufferGeometry();
  g.setAttribute('position', new Float32BufferAttribute(p, 3));
  g.setAttribute('normal', new Float32BufferAttribute(n, 3));
  g.setAttribute('albedo', new Float32BufferAttribute(color, 3));
  g.setAttribute('shape', new Float32BufferAttribute(kind, 1));
  return g;
}
const vs = `
attribute float shape;
attribute vec3 albedo;
uniform vec3 sunView;
uniform float daylight;
varying vec4 tint;
varying float z;
void main() {
  float age = clock - aStart.w;
  if (expired(age)) return;
  if (shape != aTint.w) {
    gl_Position = vec4(2,2,2,1);
    return;
  }
  float k = min(1.0, age / aStyle.x);
  vec3 d = aMotion.xyz;
  vec3 p = aStart.xyz + d * k;
  p.y += aStyle.y * k * (1.0 - k);
  d.y += aStyle.y * (1.0 - 2.0 * k);
  vec3 axis = normalize(d + 1e-6);
  vec3 side = normalize(cross(vec3(0,1,0), axis));
  mat3 basis = mat3(side, cross(axis,side), axis);
  if (shape == 3.0) {
    float angle = age * 47.0;
    basis *= mat3(cos(angle),0,sin(angle),0,1,0,-sin(angle),0,cos(angle));
  } else if (shape > 4.5) {
    float angle = age * 17.0;
    basis *= mat3(1,0,0,0,cos(angle),sin(angle),0,-sin(angle),cos(angle));
  }
  vec3 scale = vec3(aStyle.z);
  float farScale = clamp(distance(cameraPosition,p) / 21.0, 1.0, 3.6);
  scale.xy *= farScale;
  scale.z *= min(1.5, farScale);
  if (shape == 3.0) scale.y *= .23;
  vec3 c = (viewMatrix * vec4(p + basis * (position * scale),1)).xyz;
  vec3 n = normalize(mat3(viewMatrix) * basis * (normal / scale));
  float diffuse = max(0.0, dot(n,sunView));
  float glint = pow(max(0.0,dot(n,normalize(sunView - normalize(c)))),23.0);
  tint.rgb = albedo * aTint.rgb * ((.39 + 1.34 * diffuse) * daylight + 1.6 * glint);
  tint.a = 1.0 - smoothstep(max(aStyle.x, aMotion.w - .56), aMotion.w + .001, age);
  z = -c.z;
  gl_Position = projectionMatrix * vec4(c,1);
}
`;
const fs = `
varying vec4 tint;
varying float z;
void main() {
  if (-surface().z < z) discard;
  gl_FragColor = vec4(tint.rgb * tint.a, tint.a);
}
`;
export function models(uniforms) {
  return new Batch(uniforms, geometry(), 256, 2, vs, fs);
}
