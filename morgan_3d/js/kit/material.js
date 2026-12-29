import * as T from 'three';

const VIS = `
uniform sampler2D uVis;
uniform vec4 uVisBox;
uniform float uVisOn;
vec3 landVis(vec2 p) {
  vec2 uv = (p - uVisBox.xy) / max(vec2(.01), uVisBox.zw - uVisBox.xy);
  vec3 sky = texture2D(uVis, uv).rgb;
  vec2 e = smoothstep(vec2(0.), vec2(.06), min(uv, 1. - uv));
  sky = sky * sky * 4. / vec3(.7742, 1.0215, 1.4516) * .85 + .15;
  return mix(vec3(1.), sky, uVisOn * e.x * e.y);
}
`;

const vary = `
varying vec3 vPlace;
varying vec3 vTile;
varying vec3 vFade;
`;

const traits = `
vec4 traits = getBatchingColor(getIndirectIndex(gl_DrawID));
vPlace = (modelMatrix * batchingMatrix * vec4(position, 1.)).xyz;
vColor = vec4(color.rgb * traits.r, 1.);
vTile = vec3(uv, floor(color.a * 16. + .5) - 1.);
vec3 offset = vPlace - batchingMatrix[3].xyz;
float front = dot(offset.xz, normalize(cameraPosition.xz - vPlace.xz + .0001));
float trim = traits.b > .5 ? 1. : offset.y + min(0., front) * .85;
vFade = vec3(traits.a, traits.g, trim);
`;

const surface = `
float kind = floor(vTile.z + .5); // between the corners the number is not quite whole
vec3 coord = vec3(vTile.xy, min(kind, 3.));
vec3 baseTint = texture(tColor, coord).rgb;
vec3 relief = texture(tRelief, coord).rgb;
float grain = sin(dot(vPlace.xz, vec2(.67, .38)) + vPlace.y * .3);
if (kind > 6.5) {
  diffuseColor.rgb = texture(tPaint, vec3(vTile.xy, kind - 7.)).rgb * vColor.b;
} else if (kind < 3.5) {
  float gain = kind == 3. ? 2.86 : kind == 2. ? 1.45 : 1.12;
  diffuseColor.rgb *= baseTint * (gain + grain * .11);
} else if (kind < 4.5) {
  diffuseColor.rgb *= .81 + baseTint.r * .7;
}
if (kind < .5) {
  float dirt = .41 + grain * .19 + .11 * sin(dot(vPlace.xz, vec2(5.21, 4.73)));
  float moss = 1. - smoothstep(-.21, dirt, vPlace.y + (baseTint.g - .19) * 1.8);
  diffuseColor.rgb *= mix(vec3(1.), vec3(.42, .52, .22), moss);
}
// where the ceiling has been taken off, the tops of the walls are dark
if (uCut > 0. && vPlace.y > 2.4) {
  vec3 face = normalize(cross(dFdx(vPlace), dFdy(vPlace)));
  diffuseColor.rgb *= mix(1., .1, smoothstep(.6, .9, abs(face.y)));
}
`;

const finish = `
float p = fract(52.9829189 * fract(dot(floor(gl_FragCoord.xy), vec2(.06711056, .00583715))));
float s = vFade.x;
if (s >= 0. ? p >= s : p < 1. + s) discard;
if (fract(p * 17.) < vFade.y * smoothstep(.18, .46, vFade.z)) discard;
`;

function arrayTexture(data, size, count, color) {
  const texture = new T.DataArrayTexture(data, size, size, count);
  if (color) texture.colorSpace = T.SRGBColorSpace;
  texture.wrapS = texture.wrapT = T.RepeatWrapping;
  texture.magFilter = T.LinearFilter;
  texture.minFilter = T.LinearMipmapLinearFilter;
  texture.generateMipmaps = true;
  texture.anisotropy = 4;
  texture.needsUpdate = true;
  return texture;
}

async function atlas(url, color) {
  const image = await new T.ImageLoader().loadAsync(url);
  const size = image.width / 2;
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  const data = new Uint8Array(size * size * 16);
  for (let i = 0; i < 4; i++) {
    ctx.drawImage(image, -(i % 2) * size, -(i >> 1) * size);
    data.set(ctx.getImageData(0, 0, size, size).data, size * size * i * 4);
  }
  return arrayTexture(data, size, 4, color);
}

/** Load the shared stone, oak, clay and straw layers and bind the stage uniforms. */
export async function finishMaterial(root, shared = {}) {
  const [color, relief] = await Promise.all([atlas(root + 'color.webp', true), atlas(root + 'relief.webp', false)]);
  const mat = new T.MeshStandardMaterial({ vertexColors: true });
  const size = 1024;
  let paint = arrayTexture(new Uint8Array(4), 1, 1, true);
  const tPaint = { value: paint };
  mat.loadPaint = async (name, layer) => {
    const image = await new T.ImageLoader().loadAsync(root + name + '.webp');
    if (paint.image.width === 1) {
      paint.dispose();
      paint = arrayTexture(new Uint8Array(size * size * 4 * 8), size, 8, true);
      paint.wrapS = paint.wrapT = T.ClampToEdgeWrapping;
      tPaint.value = paint;
    }
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = size;
    const ctx = canvas.getContext('2d');
    ctx.drawImage(image, 0, 0);
    const data = ctx.getImageData(0, 0, size, size).data;
    paint.image.data.set(data, layer * data.length);
    paint.addLayerUpdate(layer);
    paint.needsUpdate = true;
  };
  const sky = T.ShaderChunk.common.includes('gVis') && shared.uVis;
  mat.userData.cut = { value: 0 };
  mat.onBeforeCompile = (shader) => {
    Object.assign(shader.uniforms, shared, {
      uCut: mat.userData.cut,
      tPaint,
      tColor: { value: color },
      tRelief: { value: relief },
    });
    shader.vertexShader =
      vary +
      shader.vertexShader
        .replace('#include <color_vertex>', '')
        .replace('#include <batching_vertex>', '#include <batching_vertex>\n' + traits);
    shader.fragmentShader =
      vary +
      (sky ? VIS : '') +
      `
uniform float uCut;
uniform highp sampler2DArray tPaint;
uniform highp sampler2DArray tColor;
uniform highp sampler2DArray tRelief;
` +
      shader.fragmentShader
        .replace(
          '#include <normalmap_pars_fragment>',
          `
#define USE_NORMALMAP_TANGENTSPACE
#include <normalmap_pars_fragment>
#undef USE_NORMALMAP_TANGENTSPACE
`,
        )
        .replace(
          '#include <color_fragment>',
          '#include <color_fragment>\n' +
            surface +
            (sky
              ? `
gVis = mix(landVis(vPlace.xz), vec3(1.), smoothstep(0., 5., vPlace.y));
gSpecVis = min(1., gVis.g);
`
              : ''),
        )
        .replace(
          '#include <normal_fragment_maps>',
          `
mat3 basis = getTangentFrame(-vViewPosition, normal, coord.xy);
if (kind < 3.5) {
  vec2 delta = (relief.rg - .5) * vec2(1.55, -1.55);
  normal = normalize(basis * vec3(delta, 1.));
  roughnessFactor = clamp(relief.b, .48, 1.);
} else if (kind > 6.5) {
  roughnessFactor = clamp(vColor.r / max(.01, vColor.b), .31, .96);
  metalnessFactor = clamp(vColor.g / max(.01, vColor.b), 0., .85);
} else if (kind == 5.) {
  metalnessFactor = .62;
  roughnessFactor = .47;
} else if (kind == 6.) {
  totalEmissiveRadiance += vColor.rgb * 4.;
}
`,
        )
        .replace('#include <dithering_fragment>', finish);
  };
  mat.addEventListener('dispose', () => {
    color.dispose();
    relief.dispose();
    paint.dispose();
  });
  return mat;
}
