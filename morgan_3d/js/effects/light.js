import { BackSide, BoxGeometry, OneFactor } from 'three';
import { Batch } from './batch.js';

const varying = `
flat varying vec3 center, radiance;
flat varying float radius;
`;
const vs =
  varying +
  `
void main() {
  float t = clock - aStart.w;
  if (expired(t)) return;
  float k = t / aMotion.w;
  vec3 at = aStart.xyz + k * aMotion.xyz;
  at.y += aStyle.z * k * (1.0 - k);
  vec2 side = vec2(-aMotion.z, aMotion.x);
  at.xz += side * (4.0 * k * (1.0 - k) * aMore.z / max(length(side), .001));
  center = (viewMatrix * vec4(at, 1)).xyz;
  radius = aStyle.x;
  float decay = pow(1.0 - k, aStyle.y);
  float flicker = 1.0 - aStyle.w * (.5 + .5 * sin(39.0 * t + aMore.w * 91.0));
  radiance = aTint.rgb * (smoothstep(0.0, .028, t) * decay * flicker * aMore.x);
  gl_Position = projectionMatrix * vec4(center + position * radius, 1);
}
`;
const fs =
  varying +
  `
uniform sampler2D picture;
uniform float daylight;
void main() {
  vec3 p = surface(), delta = center - p;
  vec3 n = normalize(cross(dFdx(p), dFdy(p)));
  float d2 = dot(delta, delta);
  float fall = max(0.0, 1.0 - d2 / (radius * radius));
  float diffuse = .28 + .72 * max(0.0, dot(n, delta) * inversesqrt(.01 + d2));
  vec3 base = min(texture2D(picture, gl_FragCoord.xy * pixel).rgb, vec3(.85));
  vec3 lit = (mix(.113, .024, daylight) + base) * radiance * (diffuse * fall * fall / (1.0 + d2 * .21));
  gl_FragColor = vec4(lit, 0);
}
`;

export function lights(uniforms) {
  return new Batch(uniforms, new BoxGeometry(2, 2, 2), 1024, 1, vs, fs, { side: BackSide, blendDst: OneFactor });
}
