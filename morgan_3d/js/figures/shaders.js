import { INJURED, INJURED_AFAR } from './injuryshader.js';

/** Shader parts of the figures. A copy is described by three attributes: iPlace, iPose, iWear (crowd.js writes them). */

/**
 * The movement: rows of the picture of poses (poses.js) instead of joints. iPlace: place and direction; iPose: two rows,
 * the share of the second, the visible share; iWear: colour, and in one number the size, + 2 when the cloth is dyed in
 * this colour, + 4 for each of seven steps of what covers it, + 32 for its kind (COATS in crowd.js), + 256 for its parts
 * (parts.js): a bit for each that is missing, or 64 and the number of the only one there is. When the share of the second
 * row is below 0, that part flies and iPose.y tells how far it has turned over.
 */
export const POSE = /* glsl */ `
attribute vec4 iPlace, iPose, iWear;
attribute vec4 skinIndex, skinWeight;
uniform highp sampler2D tPose;
const int PARTS = 6;
/** The joints behind those of the body are the two hands (poses.js). */
const float HANDS = 2.0;
uniform vec4 uPart[ 16 ], uCut[ PARTS + 1 ], uMass[ PARTS + 1 ];
varying float vShow, vDyed;
varying vec3 vTint;
/** How much covers it, what, and 1 where it was cut. */
varying vec3 vCoat;
vec4 gRow0, gRow1, gRow2, gIndex, gWeight;
vec2 gTurn;
int gPart;
bool gClosed, gLoose, gFlies;

/** What belongs to the other side of the cut is drawn together to one point, which closes the wound. */
bool isOf( int part ) {
  float share = 0.0;
  for ( int i = 0; i < 4; i ++ ) {
    int j = int( skinIndex[ i ] + .5 );
    if ( j < 64 && ( int( uPart[ j / 4 ][ j % 4 ] + .5 ) >> ( part - 1 ) & 1 ) == 1 ) share += skinWeight[ i ];
  }
  return share >= .5;
}
void divide( float parts ) {
  int code = int( parts + .5 );
  gLoose = code > 64;
  gFlies = gLoose && iPose.z < 0.0;
  gClosed = false;
  if ( code == 0 ) return;
  if ( gLoose ) gClosed = ! isOf( gPart = code - 64 );
  else for ( int part = PARTS; part > 0 && ! gClosed; part -- )
    if ( ( code >> ( part - 1 ) & 1 ) == 1 ) gClosed = isOf( gPart = part );
  if ( ! gClosed ) return;
  gIndex = vec4( uCut[ gPart ].w );
  gWeight = vec4( 1, 0, 0, 0 );
}

void joint( float index, float row, float weight ) {
  int x = int( index + .5 ) * 3, y = int( row );
  float next = fract( row );
  float a = weight * ( 1.0 - next ), b = weight * next;
  // the weights always add up to one: a share that is left out would pull the point towards the figure's feet
  if ( b < .02 ) { a = weight; b = 0.0; }
  gRow0 += texelFetch( tPose, ivec2( x, y ), 0 ) * a;
  gRow1 += texelFetch( tPose, ivec2( x + 1, y ), 0 ) * a;
  gRow2 += texelFetch( tPose, ivec2( x + 2, y ), 0 ) * a;
  if ( b == 0.0 ) return;
  gRow0 += texelFetch( tPose, ivec2( x, y + 1 ), 0 ) * b;
  gRow1 += texelFetch( tPose, ivec2( x + 1, y + 1 ), 0 ) * b;
  gRow2 += texelFetch( tPose, ivec2( x + 2, y + 1 ), 0 ) * b;
}
void posed( float row, float weight ) {
  for ( int i = 0; i < 4; i ++ ) if ( gWeight[ i ] > .004 ) joint( gIndex[ i ], row, weight * gWeight[ i ] );
}
/**
 * What a hand holds keeps its shape while one movement goes over into another: between two directions that are far from
 * each other the mean of both is too short, and a weapon that turns about its shaft would be flat for a moment.
 */
void stiffen() {
  float body = texelFetch( tPose, ivec2( textureSize( tPose, 0 ).x - 1, int( iPose.x ) ), 0 ).y;
  if ( gIndex.x < body || gIndex.x >= body + HANDS ) return;
  vec3 shaft = normalize( vec3( gRow0.y, gRow1.y, gRow2.y ) );
  vec3 side = vec3( gRow0.x, gRow1.x, gRow2.x );
  side -= shaft * dot( side, shaft );
  side /= max( length( side ), 1e-4 );
  vec3 front = cross( side, shaft );
  gRow0.xyz = vec3( side.x, shaft.x, front.x );
  gRow1.xyz = vec3( side.y, shaft.y, front.y );
  gRow2.xyz = vec3( side.z, shaft.z, front.z );
}
/** Whoever falls lies on his cloak: it does not go into the ground. What somebody holds keeps its shape. */
void lay( inout vec3 p ) {
  int row = int( iPose.z > .5 ? iPose.y : iPose.x );
  vec2 ground = texelFetch( tPose, ivec2( textureSize( tPose, 0 ).x - 1, row ), 0 ).xy;
  if ( gIndex.x < ground.y ) p.y = max( p.y, ground.x + .012 );
}
/** A part that flies turns over about its middle. */
vec3 tumbled( vec3 p, vec3 middle ) {
  vec2 t = vec2( sin( iPose.y ), cos( iPose.y ) );
  p -= middle;
  return vec3( p.x, p.y * t.y - p.z * t.x, p.z * t.y + p.y * t.x ) + middle;
}
vec3 middleOf( int part ) {
  int x = int( uCut[ part ].w + .5 ) * 3, y = int( iPose.x );
  vec4 m = vec4( uMass[ part ].xyz, 1 );
  return vec3( dot( texelFetch( tPose, ivec2( x, y ), 0 ), m ), dot( texelFetch( tPose, ivec2( x + 1, y ), 0 ), m ),
    dot( texelFetch( tPose, ivec2( x + 2, y ), 0 ), m ) );
}
vec3 turned( vec3 p ) {
  return vec3( p.x * gTurn.y + p.z * gTurn.x, p.y, p.z * gTurn.y - p.x * gTurn.x );
}`;

const POSE_BASE = /* glsl */ `
gRow0 = gRow1 = gRow2 = vec4( 0.0 );
gIndex = skinIndex;
gWeight = skinWeight;
divide( floor( iWear.w / 256.0 ) );
vCoat = vec3( mod( floor( iWear.w / 4.0 ), 8.0 ) / 7.0, mod( floor( iWear.w / 32.0 ), 8.0 ), gClosed ? 1.0 : 0.0 );
posed( iPose.x, 1.0 - max( iPose.z, 0.0 ) );
if ( iPose.z > .002 ) {
  posed( iPose.y, iPose.z );
  stiffen();
}
gTurn = vec2( sin( iPlace.w ), cos( iPlace.w ) );
vShow = iPose.w;
vDyed = mod( floor( iWear.w / 2.0 ), 2.0 );
vTint = iWear.rgb;`;

const POSE_NORMAL = /* glsl */ `
objectNormal = vec3(
  dot( gRow0.xyz, objectNormal ), dot( gRow1.xyz, objectNormal ), dot( gRow2.xyz, objectNormal ) );
if ( gFlies ) objectNormal = tumbled( objectNormal, vec3( 0 ) );
objectNormal = turned( objectNormal );`;

const POSE_PLACE = /* glsl */ `
{
  vec4 p = vec4( gClosed ? uCut[ gPart ].xyz : transformed, 1.0 );
  transformed = vec3( dot( gRow0, p ), dot( gRow1, p ), dot( gRow2, p ) );
  if ( gFlies ) transformed = tumbled( transformed, middleOf( gPart ) );
  else lay( transformed );
  transformed = turned( transformed * mod( iWear.w, 2.0 ) ) + iPlace.xyz;
}`;

/** Visible share of a copy as a pattern of points: s > 0 shows that share, s < 0 what a partner with 1 + s leaves free. */
export const SHOW = /* glsl */ `
void show( float s ) {
  if ( s >= 1.0 || s <= -1.0 ) return;
  float p = fract( 52.9829189 * fract( dot( floor( gl_FragCoord.xy ), vec2( .06711056, .00583715 ) ) ) );
  if ( s >= 0.0 ? p >= s : p < 1.0 + s ) discard;
}`;

/** Soft light from the viewer, so that squads stay readable against the sun (uFill), and light on faces (uLamp). */
const HELP = /* glsl */ `
{
  float facing = max( dot( normal, normalize( vViewPosition ) ), 0.0 );
  float away = smoothstep( 4.0, 46.0, length( vViewPosition ) );
  outgoingLight += diffuseColor.rgb * uFill * away * ( 1.0 - .6 * metalnessFactor ) * ( .25 + .75 * facing );
  float lit = .22 + .78 * max( dot( normal, vec3( -.50, .52, .69 ) ), 0.0 );
  outgoingLight += diffuseColor.rgb * vec3( 1.0, .93, .84 ) * uLamp * uFill * lit;
}`;

/** Cloth dyed in the colour of the copy, or shaded with it; COATED = share of the point that is no skin. */
const DYE = /* glsl */ `
{
  float bright = dot( diffuseColor.rgb, vec3( .2126, .7152, .0722 ) );
  vec3 dyed = vTint * ( .25 + 1.9 * bright );
  diffuseColor.rgb = mix( diffuseColor.rgb * mix( vec3( 1.0 ), vTint, COATED ), dyed, vDyed * ( COATED ) );
}`;

/**
 * What covers somebody (COATS in crowd.js): the blood of effects/gore.js, red or dark, embers, the soot they leave, frost
 * and acid. Where he was cut there are flesh and bone.
 */
const INK = /* glsl */ `
const float DARK = 1.0, EMBERS = 2.0, SOOT = 3.0, FROST = 4.0, ACID = 5.0;
bool isCoat( float kind ) { return abs( vCoat.y - kind ) < .5; }
vec3 inkOf() {
  return isCoat( FROST ) ? vec3( .50, .62, .70 ) : isCoat( ACID ) ? vec3( .045, .085, .008 )
    : isCoat( EMBERS ) || isCoat( SOOT ) ? vec3( .008, .007, .0065 ) : isCoat( DARK ) ? vec3( .013, .005, .004 )
    : vec3( .055, .0018, .0014 );
}`;

/** Where he was cut the surface looks along the cut, not where the skin looked its points come from. */
const CUT = /* glsl */ `
{
  vec3 across = cross( dFdx( vViewPosition ), dFdy( vViewPosition ) );
  float open = smoothstep( .01, .12, vCoat.z );
  if ( open > 0.0 ) normal = normalize( mix( normal, normalize( across ), open ) );
}`;
/** Blood in blots, wet and dark; whatever else covers a body spreads until nothing of it is left free. */
const COAT = /* glsl */ `
if ( vCoat.x + vCoat.z > .01 ) {
  float n = blots( vRest * vec3( 8.0, 4.5, 8.0 ) ) * .55 + blots( vRest * vec3( 27.0, 15.0, 27.0 ) ) * .45;
  float raw = smoothstep( .01, .12, vCoat.z ), on = step( .01, vCoat.x ), fine = blots( vRest * 41.0 );
  if ( vCoat.y < 1.5 ) {
    float wet = max( smoothstep( -.03, .15, n - mix( .82, .50, vCoat.x ) ) * on, raw );
    diffuseColor.rgb *= mix( vec3( 1.0 ), vec3( .8, .22, .2 ), wet );
    diffuseColor.rgb = mix( diffuseColor.rgb, inkOf() * ( .55 + .9 * fine ), wet * wet * .92 );
    diffuseColor.rgb = mix( diffuseColor.rgb, vec3( .42, .33, .22 ), smoothstep( .74, .80, vCoat.z ) );
    metalnessFactor *= 1.0 - .85 * wet;
    roughnessFactor = mix( roughnessFactor, .42, wet * wet );
  } else {
    float edge = n - mix( .86, .06, vCoat.x ), over = max( smoothstep( -.05, .11, edge ) * on, raw );
    bool isRough = isCoat( EMBERS ) || isCoat( SOOT );
    diffuseColor.rgb = mix( diffuseColor.rgb, inkOf() * ( .45 + 1.1 * fine ), over * ( isRough ? .96 : .84 ) );
    metalnessFactor *= 1.0 - .8 * over;
    roughnessFactor = mix( roughnessFactor, isRough ? .93 : .28, over );
    if ( isCoat( EMBERS ) ) {
      float rim = smoothstep( -.09, .02, edge ) * smoothstep( .16, .03, edge ) * on;
      float veins = smoothstep( .10, .02, abs( blots( vRest * vec3( 21.0, 13.0, 21.0 ) ) - .5 ) ) * over;
      totalEmissiveRadiance += vec3( 2.4, .42, .035 ) * ( rim + .55 * veins * fine );
    }
  }
}`;
const BLOTS = /* glsl */ `
float speck( vec3 p ) {
  p = fract( p * vec3( .1031, .1030, .0973 ) );
  p += dot( p, p.yxz + 33.33 );
  return fract( ( p.x + p.y ) * p.z );
}
float blots( vec3 p ) {
  vec3 i = floor( p ), f = p - i;
  f *= f * ( 3.0 - 2.0 * f );
  vec4 a = vec4( speck( i ), speck( i + vec3( 1, 0, 0 ) ), speck( i + vec3( 0, 1, 0 ) ), speck( i + vec3( 1, 1, 0 ) ) );
  i.z += 1.0;
  vec4 b = vec4( speck( i ), speck( i + vec3( 1, 0, 0 ) ), speck( i + vec3( 0, 1, 0 ) ), speck( i + vec3( 1, 1, 0 ) ) );
  a = mix( a, b, f.z );
  return mix( mix( a.x, a.y, f.x ), mix( a.z, a.w, f.x ), f.y );
}`;
/** Further away there is only a shade of it. */
const COATED_AFAR = /* glsl */ `
{
  float over = max( vCoat.x * ( vCoat.y < 1.5 ? .4 : .9 ), smoothstep( .01, .12, vCoat.z ) );
  diffuseColor.rgb = mix( diffuseColor.rgb, inkOf(), over );
  metalnessFactor *= 1.0 - over;
  if ( isCoat( EMBERS ) ) totalEmissiveRadiance += vec3( 1.1, .20, .016 ) * vCoat.x * ( 1.0 - .6 * vCoat.x );
}`;

/** Fire: what is warm and bright in the picture shines by itself, yellow where one looks into the flame, red at its rim. */
const FIRE = /* glsl */ `
{
  float hot = smoothstep( .06, .50, diffuseColor.r - diffuseColor.b );
  float core = max( dot( normal, normalize( vViewPosition ) ), 0.0 );
  vec3 deep = pow( diffuseColor.rgb, vec3( 1.0, 1.35, 1.7 ) );
  vec3 flame = mix( vec3( .85, .055, .003 ), vec3( 1.7, .62, .035 ), core * core * smoothstep( .1, .7, diffuseColor.r ) );
  totalEmissiveRadiance += mix( deep * .3, flame, hot * hot );
  diffuseColor.rgb = deep * .35;
  metalnessFactor = 0.0;
  roughnessFactor = .9;
}`;

/** Light of the open sky where the point stands. */
const OPEN = /* glsl */ `
gVis = min( landVis( vWorld.xz ), vec3( 1.6 ) );
gSpecVis = min( gVis.g, 1.0 );`;

/** Fine relief of mail, weave, grain and pores, laid on in the rest pose from three sides. */
const RELIEF = /* glsl */ `
uniform sampler2D tRelief;
vec2 gSlope = vec2( 0.0 );
vec3 side( vec2 u, vec2 a, vec2 b, vec4 pick ) {
  return vec3(
    dot( textureGrad( tRelief, u, a, b ), pick ),
    dot( textureGrad( tRelief, u + a, a, b ), pick ),
    dot( textureGrad( tRelief, u + b, a, b ), pick ) );
}
vec3 relief( vec3 p, vec3 dx, vec3 dy, vec3 share, float size, vec4 pick ) {
  vec3 sum = vec3( 0.0 );
  p /= size; dx /= size; dy /= size;
  if ( share.x > .04 ) sum += share.x * side( p.zy, dx.zy, dy.zy, pick );
  if ( share.y > .04 ) sum += share.y * side( p.xz, dx.xz, dy.xz, pick );
  if ( share.z > .04 ) sum += share.z * side( p.xy, dx.xy, dy.xy, pick );
  return sum;
}`;

/** vKind: how much of the point is mail, cloth, leather, skin. */
const KINDS = /* glsl */ `
{
  vec3 dx = dFdx( vRest ), dy = dFdy( vRest ), share = pow( abs( normalize( vRestNormal ) ), vec3( 5.0 ) );
  share /= share.x + share.y + share.z;
  float fine = length( dx ) + length( dy );
  float most = max( max( vKind.x, vKind.y ), max( vKind.z, vKind.w ) );
  if ( most > .1 ) {
    vec4 pick = vKind.x == most ? vec4( 1, 0, 0, 0 ) : vKind.y == most ? vec4( 0, 1, 0, 0 )
      : vKind.z == most ? vec4( 0, 0, 1, 0 ) : vec4( 0, 0, 0, 1 );
    float size = dot( pick, vec4( .096, .068, .100, .040 ) );
    float height = dot( pick, vec4( .0030, .0008, .0011, .0003 ) ) * most;
    vec3 r = relief( vRest, dx, dy, share, size, pick );
    gSkin = vKind.w;
    gSlope = ( r.yz - r.x ) * height;
    if ( vKind.x == most ) {
      float bright = dot( diffuseColor.rgb, vec3( .2126, .7152, .0722 ) );
      float ring = mix( smoothstep( .18, .50, r.x ), .70, smoothstep( .004, .014, fine ) );
      vec3 steel = mix( vec3( .10 ), vec3( .30, .285, .265 ), smoothstep( .02, .30, bright ) ) * ( .45 + .75 * r.x );
      diffuseColor.rgb = mix( diffuseColor.rgb, mix( vec3( .018, .016, .014 ), steel, ring ), vKind.x );
      metalnessFactor = mix( metalnessFactor, ring, vKind.x );
      roughnessFactor = mix( roughnessFactor, mix( .40, .56, smoothstep( .003, .012, fine ) ), vKind.x );
    } else {
      float v = r.x - .5;
      diffuseColor.rgb *= 1.0 + v * dot( pick, vec4( 0.0, .60, .35, .16 ) ) * most;
      roughnessFactor = clamp( roughnessFactor + dot( pick, vec4( 0.0, .06, - v * .25 - .08, - .06 ) ), .3, 1.0 );
    }
  }
}`;

const SLOPE = /* glsl */ `
{
  vec3 sx = dFdx( - vViewPosition ), sy = dFdy( - vViewPosition );
  vec3 r1 = cross( sy, normal ), r2 = cross( normal, sx );
  float det = dot( sx, r1 ) * faceDirection;
  normal = normalize( abs( det ) * normal - sign( det ) * ( gSlope.x * r1 + gSlope.y * r2 ) );
}`;

/** Strands of hair: the round head shines, not the single cards the strands are painted on. */
const HAIR_NORMAL = /* glsl */ `
vec3 objectNormal = normalize( mix( normal, normalize( position - vec3( 0.0, 1.58, .01 ) ), .78 ) );`;
const HAIR = /* glsl */ `
{
  float k = smoothstep( .010, .110, dot( diffuseColor.rgb, vec3( .3, .6, .1 ) ) );
  diffuseColor.rgb = mix( vec3( .022, .0082, .0050 ), vec3( .068, .0230, .0115 ), k );
  diffuseColor.rgb *= mix( .55, 1.0, smoothstep( 1.47, 1.62, vRest.y ) );
  gThrough = diffuseColor.rgb * vec3( .8, .45, .3 );
  vec3 n = normalize( vNormal ), down = - viewMatrix[ 1 ].xyz;
  gStrand = normalize( down - n * dot( down, n ) + 1e-5 );
  gStrand = normalize( gStrand + n * ( k - .5 ) * .30 );
}`;

/**
 * Who is hidden behind a wall or a hill is seen through it as a pale shape in the colour of his side (vTint). It is drawn
 * after the land and before the figures, wherever the land is nearer; grass and stones at his feet hide nobody.
 */
export const VEIL = {
  vertexShader: /* glsl */ `
${POSE}
const float NEARER = 1.4;
varying float vRim;
void main() {
  vec3 transformed = position, objectNormal = normal;
  ${POSE_BASE}
  ${POSE_NORMAL}
  ${POSE_PLACE}
  vec4 seen = viewMatrix * vec4( transformed, 1.0 );
  vec4 nearer = projectionMatrix * vec4( seen.xy, min( seen.z + NEARER, -.2 ), 1.0 );
  gl_Position = projectionMatrix * seen;
  gl_Position.z = nearer.z / nearer.w * gl_Position.w;
  vRim = 1.0 - abs( dot( normalize( mat3( viewMatrix ) * objectNormal ), normalize( seen.xyz ) ) );
}`,
  fragmentShader: /* glsl */ `
varying vec3 vTint;
varying float vRim;
void main() {
  gl_FragColor = vec4( vTint, .26 + .5 * min( 1.0, vRim * vRim ) );
}`,
};

const after = (code, chunk, more) => code.replace(chunk, `${chunk}\n${more}`);
const before = (code, chunk, more) => code.replace(chunk, `${more}\n${chunk}`);
const chunk = (name) => `#include <${name}>`;

/**
 * Puts the copy into its pose and place. `form`: the uniforms tPose (poses.js), uPart, uCut and uMass (parts.js); `help`:
 * with the light that makes it readable, for what is seen.
 */
export function pose(shader, form, { shared, help = true }) {
  Object.assign(shader.uniforms, form);
  shader.vertexShader = after(shader.vertexShader, chunk('common'), POSE)
    .replace(chunk('skinbase_vertex'), POSE_BASE)
    .replace(chunk('skinnormal_vertex'), POSE_NORMAL)
    .replace(chunk('skinning_vertex'), POSE_PLACE);
  if (!help) return;
  Object.assign(shader.uniforms, { uFill: shared.uFill, uLamp: shared.uLamp });
  const declare = 'varying float vShow, vDyed;\nvarying vec3 vTint, vCoat;\nuniform float uFill, uLamp;' + INK;
  // rain and snow lie on the land, not on who walks through them
  let fragment = '#define DRY\n' + after(shader.fragmentShader, chunk('common'), declare + SHOW);
  fragment = before(fragment, chunk('opaque_fragment'), HELP);
  // at the end: points dropped earlier would spoil the slopes their neighbours are shaded with
  shader.fragmentShader = after(fragment, chunk('dithering_fragment'), 'show( vShow );');
}

/** Gives the point its place on the land and the light of the sky there. */
function stand(shader, { shared, VIS }, vertex, declare) {
  Object.assign(shader.uniforms, { uVis: shared.uVis, uVisBox: shared.uVisBox, uVisOn: shared.uVisOn });
  const place = 'vWorld = ( modelMatrix * vec4( transformed, 1.0 ) ).xyz;';
  shader.vertexShader = after(shader.vertexShader, chunk('common'), `varying vec3 vWorld;\n${declare.vertex}`);
  shader.vertexShader = after(shader.vertexShader, chunk('project_vertex'), place + vertex);
  shader.fragmentShader = after(
    shader.fragmentShader,
    chunk('common'),
    `varying vec3 vWorld;\n${declare.fragment}${VIS}`,
  );
}

/**
 * Mail, cloth, leather and skin (vKind) and the hair of a figure near the eye; without `kinds` a thing in its hand or a
 * flame. Without `mail` what its file calls so is skin. `marks`: uniforms of its wounds (injuries.js), or null.
 */
export function cloth(shader, light, { relief, kinds, mail, hair, burns, marks }) {
  const varyings = 'varying vec3 vRest, vRestNormal;\nvarying vec4 vKind;\n';
  const kind = mail ? '_kind' : kinds ? 'vec4( 0.0, _kind.yz, _kind.x + _kind.w )' : 'vec4( 0.0 )';
  const wounds = marks ? INJURED : null;
  stand(shader, light, `vRest = position; vRestNormal = normal; vKind = ${kind};${wounds?.place ?? ''}`, {
    vertex: varyings + (kinds ? 'attribute vec4 _kind;' : '') + (wounds?.vertex ?? ''),
    fragment: varyings + BLOTS + (kinds ? RELIEF : '') + (wounds?.fragment ?? ''),
  });
  Object.assign(shader.uniforms, { tRelief: { value: relief }, uGore: light.shared.uGore }, marks);
  const calm = /* glsl */ `
  diffuseColor.rgb = mix( vec3( dot( diffuseColor.rgb, vec3( .2126, .7152, .0722 ) ) ), diffuseColor.rgb, .84 );`;
  let fragment = after(shader.fragmentShader, chunk('color_fragment'), calm + OPEN);
  if (hair) {
    shader.vertexShader = shader.vertexShader.replace(chunk('beginnormal_vertex'), HAIR_NORMAL);
    fragment = after(fragment, chunk('metalnessmap_fragment'), HAIR).replace(
      chunk('normal_fragment_begin'),
      'const float faceDirection = 1.0;\nvec3 normal = normalize( vNormal );\nvec3 nonPerturbedNormal = normal;',
    );
  } else if (kinds) {
    fragment = after(fragment, chunk('metalnessmap_fragment'), KINDS + (wounds?.lay ?? ''));
    if (wounds) fragment = after(fragment, chunk('dithering_fragment'), wounds.drop);
    fragment = after(fragment, chunk('normal_fragment_maps'), SLOPE);
  }
  const coated = kinds && !hair ? '1.0 - max( vKind.z, vKind.w )' : '0.0';
  const last = DYE.replaceAll('COATED', coated) + (burns ? FIRE : CUT + COAT);
  shader.fragmentShader = before(fragment, chunk('lights_physical_fragment'), last);
}

/** Figures further away have their colours in the points: _surf = metal, roughness, share of the body that is dyed. */
export function points(shader, light, { burns, marks }) {
  const varyings = 'centroid varying vec4 vPoint;\ncentroid varying vec2 vSurface;\n';
  const wounds = marks ? INJURED_AFAR : null;
  const own = 'vPoint = vec4( color.rgb * color.rgb, _surf.z ); vSurface = _surf.xy;';
  stand(shader, light, own + (wounds?.place ?? ''), {
    vertex: varyings + 'attribute vec4 color;\nattribute vec3 _surf;' + (wounds?.vertex ?? ''),
    fragment: varyings + (wounds?.fragment ?? ''),
  });
  Object.assign(shader.uniforms, { uGore: light.shared.uGore }, marks);
  const fragment = shader.fragmentShader
    .replace(chunk('map_fragment'), 'diffuseColor.rgb = vPoint.rgb;' + OPEN)
    .replace(chunk('roughnessmap_fragment'), 'float roughnessFactor = vSurface.y;')
    .replace(chunk('metalnessmap_fragment'), 'float metalnessFactor = metalness * vSurface.x;');
  const last = DYE.replaceAll('COATED', 'vPoint.a') + (burns ? FIRE : (wounds?.lay ?? '') + CUT + COATED_AFAR);
  shader.fragmentShader = before(fragment, chunk('lights_physical_fragment'), last);
}
