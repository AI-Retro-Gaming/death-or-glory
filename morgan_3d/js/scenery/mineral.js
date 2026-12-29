import * as THREE from 'three';

const vertexShader = `
#ifdef PAVEMENT
  uniform mat4 directionalShadowMatrix[3];
  varying vec3 vShadow[3];
#endif
attribute vec3 tone;
centroid varying vec3 vP, vN, vTone;
void main() {
  #ifdef PAVEMENT
    for (int i = 0; i < 3; i++) vShadow[i] = (directionalShadowMatrix[i] * vec4(position, 1.)).xyz;
  #endif
  vTone = tone;
  vP = position;
  vN = normal;
  gl_Position = projectionMatrix * viewMatrix * vec4(position, 1.);
}
`;

const common = `
centroid varying vec3 vP, vN, vTone;
uniform sampler2D uVis, source;
uniform float uTime, detail;
uniform vec4 uVisBox;
float grain(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3. - 2. * f);
  vec4 h = fract(sin(dot(i, vec2(1., 57.)) + vec4(0., 1., 57., 58.)) * 4375.85);
  return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

vec3 lightRock(vec3 c, vec3 n, float wet) {
  vec3 eye = normalize(cameraPosition - vP);
  vec3 ray = normalize(vec3(-.47, .73, -.48));
  vec2 uv = (vP.xz - uVisBox.xy) / (uVisBox.zw - uVisBox.xy);
  vec2 grid = uv * vec2(textureSize(source, 0));
  vec4 lamp = texture2D(source, uv) * 255.;
  vec2 delta = (lamp.xy - 128.) / 15. - .5 * (fract(grid) - .5);
  vec3 D = vec3(delta.x, lamp.z * .01 - vP.y, delta.y);
  float d2 = dot(D, D);
  vec3 L = D * inversesqrt(.001 + d2);
  bool hot = lamp.w < 1.5;
  bool blue = lamp.w < 2.5;
  float radius = hot ? 64. : blue ? 25. : 13.;
  float attenuation = max(0., 1. - d2 / radius);
  float pulse = .95 + .05 * sin(uTime * 9. + vP.x + delta.x);
  float power = hot ? 4.6 * pulse : blue ? 1.58 : .73;
  vec3 hue = hot ? vec3(1., .305, .06) : blue ? vec3(.067, .55, 1.) : vec3(.08, 1., .55);
  vec3 local = hue * (power * attenuation * attenuation / (.85 + d2));
  float diffuse = .23 + .88 * max(0., dot(n, L));
  float highlight = pow(max(0., dot(n, normalize(L + eye))), 44.);
  float key = max(0., dot(n, ray));
  float rim = max(0., dot(n, vec3(.65, .1, .74)));
  float gloss = max(0., dot(n, normalize(ray + eye)));
  vec3 fill = vec3(.042, .056, .074) + vec3(.068, .08, .094) * rim;
  vec3 light = fill + vec3(.18, .23, .29) * key + local * diffuse;
  vec3 sheen = vec3(.14, .21, .26) * wet * pow(gloss, 26.);
  sheen += local * highlight * wet * .72;
  float haze = smoothstep(12., 65., distance(cameraPosition, vP)) * max(0., 1. - vP.y * .36);
  return (c * light + sheen + vec3(.006, .013, .019) * haze) * vTone.x;
}
`;

const faces = `
uniform sampler2D strata, strataBump, basalt, basaltBump;
vec3 projectRock(sampler2D photo, sampler2D relief, vec3 p, vec3 w, out vec3 slope) {
  vec3 c = texture2D(photo, p.zy).rgb * w.x + texture2D(photo, p.xz).rgb * w.y
    + texture2D(photo, p.xy).rgb * w.z;
  vec2 a = texture2D(relief, p.zy).rg * 2. - 1.;
  vec2 b = texture2D(relief, p.xz).rg * 2. - 1.;
  vec2 d = texture2D(relief, p.xy).rg * 2. - 1.;
  slope = vec3(0., a.y, a.x) * w.x + vec3(b.x, 0., b.y) * w.y + vec3(d, 0.) * w.z;
  return c;
}
void main() {
  vec3 face = normalize(cross(dFdx(vP), dFdy(vP)));
  vec3 n = normalize(mix(vN, face, .46));
  vec3 w = n * n;
  w *= w;
  w /= max(.001, dot(w, vec3(1.)));
  vec3 a, b;
  vec3 p = vP;
  p.y += p.x * .065 + p.z * .09;
  vec3 lime = projectRock(strata, strataBump, p * .22, w, a);
  vec3 dark = lime;
  b = a;
  if (detail > .25) dark = projectRock(basalt, basaltBump, p * .32, w, b);
  float t = smoothstep(-.35, .32, vTone.y + .36 * (grain(p.xy + p.z) - .5));
  vec3 c = mix(dark * vec3(.64, .69, .74), lime * vec3(1.12, 1., .86), t);
  vec3 bump = mix(b, a, t);
  n = normalize(n + (bump - dot(bump, n) * n) * 1.4);
  c = mix(c, vec3(.77, .72, .61) * (.67 + .61 * lime.r), vTone.z);
  vec3 colour = lightRock(c * c, n, .44 + vTone.z * .51);
  gl_FragColor = vec4(vTone.x < .006 ? vec3(.001, .002, .003) : clamp(colour, 0., 1.5), 1.);
}
`;

const ground = `
uniform highp sampler2DShadow directionalShadowMap[3];
varying vec3 vShadow[3];
bool inside(vec3 p) {
  return all(lessThan(abs(p - .5), vec3(.495)));
}
float shadow() {
  vec3 bias = vec3(0., 0., .00038);
  if (inside(vShadow[0])) return texture(directionalShadowMap[0], vShadow[0] - bias);
  if (inside(vShadow[1])) return texture(directionalShadowMap[1], vShadow[1] - bias);
  if (inside(vShadow[2])) return texture(directionalShadowMap[2], vShadow[2] - bias);
  return 1.;
}
uniform mat4 projection;
uniform sampler2D tMirror;
uniform vec2 uFilled;
uniform sampler2D gravel, gravelBump, slab, slabBump;
void main() {
  vec2 p = vP.xz;
  float cloud = grain(p * .114);
  vec2 q = mat2(.8, .6, -.6, .8) * p;
  vec2 uv = q * .21 + .031 * vec2(grain(p * .81), grain(p * .92));
  vec3 stone = texture2D(slab, uv).rgb;
  vec3 grit = texture2D(gravel, p * .44).rgb;
  vec3 a = texture2D(slabBump, uv).rgb;
  vec3 b = texture2D(gravelBump, p * .44).rgb;
  float silt = smoothstep(.42, .75, .55 * grain(p * .45) + cloud * .45 + (b.z - a.z) * .41);
  vec3 c = mix(stone * vec3(.94, 1., 1.02), grit * vec3(1.09, 1.06, 1.), silt);
  vec2 slope = mix(mat2(.8, -.6, .6, .8) * (a.xy - .5), b.xy - .5, silt);
  float wet = smoothstep(.24, .76, grain(q * .32) + (.5 - a.z) * .52);
  vec3 n = normalize(vec3(slope.x * 1.25, 1., slope.y * 1.25));
  vec3 shade = lightRock(c * c * (1.04 - .36 * wet) * (.74 + .43 * cloud), n, wet * .23);
  shade *= .56 + .44 * shadow();
  vec2 warp = vec2(grain(p * .82) - .5, grain(q * .71) - .5);
  vec2 field = (p + warp * 1.03 - uVisBox.xy) / (uVisBox.zw - uVisBox.xy);
  float basin = texture2D(uVis, field).a;
  float height = mix(a.z, b.z, silt);
  float bed = .43 * (height - .5) + .31 * (c.r - .5);
  float pebbles = grain(q * 2.4) * .6 + grain(p * 6.1) * .4;
  float pool = basin - bed + .29 * (pebbles - .5) + .22 * warp.x;
  pool *= smoothstep(.01, .22, basin);
  float depth = smoothstep(.27, 1.05, pool);
  float sheet = grain(q * .52 + warp * .4) * .56 + .44 * grain(p * .19) - bed;
  float puddle = smoothstep(.708, .757, sheet);
  float cover = max(puddle, smoothstep(.235, .293, pool));
  vec3 view = normalize(cameraPosition - vP);
  float fresnel = pow(1. - max(0., view.y), 3.);
  vec3 mirror = vec3(.026, .038, .047);
  if (detail > 0. && cover > .001) {
    vec4 ref = projection * vec4(p.x, 0., p.y, 1.);
    vec2 wave = .002 * warp + .0006 * sin(q * 24. + uTime);
    vec2 texel = ref.xy / ref.w + wave + .0025 * slope;
    mirror += textureLod(tMirror, clamp(texel, .002, .998) * uFilled, 0.).rgb;
  }
  vec2 refraction = p - view.xz * (.12 + .5 * depth) + .027 * warp;
  vec3 shelf = detail > .75 ? texture2D(gravel, refraction * .32).rgb : grit;
  float shelfLight = (1. - depth) * smoothstep(.19, .41, pool);
  vec3 water = mix(shade * .49, vec3(.001, .006, .012), depth);
  water += shelf * shelf * vec3(.065, .15, .135) * shelfLight;
  float vent = grain(refraction * .86) * .75 + .25 * grain(q * 2.7);
  water += vec3(.001, .063, .061) * depth * (.12 + 1.74 * vent * vent);
  water += mirror * (.46 + fresnel * .46 + depth * .12);
  float lip = 1. - smoothstep(.0, .052, abs(pool - .28));
  water += vec3(.046, .07, .071) * lip * pebbles;
  shade *= 1. - .46 * smoothstep(.08, .24, pool);
  gl_FragColor = vec4(mix(shade, water, cover), 1.);
}
`;

/** Triplanar stone and horizontal, worn bedrock share the same lighting. */
export function caveMaterial(uniforms, floor) {
  return new THREE.ShaderMaterial({
    vertexShader,
    uniforms: floor ? { ...THREE.UniformsUtils.clone(THREE.UniformsLib.lights), ...uniforms } : uniforms,
    lights: floor,
    defines: floor ? { PAVEMENT: 1 } : {},
    fragmentShader: common + (floor ? ground : faces),
  });
}
