import { BackSide, BoxGeometry } from 'three';
import { Batch, noise } from './batch.js';

/** How many lie on a battlefield at most; the oldest give way. */
const MOST = 2048;

const vary = `
flat varying vec4 origin, shape, ink;
`;

// Placed by Bursts.stain: aMotion.xyz = where it was flung (its length: how far it is drawn out), aStyle.y = seconds in
// which it spreads.
const vs =
  vary +
  `
void main() {
  float age = clock - aStart.w;
  if (expired(age)) return;
  float r = aStyle.x, far = length(aMotion.xz);
  origin = vec4(aStart.xyz, r);
  shape = vec4(far > .01 ? aMotion.xz / far * (1.0 + far) : vec2(1, 0), age, aMore.w);
  float reach = aStyle.y > 0.0 ? .22 + .78 * (1.0 - exp(-3.0 * age / aStyle.y)) : 1.0;
  ink = vec4(aTint.rgb, reach * min(1.0, 8.0 * (1.0 - age / aMotion.w)));
  vec3 box = vec3(r * (1.0 + far), .4 + .4 * r, r * (1.0 + far));
  gl_Position = projectionMatrix * viewMatrix * vec4(aStart.xyz + box * position, 1);
}
`;

const fs =
  vary +
  noise +
  `
uniform mat4 uCW;
uniform sampler2D picture;
uniform vec3 sunView;
uniform float daylight;

/** Drops that fell beside it: one at most in every little square, the smaller the farther out. */
float drops(vec2 q, float seed) {
  vec2 cell = floor(q * 4.6);
  float size = hash(cell + seed) * .46 * (1.0 - smoothstep(.55, 1.0, length(q)));
  vec2 middle = .3 + .4 * vec2(hash(cell + seed + 7.0), hash(cell + seed + 13.0));
  return size < .1 ? 0.0 : 1.0 - smoothstep(size * .7, size, length(q * 4.6 - cell - middle));
}

void main() {
  vec3 eye = surface(), p = (uCW * vec4(eye, 1)).xyz - origin.xyz;
  float far = length(shape.xy), age = shape.z, seed = shape.w * 61.0;
  vec2 way = shape.xy / far;
  vec2 q = vec2(dot(p.xz, way) / far, dot(p.xz, vec2(-way.y, way.x))) / origin.w;
  float low = 1.0 - smoothstep(.05, .24, p.y);
  if (length(q) > 1.0 || p.y < -1.2 || low < .01) discard;
  float n = fbm(q * 1.7 + seed), fine = fbm(q * 6.1 + seed);
  float d = length(q) * 1.2 + (n - .5) * 1.4 + (fine - .5) * .55;
  float edge = .74 * ink.a, soft = .035 + fwidth(d);
  float cover = max(1.0 - smoothstep(edge - soft, edge + soft, d), drops(q, seed) * step(.6, ink.a));
  if (cover < .01) discard;
  // a thin film lets the ground through, in the middle it is deep and dark
  float deep = smoothstep(edge, edge - .5, d);
  vec3 ground = min(texture2D(picture, gl_FragCoord.xy * pixel).rgb, vec3(.9));
  float lit = daylight * (.3 + 1.3 * min(.45, dot(ground, vec3(.3, .5, .2))));
  vec3 dry = ink.rgb * mix(vec3(1), vec3(.45, .6, .65), smoothstep(8.0, 75.0, age));
  vec3 film = dot(ground, vec3(.4, .5, .1)) * (.02 + .45 * ink.rgb / max(ink.r, max(ink.g, ink.b)));
  vec3 c = mix(film, dry * lit * 2.0, .2 + .7 * deep);
  // while it is fresh the sky and the sun are seen in it
  vec3 up = normalize((viewMatrix * vec4(0, 1, 0, 0)).xyz + (vec3(n, fine, 1.0 - n) - .5) * .32);
  vec3 to = -normalize(eye);
  float fresh = (1.0 - smoothstep(10.0, 60.0, age)) * smoothstep(.0, .3, deep);
  float sky = pow(1.0 - max(0.0, dot(up, to)), 5.0) * .05 + .003;
  float sun = pow(max(0.0, dot(up, normalize(to + sunView))), 90.0) * .8;
  c += vec3(1.0, .93, .9) * daylight * fresh * (sky + sun);
  gl_FragColor = vec4(c, 1) * cover * low * (.8 + .16 * deep);
}
`;

/** What was spilt on the ground, on top of everything flat and on the feet of those who stand in it. */
export function stains(uniforms) {
  return new Batch(uniforms, new BoxGeometry(2, 2, 2), MOST, 0, vs, fs, { side: BackSide });
}
