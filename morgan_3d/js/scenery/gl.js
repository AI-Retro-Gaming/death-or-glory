import * as THREE from 'three';
import { skyUniforms } from './sky.js';

export const WATER_Y = -1.15;
/** Allocate an independent set of uniform wrappers for a view. */
export function uniforms() {
  const uSun = { value: new THREE.Vector3(0, 1, 0) };
  return {
    uTime: { value: 0 },
    uVis: { value: null },
    uVisBox: { value: new THREE.Vector4() },
    uVisOn: { value: 0 },
    uEye: { value: new THREE.Vector3() },
    uZoom: { value: 1 },
    uSun,
    /** How strongly plants are moved: 1 = a mild breeze. */
    uWind: { value: 1 },
    uSkyLight: { value: new THREE.Vector3() },
    sky: skyUniforms(uSun),
    uFill: { value: 0 },
    uLamp: { value: 0 },
    /** 1: blood may be seen on the wounded. */
    uGore: { value: 0 },
  };
}
export const shared = uniforms();
/** Nothing in the picture is brighter than this; paper is 1. */
const BRIGHTEST = 40;

/**
 * At the rim of a triangle a colour is worked out for a place beside it, where it may fall below zero or grow without
 * end. One such point would lie in the picture as a dark or glaring spot, as wide as the glow around it.
 */
function boundColours(C) {
  for (const part of ['color_pars_vertex', 'color_pars_fragment'])
    C[part] = C[part].replaceAll('varying vec', 'centroid varying vec');
  C.opaque_fragment = `outgoingLight = min(max(vec3(0.0), outgoingLight), vec3(${BRIGHTEST.toFixed(1)}));
${C.opaque_fragment}`;
}

// changes to the engine's shader parts: one sun with three shadow maps, sky light shaded by the baked picture,
// light through leaves
/** Install shared sky, cascade and transmission lighting once before compiling materials. */
export function patchEngine() {
  const C = THREE.ShaderChunk;
  if (C.common.includes('vec3 gThrough')) return;
  boundColours(C);
  C.common += `
vec3 gVis = vec3(1.0);
float gSpecVis = 1.0;
float gSun = 1.0;
vec3 gThrough = vec3(0.0);
float gSkin = 0.0;
vec3 gStrand = vec3(0.0, 1.0, 0.0);
`;
  const a = C.lights_fragment_begin.indexOf('#if ( NUM_DIR_LIGHTS > 0 ) && defined( RE_Direct )'),
    b = C.lights_fragment_begin.indexOf('#if ( NUM_RECT_AREA_LIGHTS > 0 )');
  if (a < 0 || b < 0) throw new Error('light loop not found');
  C.lights_physical_pars_fragment += /* glsl */ `
#if defined(STANDARD) && NUM_DIR_LIGHTS > 1
float patches(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  vec4 h = fract(sin(vec4(0.0, 1.0, 57.0, 58.0) + dot(i, vec2(1.0, 57.0))) * 4375.85);
  return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}
// what fell from the sky: rain darkens things, makes them shine and stands in pools, snow lies on what points upwards
void fallen(inout PhysicalMaterial m, float wet, float snow, float up, vec3 at) {
  float pool = wet * smoothstep(.50, .64, patches(at.xz * .29) * .65 + patches(at.xz * 1.1) * .35)
    * smoothstep(.95, .99, up);
  float dark = (1.0 - .36 * wet * (1.0 - m.metalness)) * (1.0 - .45 * pool);
  m.diffuseColor *= dark;
  m.diffuseContribution *= dark;
  m.roughness = mix(mix(m.roughness, max(.22, m.roughness * .55), wet), .07, pool);
  float cover = min(1.0, snow * 1.25) * smoothstep(.40, .74, up + (patches(at.xz * .8) - .5) * .4);
  vec3 white = vec3(.70, .75, .83);
  m.diffuseColor = mix(m.diffuseColor, white, cover);
  m.diffuseContribution = mix(m.diffuseContribution, white, cover);
  m.metalness *= 1.0 - cover;
  m.specularColorBlended = mix(m.specularColorBlended, vec3(.03), cover);
  m.roughness = mix(m.roughness, .85, cover);
}
#endif
`;
  C.lights_fragment_begin =
    /* glsl */ `
#if defined(STANDARD) && NUM_DIR_LIGHTS > 1 && !defined(DRY)
{
  // the second light carries no light but the weather: how wet, how much snow, height of the water (light.js)
  vec3 weather = directionalLights[1].color;
  if (weather.x + weather.y > 0.0) {
    vec3 at = cameraPosition - (vec4(vViewPosition, 0.0) * viewMatrix).xyz;
    if (at.y > weather.z) fallen(material, weather.x, weather.y, dot(normal, viewMatrix[1].xyz), at);
  }
}
#endif
` +
    C.lights_fragment_begin.slice(0, a) +
    /* glsl */ `
#if (NUM_DIR_LIGHTS > 0) && defined(RE_Direct)
getDirectionalLightInfo(directionalLights[0], directLight);
#if defined(USE_SHADOWMAP) && NUM_DIR_LIGHT_SHADOWS == 3
if (receiveShadow) {
  vec3 c0 = vDirectionalShadowCoord[0].xyz, c1 = vDirectionalShadowCoord[1].xyz,
    c2 = vDirectionalShadowCoord[2].xyz;
  vec3 e = vec3(cascadeEdge(c0), cascadeEdge(c1), cascadeEdge(c2));
  if (directionalLightShadows[1].shadowRadius <= 0.0) e = vec3(step(.0001, e.x), 0.0, 0.0);
  // the wide maps rest: the first one holds the whole picture
  float s = 1.0, done = 0.0;
  if (e.x > 0.0) {
    s = sunShadow(directionalShadowMap[0], directionalLightShadows[0].shadowMapSize,
      directionalLightShadows[0].shadowBias, c0, mix(clamp(directionalLightShadows[1].shadowRadius
      / directionalLightShadows[0].shadowRadius, 1.0, 3.5), 1.0, e.x)) * e.x;
    done = e.x;
  }
  if (done < 1.0 && e.y > 0.0) {
    float w = e.y * (1.0 - done);
    s = (done > 0.0 ? s : 0.0) + sunShadow(directionalShadowMap[1], directionalLightShadows[1].shadowMapSize,
      directionalLightShadows[1].shadowBias, c1, mix(clamp(directionalLightShadows[2].shadowRadius
      / directionalLightShadows[1].shadowRadius, 1.0, 3.5), 1.0, e.y)) * w;
    done += w;
  }
  if (done < 1.0 && e.z > 0.0) {
    float w = e.z * (1.0 - done);
    s = (done > 0.0 ? s : 0.0) + sunShadow(directionalShadowMap[2], directionalLightShadows[2].shadowMapSize,
      directionalLightShadows[2].shadowBias, c2, 1.0) * w;
    done += w;
  }
  gSun *= done > 0.0 ? s + 1.0 - done : 1.0;
}
#endif
directLight.color *= gSun;
RE_Direct(directLight, geometryPosition, geometryNormal, geometryViewDir, geometryClearcoatNormal, material,
  reflectedLight);
#ifdef SKIN
{
  // light wanders through skin and comes out redder past the edge of the shadow
  float nl = dot(geometryNormal, directLight.direction);
  vec3 w = vec3(.40, .15, .08), soft = max(vec3(0.0), (nl + w) / ((1.0 + w) * (1.0 + w)) - saturate(nl));
  reflectedLight.directDiffuse += directLight.color * material.diffuseColor * RECIPROCAL_PI * soft * gSkin;
}
#endif
#ifdef HAIR
{
  // light on strands: a pale shine and, further down, a wider one in the colour of the hair
  vec3 T = gStrand, L_ = directLight.direction, Hh = normalize(L_ + geometryViewDir);
  float nl = dot(geometryNormal, L_), tl = dot(T, L_), a = dot(normalize(T + geometryNormal * .16), Hh),
    b = dot(normalize(T - geometryNormal * .20), Hh), lit = saturate(nl * .8 + .2);
  reflectedLight.directDiffuse = directLight.color * material.diffuseColor * RECIPROCAL_PI * lit * (.35
    + .65 * sqrt(max(0.0, 1.0 - tl * tl)));
  reflectedLight.directSpecular = directLight.color * lit * (vec3(.012, .010, .008) * pow(max(0.0, 1.0 - a
    * a), 90.0) + material.diffuseColor * .75 * pow(max(0.0, 1.0 - b * b), 18.0));
}
#endif
#ifdef THROUGH
{
  float back = saturate(dot(- geometryNormal, directLight.direction) * .6 + .4),
    look = pow(saturate(dot(- directLight.direction, geometryViewDir)), 5.0);
  reflectedLight.directDiffuse += directLight.color * gThrough * RECIPROCAL_PI * (back * .55 + look * 1.6);
  reflectedLight.directSpecular *= .22;
}
#endif
#endif
` +
    C.lights_fragment_begin.slice(b);
  C.shadowmap_pars_fragment += /* glsl */ `
#if defined(USE_SHADOWMAP) && NUM_DIR_LIGHT_SHADOWS == 3
float cascadeEdge(vec3 c) {
  vec2 d = min(c.xy, 1.0 - c.xy);
  float e = min(d.x, d.y);
  return c.z > 1.0 || c.z < 0.0 ? 0.0 : smoothstep(0.004, 0.16, e);
}
float sunShadow(sampler2DShadow map, vec2 size, float bias, vec3 c, float wide) {
  float phi = interleavedGradientNoise(gl_FragCoord.xy) * PI2, s = 0.0;
  vec2 r = SOFT * wide / size;
  for (int i = 0; i < 9; i ++) s += texture(map, vec3(c.xy + vogelDiskSample(i, 9, phi) * r, c.z + bias));
  return s / 9.0;
}
#endif
`.replace('SOFT', 'vec2( 2.1 )');
  C.lights_fragment_maps += `
#if defined(RE_IndirectDiffuse)
irradiance *= gVis;
#endif
#if defined(RE_IndirectSpecular)
radiance *= gSpecVis;
#endif
`;
}
// baked sky visibility and bounce light over the land; for things standing on it
export const VIS = /* glsl */ `
uniform sampler2D uVis;
uniform vec4 uVisBox;
uniform float uVisOn;
vec3 openSky(vec3 v) {
  return v * v * 4.0 / vec3(.7742, 1.0215, 1.4516) * .85 + .15;
}
vec3 landVis(vec2 p) {
  vec2 u = (p - uVisBox.xy) / (uVisBox.zw - uVisBox.xy);
  vec3 v = texture2D(uVis, u).rgb;
  vec2 e = smoothstep(vec2(0.0), vec2(.06), min(u, 1.0 - u));
  return mix(vec3(1.0), openSky(v), uVisOn * e.x * e.y);
}
vec3 landAround(vec2 p) {
  vec3 m = vec3(0.0);
  for (int i = 0; i < 6; i ++) {
    float a = float(i) * 1.0472;
    m = max(m, max(landVis(p + vec2(cos(a), sin(a)) * .8), landVis(p + vec2(sin(a), cos(a)) * 2.4)));
  }
  return m;
}
`; // what stands on the land hides the spot below it: take the light of the open ground around
export const NOISE = /* glsl */ `
float h21(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * .1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}
vec2 h22(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
  q += dot(q, q.yzx + 33.33);
  return fract((q.xx + q.yz) * q.zy);
}
float vnoise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
float gust(vec2 p, float t) {
  vec2 w = vec2(.78, .62);
  return vnoise(p * .11 - w * t * .42) * .65 + vnoise(p * .37 - w * t * .9) * .35;
}
`;
