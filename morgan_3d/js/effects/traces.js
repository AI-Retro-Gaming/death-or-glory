import { BackSide, BoxGeometry } from 'three';
import { Batch, noise } from './batch.js';
export const scorch = 0,
  frost = 1,
  trap = 2,
  wave = 3,
  heal = 4,
  stain = 5,
  dial = 6,
  wet = 7;
const vary = `
flat varying vec4 origin, description;
flat varying vec3 ink;
`;
const vs =
  vary +
  `
void main() {
  float t = clock - aStart.w;
  if (expired(t)) return;
  float r = aStyle.x;
  origin = vec4(aStart.xyz, r);
  float fade = min(1.0, 4.0 * (1.0 - t / aMotion.w)) * smoothstep(0.0, .09, t);
  description = vec4(aTint.w, t, aMore.x * fade, aMore.w * 34.0);
  ink = aTint.rgb;
  vec3 box = aStart.xyz + vec3(r * 1.18, 2.8, r * 1.18) * position;
  gl_Position = projectionMatrix * viewMatrix * vec4(box, 1);
}
`;
const fs =
  vary +
  noise +
  `
uniform mat4 uCW;
float stroke(float d, float w) {
  return 1.0 - smoothstep(.0, w, abs(d));
}
float seal(vec2 p, float r, float t, float w, bool clockFace) {
  float a = atan(p.y, p.x);
  float s = a * 1.90986;
  float marks = stroke(r - .95, w) + stroke(r - .74, w) * .7;
  if (clockFace) {
    float small = stroke(fract(s * 5.0 + .5) - .5, w * 9.0) * step(.86, r);
    float large = stroke(fract(s + .5) - .5, w * 2.5) * step(.77, r);
    marks += max(.52 * small, large) * step(r, .93);
    for (int i = 0; i < 2; ++i) {
      float h = float(i);
      float theta = 2.2 + h * 2.41 - (1.0 + 6.0 * h) * pow(max(0.0, 1.0 - t * 1.8), 2.0);
      vec2 axis = vec2(cos(theta), sin(theta));
      float along = dot(p, axis);
      marks += stroke(dot(p, vec2(-axis.y, axis.x)), w * 1.4) * step(-.11, along) * step(along, .46 + .24 * h);
    }
    return marks + stroke(r - .08, w);
  }
  s += t * .31;
  vec2 g = vec2((fract(s) - .5) * .44, r - .845);
  float rune = min(abs(g.x), abs(g.x + g.y * sign(hash(vec2(floor(s), 9)) - .5)));
  marks += stroke(rune, w) * step(max(abs(g.x), abs(g.y)), .064);
  for (int i = 0; i < 3; ++i) {
    float h = float(i) * 1.0472 - t * .42;
    marks += stroke(abs(dot(p, vec2(cos(h), sin(h)))) - .37, w) * step(r, .74) * .64;
  }
  return marks + stroke(r - .29, w);
}
void main() {
  vec3 p = (uCW * vec4(surface(), 1)).xyz - origin.xyz;
  vec2 q = p.xz / origin.w;
  float r = length(q), kind = description.x, t = description.y, keep = description.z;
  float w = .012 + min(.034, fwidth(r));
  float low = 1.0 - smoothstep(.23, .84, p.y);
  keep *= smoothstep(-2.7, -.61, p.y) * (1.0 - smoothstep(1.0, 1.17, r));
  if (kind != 1.0) keep *= low;
  if (keep < .001 || p.y > 2.45) discard;
  vec3 c = ink;
  float a, cover = 0.0;
  if (kind == 2.0 || kind == 6.0) {
    a = seal(q, r, t, w, kind == 6.0) * .82 + .052 * (1.0 - smoothstep(.6, 1.0, r));
  } else if (kind == 3.0) {
    a = stroke(r - (1.0 - exp(-t * 4.2)), .073) * .49;
  } else if (kind == 4.0) {
    a = (1.0 - smoothstep(.1, 1.0, r)) * (.14 + .47 * stroke(r - fract(t * .72), .089));
  } else {
    float n = fbm(p.xz * 1.12 + description.w);
    float f = fbm(p.xz * 4.8 + p.y * 2.7 + description.w);
    float d = r + (n - .5) * .74;
    a = (1.0 - smoothstep(.31, 1.0, d)) * (.53 + .41 * f);
    cover = 1.0;
    if (kind == 0.0) {
      float ember = smoothstep(.63,.83,f) * max(0.0, 1.0 - t * .38);
      c = vec3(.012,.010,.008) + vec3(2.7,.43,.027) * ember * (.65 + .35 * sin(t * 5.0 + f * 41.0));
    } else if (kind == 1.0) {
      float reach = min(1.0, t * 2.13);
      a = (1.0 - smoothstep(reach - .34, reach, d)) * (.11 + .56 * low);
      float crack = pow(1.0 - abs(f * 2.0 - 1.0), 12.0);
      c = vec3(.31,.57,.84) * (.52 + .61 * f + crack * .82);
    } else if (kind == 7.0) {
      c = vec3(.016,.041,.053) + smoothstep(.68,.78,f) * vec3(.17,.24,.3);
      a *= .72;
    }
  }
  gl_FragColor = vec4(c * a, a * cover) * keep;
}
`;
export function traces(uniforms) {
  return new Batch(uniforms, new BoxGeometry(2, 2, 2), 1024, 0, vs, fs, { side: BackSide });
}
