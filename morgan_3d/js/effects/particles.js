import { PlaneGeometry } from 'three';
import { Batch, noise } from './batch.js';

export const smoke = 0,
  fire = 1,
  spark = 2,
  ice = 3,
  glow = 4,
  spray = 5,
  star = 6,
  bolt = 7,
  debris = 8,
  beam = 9,
  ring = 10,
  foam = 11,
  link = 12,
  column = 13,
  comet = 14,
  gore = 15,
  splat = 16;

const vary = `
varying vec2 coord, spin;
varying float distanceZ;
flat varying vec4 ink, style;
flat varying vec2 timePair;
`;

const vs =
  vary +
  `
void main() {
  float age = clock - aStart.w;
  if (expired(age)) return;
  float k = age / aMotion.w, kind = aTint.w;
  timePair = vec2(age, k);
  ink = vec4(aTint.rgb, aMore.x);
  style = vec4(kind, aMore.y, aMore.w, aMore.z);
  coord = position.xy;
  float theta = aMore.z * age + aMore.w * 6.2832;
  spin = vec2(cos(theta), sin(theta));
  float s = mix(aStyle.x, aStyle.y, kind <= 1.0 || kind == 16.0 ? sqrt(k) : k);
  vec3 c;
  if (kind == 14.0) {
    vec3 d = aMotion.xyz;
    vec2 side = vec2(-d.z, d.x) / max(.001, length(d.xz));
    vec3 curve = vec3(side.x, 0, side.y) * (4.0 * aStyle.w);
    curve.y = aStyle.z;
    vec3 p = aStart.xyz + d * k + curve * k * (1.0 - k);
    c = (viewMatrix * vec4(p, 1)).xyz;
    vec3 v = mat3(viewMatrix) * (d + curve * (1.0 - 2.0 * k));
    vec2 axis = normalize(v.xy + 1e-5);
    float tail = min(aStyle.y, length(v.xy) * min(k, .094));
    c.xy += axis * (coord.x * aStyle.x + min(coord.x, 0.0) * tail);
    c.xy += vec2(-axis.y, axis.x) * coord.y * aStyle.x;
  } else if (kind == 7.0 || kind == 9.0 || kind == 13.0) {
    vec3 a = (viewMatrix * vec4(aStart.xyz, 1)).xyz;
    vec3 b = a + mat3(viewMatrix) * aMotion.xyz;
    vec2 d = normalize(b.xy * -a.z + a.xy * b.z + 1e-6);
    c = coord.x < 0.0 ? a : b;
    c.xy += vec2(-d.y, d.x) * coord.y * s + d * coord.x * s * .18;
  } else {
    float drag = aStyle.z, speed = exp(-drag * age);
    vec3 p = aStart.xyz + aMotion.xyz * (drag > .001 ? (1.0 - speed) / drag : age);
    p.y += .5 * aStyle.w * age * age;
    if (kind >= 10.0 && kind < 13.0) {
      p.xz += vec2(coord.x, -coord.y) * s;
      if (kind == 12.0) p.y += .26 * dot(spin, coord);
    }
    c = (viewMatrix * vec4(p, 1)).xyz;
    if (kind == 2.0 || kind == 3.0 || kind == 5.0 || kind == 15.0) {
      vec3 v = aMotion.xyz * speed;
      v.y += aStyle.w * age;
      vec2 w = (mat3(viewMatrix) * v).xy;
      float stretch = kind == 5.0 ? .013 : kind == 15.0 ? .011 : .031;
      float len = min(length(w) * stretch, 1.55);
      vec2 d = normalize(w + 1e-5);
      s = max(s, -c.z * .00065);
      if (kind == 15.0) s = max(s / (1.0 + .3 * len / s), -c.z * .0004); // what is drawn out gets thin
      c.xy += d * coord.x * (s + len) + vec2(-d.y, d.x) * coord.y * s;
    } else if (kind < 10.0 || kind == 16.0) {
      c.xy += coord * s;
      c.z += s * .26;
    }
  }
  distanceZ = -c.z;
  gl_Position = projectionMatrix * vec4(c, 1);
}
`;

const fs =
  vary +
  noise +
  `
uniform vec3 sunView;
uniform float daylight;

float pulse(float k) {
  return smoothstep(0.0, .12, k) * (1.0 - smoothstep(.52, 1.0, k));
}

void main() {
  float kind = style.x, seed = style.z, age = timePair.x, k = timePair.y;
  float r = length(coord), a = 0.0;
  float gap = -surface().z - distanceZ;
  bool fog = kind <= 1.0 || kind == 4.0;
  float soft = fog ? clamp(gap / (kind == 0.0 ? .78 : .46), 0.0, 1.0) : smoothstep(-.055, .025, gap);
  bool roundSprite = kind <= 1.0 || kind == 16.0 || kind == 4.0 || kind == 5.0 || kind == 6.0 || kind == 11.0;
  if (soft <= .001 || (roundSprite && r >= 1.0)) discard;
  vec2 t = mat2(spin.x, spin.y, -spin.y, spin.x) * coord;
  vec3 c = ink.rgb;
  float edge = 1.0 - smoothstep(.73, 1.0, r);
  if (kind == 14.0) {
    float width = 1.0 + .72 * min(0.0, coord.x);
    float radius = length(vec2(coord.x, coord.y / width));
    a = exp(-radius * radius * 3.1) * (1.0 - smoothstep(.66, 1.0, radius));
    a *= smoothstep(0.0, .035, k);
    c += vec3(.7, 1.1, 1.3) * a;
  } else if (kind == 0.0) {
    float n = fbm(t * 1.83 + seed * 40.0 + vec2(0, age * .32));
    float d = 1.0 - r + (n - .5) * 1.1;
    a = edge * smoothstep(.02, .69, d) * pulse(k);
    vec3 normal = normalize(vec3(coord + (n - .5) * .52, .62));
    float scatter = max(0.0, dot(normal, sunView));
    c *= (.48 + scatter * .86 + (n - .5) * .38) * daylight;
    c += vec3(.38,.11,.023) * max(0.0, style.y) * (1.0 - k) * (1.0 - coord.y);
  } else if (kind == 1.0) {
    vec2 p = coord * vec2(2.82, 1.46) + seed * 41.0 - vec2(0, age * 3.4);
    p.x += .51 * sin(coord.y * 3.3 - age * 7.0 + seed * 11.0);
    r = length(coord * vec2(1.26 + .32 * coord.y, 1.0));
    float n = fbm(p + fbm(p * 1.6 + age) * .7);
    float d = .95 - r + (n - .5) * 1.46 - k * .46;
    a = edge * smoothstep(.03, .46, d) * smoothstep(0.0, .065, k) * (1.0 - smoothstep(.36, 1.0, k));
    float heat = d * 1.18 - k * .71;
    c *= mix(vec3(.65,.041,.005), vec3(3.0,.62,.055), smoothstep(-.08,.54,heat));
    c += vec3(1.92,1.98,.85) * smoothstep(.43, .95, heat);
  } else if (kind == 2.0 || kind == 3.0) {
    float d = abs(coord.y) + max(0.0, abs(coord.x) - .56) * 2.26;
    a = (1.0 - smoothstep(.08, 1.0, d)) * (1.0 - k * k * k);
    if (kind == 3.0) {
      a = (1.0 - smoothstep(.48, 1.0, d)) * smoothstep(0.0, .06, k);
      c *= .57 + .62 * step(0.0, coord.y);
    }
  } else if (kind == 4.0) {
    a = exp(-r * r * 4.0) * edge * smoothstep(0.0,.07,k) * (1.0 - smoothstep(.16,1.0,k));
  } else if (kind == 5.0 || kind == 11.0) {
    float n = fbm(t * (kind == 5.0 ? 2.8 : 6.0) + seed * 53.0 + age);
    a = edge * smoothstep(.3,.76,1.0 - r + (n - .5) * 1.33) * pulse(k);
    c *= (.52 + .88 * n) * daylight;
  } else if (kind == 6.0) {
    float crossLight = .012 / (.012 + abs(t.x * t.y));
    a = edge * max(0.0, 1.0 - r) * crossLight * pulse(k) * (.78 + .22 * sin(age * 19.0 + seed * 43.0));
  } else if (kind == 7.0) {
    float l = max(0.0, 1.0 - abs(coord.y));
    a = (pow(l, 8.0) + pow(l, 2.2) * .18) * (1.0 - k) * (.7 + .3 * cos(age * 64.0));
    c = mix(c, vec3(max(c.r, max(c.g, c.b))), pow(l, 14.0));
  } else if (kind == 8.0) {
    // a splinter with three straight edges that turns over and over as it flies
    float broad = max(.3, abs(cos(age * 11.0 + seed * 40.0))), turn = seed * 6.28;
    vec2 q = t * vec2(1.0 + 1.1 * fract(seed * 7.3), 1.0 / broad);
    vec3 far = vec3(cos(turn), cos(turn + 1.9), cos(turn + 4.1)) * q.x + vec3(sin(turn), sin(turn + 1.9), sin(turn + 4.1)) * q.y;
    a = (1.0 - smoothstep(.36, .46, max(far.x, max(far.y, far.z)))) * (1.0 - smoothstep(.8, 1.0, k));
    c *= (.3 + .5 * broad + .3 * smoothstep(-.6, .7, coord.y)) * daylight;
  } else if (kind == 16.0) {
    // a splash bursts: threads and rags, torn more and more
    vec2 ray = t / max(r, .001);
    float thread = fbm(ray * 3.1 + seed * 57.0 + r * .35), rag = fbm(t * 4.6 + seed * 23.0);
    float d = thread * 1.15 + rag * .75 - r * .8 - k * k * .4;
    a = smoothstep(.37, .53, d) * (1.0 - smoothstep(.7, 1.0, k)) * edge;
    vec3 normal = normalize(vec3(coord + (rag - .5) * 1.4, .7));
    c *= (.5 + 1.0 * max(0.0, dot(normal, sunView))) * daylight;
  } else if (kind == 15.0) {
    // a wet lump: round, dark, with the light of the sun on it
    float n = fbm(t * 1.3 + seed * 37.0);
    a = 1.0 - smoothstep(.55, .95, r + (n - .5) * .5);
    vec3 normal = normalize(vec3(coord + (n - .5) * .7, sqrt(max(.04, 1.0 - r * r))));
    float shine = pow(max(0.0, dot(normal, normalize(sunView + vec3(0, 0, 1)))), 34.0);
    c = (c * (.55 + 1.1 * max(0.0, dot(normal, sunView))) + .16 * shine) * daylight;
  } else if (kind == 13.0) {
    float u = coord.x * .5 + .5;
    float band = exp(-8.0 * coord.y * coord.y) * (1.0 - smoothstep(.72, 1.0, abs(coord.y)));
    float rays = .62 + .38 * fbm(vec2(coord.y * 13.0 + seed * 62.0, age * 2.0 - u));
    a = band * rays * pulse(k) * (1.0 - smoothstep(.04, 1.0, u));
  } else if (kind == 9.0) {
    float n = fbm(coord * vec2(6, 2) + vec2(-age * 10.0, seed * 9.0));
    float l = 1.0 - abs(coord.y) + (n - .5) * .56;
    a = smoothstep(.09,.76,l) * pulse(k) * (1.0 - smoothstep(.92,1.0,abs(coord.x)));
    c *= mix(vec3(.86,.26,.06), vec3(2.0,1.33,.75), smoothstep(.4, 1.0, l));
  } else {
    float angle = atan(t.y, t.x);
    float w = max(.02, fwidth(r));
    float line = abs(r - .79);
    if (kind == 12.0) line = abs(length(vec2(fract(angle * 2.865) - .5, (r - .79) * 4.2)) - .38) * .26;
    a = (1.0 - smoothstep(0.0, w + .043, line) + .18 * exp(-line * 17.0)) * edge * pulse(k);
    a *= .77 + .23 * cos(angle * 3.0);
  }
  a *= ink.a * soft;
  gl_FragColor = vec4(c * a, a * (1.0 - style.y));
}
`;

export function particles(uniforms) {
  return new Batch(uniforms, new PlaneGeometry(2, 2), 16384, 3, vs, fs);
}
