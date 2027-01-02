/** Shader parts for the wounds of a leader (injuries.js). iHurt, written by crowd.js: how many life points he has lost. */

/** So many places are there for wounds. */
export const HURTS = 14;

/**
 * Of a place: where it is, and with how many lost life points it appears; along and across it, each divided by half its
 * size there; whether there is skin right behind the clothes, and a number.
 */
const UNIFORMS = /* glsl */ `
const int HURTS = ${HURTS};
/** With so many more lost life points a wound is open as wide as it gets. */
const float WIDENS = 4.0;
uniform vec4 uHurtAt[ HURTS ], uHurtAlong[ HURTS ], uHurtAcross[ HURTS ];
uniform vec3 uFlesh, uBlood;
uniform float uGore;
float openness( int i ) {
  return sqrt( clamp( ( vHurt - uHurtAt[ i ].w + 1.0 ) / WIDENS, 0.0, 1.0 ) );
}`;

export const INJURED = {
  vertex: /* glsl */ `
attribute float iHurt;
varying float vHurt, vCloak;
/** The joints of his cloak. */
uniform vec2 uCloakOn;`,
  place: /* glsl */ `
vHurt = iHurt;
vCloak = 0.0;
for ( int i = 0; i < 4; i ++ )
  if ( skinIndex[ i ] == uCloakOn.x || skinIndex[ i ] == uCloakOn.y ) vCloak += skinWeight[ i ];`,

  /**
   * Near the eye: what covers the body is torn, mail bursts, plates are scratched; behind it are skin and flesh. Blood
   * soaks what is around and runs down, if it may be seen (uGore), and he gets dirtier and dirtier.
   */
  fragment: /* glsl */ `
varying float vHurt, vCloak;
${UNIFORMS}
/** Height of the hem of his cloak, and how far it is from there to the hips. */
uniform vec2 uCloakEnds;
float gHollow = 0.0;
bool gGone = false;

const vec3 HOLES = vec3( 7.0, 5.0, 7.0 );
/** The cloak frays from its hem upwards and gets holes. Returns how near the point is to an edge. */
float fray() {
  float worn = smoothstep( .5, 9.0, vHurt );
  float high = ( vRest.y - uCloakEnds.x ) / uCloakEnds.y;
  float strip = blots( vec3( vRest.x * 24.0, 1.7, 0.0 ) ), thread = blots( vec3( vRest.x * 90.0, 5.1, 0.0 ) );
  float hem = high - worn * ( .05 + 1.1 * pow( strip, 2.6 ) ) - .10 * worn * ( thread - .5 );
  // one hole at most in each cell of space, longer than wide
  vec3 cell = floor( vRest * HOLES );
  vec3 any1 = vec3( speck( cell + 41.0 ), speck( cell + 43.0 ), speck( cell + 47.0 ) ) - .5;
  vec3 d = ( vRest - ( cell + .5 + .3 * any1 ) / HOLES ) * vec3( 1.0, .55, 1.0 );
  float round1 = .034 * worn * smoothstep( 1.0, .3, speck( cell + 53.0 ) / ( .75 * worn + .001 ) );
  float hole = 9.0 * ( length( d ) - round1 * ( .7 + .6 * blots( vRest * 60.0 ) ) ) + step( round1, .006 );
  float left = min( hem, hole );
  gGone = left < 0.0;
  return smoothstep( .07, .0, left );
}

/**
 * Small rips all over his clothes and scratches on his plates, more and more of them: one at most in each cell of space.
 */
float rips( vec3 looks, float worn ) {
  const vec3 CELLS = vec3( 8.0, 6.0, 8.0 );
  vec3 cell = floor( vRest * CELLS );
  float luck = speck( cell + 31.0 );
  if ( luck > .62 * worn ) return 0.0;
  vec3 any1 = vec3( speck( cell + 5.0 ), speck( cell + 11.0 ), speck( cell + 17.0 ) ) - .5;
  vec3 d = vRest - ( cell + .5 + .3 * any1 ) / CELLS;
  vec3 along = normalize( cross( looks, any1 + vec3( 0.0, .01, 0.0 ) ) );
  float u = dot( d, along ) / ( .022 + .030 * speck( cell + 23.0 ) ), v = dot( d, cross( looks, along ) ) / .0060;
  return smoothstep( .0, .5, 1.0 - u * u - abs( v + 1.6 * ( blots( vRest * 60.0 ) - .5 ) ) ) * smoothstep( .62 * worn, .45 * worn, luck );
}

/** steel: whether what he wears here is a plate. */
void injure( float steel, inout vec3 colour, inout float metal, inout float rough ) {
  float tear = 0.0, rim = 0.0, cut = 0.0, soak = 0.0, runs = 0.0, bare = 0.0;
  float point = length( fwidth( vRest ) );
  float coarse = blots( vRest * 46.0 ), fine = mix( blots( vRest * 150.0 ), .5, smoothstep( .003, .007, point ) );
  vec3 looks = normalize( vRestNormal );
  float skin = smoothstep( .3, .6, vKind.w ), kind = max( max( vKind.x, vKind.y ), max( vKind.z, vKind.w ) );
  float plate = steel * ( 1.0 - smoothstep( .1, .4, kind ) );
  // cloth tears raggedly, a furrow in steel is straight
  float ragged = mix( .8, .25, plate ) * ( coarse - .5 );
  for ( int i = 0; i < HURTS; i ++ ) {
    float open = openness( i );
    if ( open <= 0.0 ) continue;
    vec3 along = uHurtAlong[ i ].xyz, across = uHurtAcross[ i ].xyz;
    vec3 d = vRest - uHurtAt[ i ].xyz, outward = normalize( cross( along, across ) );
    float deep = abs( dot( d, outward ) );
    if ( deep > .16 || dot( looks, outward ) < .05 ) continue;
    vec2 p = vec2( dot( d, along ), dot( d, across ) ) / open;
    float here = smoothstep( .09, .06, deep );
    float spindle = 1.0 - p.x * p.x;
    float edge = spindle - abs( p.y + ragged ) + .35 * ( fine - .5 );
    float inside = smoothstep( .0, .2, edge ) * here;
    if ( inside > tear ) bare = uHurtAlong[ i ].w;
    tear = max( tear, inside );
    rim = max( rim, smoothstep( -.8, .0, edge ) * here );
    cut = max( cut, smoothstep( .0, .2, .36 * spindle - abs( p.y + ragged ) ) * here );
    float around = length( p * vec2( .95, .40 ) ) + 1.2 * ( coarse - .5 ) + .5 * ( fine - .5 );
    soak = max( soak, smoothstep( 1.35, .55, around ) * here );
    // it runs down from the cut in a few streams, each as far as it gets
    vec3 level = normalize( vec3( outward.z, 0.0, - outward.x ) );
    float aside = dot( d, level ), size = 1.0 / length( along ), wide = open * size, number = uHurtAcross[ i ].w * 7.3;
    float down = uHurtAt[ i ].y + aside * along.y / dot( along, level ) - vRest.y;
    // finer and shorter from a small one
    float narrow = clamp( 13.0 / size, 130.0, 340.0 );
    float stream = blots( vec3( aside * narrow + number, 3.1, down * 7.0 ) );
    float ends = open * min( 1.0, 12.0 * size ) * ( .03 + .44 * blots( vec3( .54 * aside * narrow + number, 9.7, 0.0 ) ) );
    float run = smoothstep( .58, .68, stream ) * smoothstep( wide, .7 * wide, abs( aside ) );
    runs = max( runs, run * step( .0, down ) * smoothstep( ends, .85 * ends, down ) );
  }
  float worn = smoothstep( .0, 9.0, vHurt );
  float rip = rips( looks, worn ) * ( 1.0 - skin ) * ( 1.0 - vKind.x );
  float torn = tear * ( 1.0 - skin ) * ( 1.0 - plate );

  // dust and mud, most of it at his feet
  vec3 blurred = vRest * vec3( 7.0, 5.0, 7.0 ) + 1.6 * blots( vRest * 27.0 );
  float mud = blots( blurred ) * .55 + coarse * .3 + fine * .15 + .16 * smoothstep( .7, .0, vRest.y );
  mud = smoothstep( .86 - .40 * worn, 1.06 - .36 * worn, mud ) * .55;
  colour = mix( colour, vec3( .036, .029, .022 ) * ( .6 + .8 * coarse ), mud );
  metal *= 1.0 - .7 * mud;
  rough = mix( rough, .92, mud );

  // what is torn, and what is behind it; threads hang out
  float frayed = rim * ( 1.0 - torn ) * ( 1.0 - skin ) * ( 1.0 - plate );
  colour *= 1.0 - frayed * ( .2 + .5 * fine );
  float wet = soak * uGore * ( 1.0 - .6 * torn * bare );
  colour = mix( colour, colour * vec3( .30, .045, .035 ) + uBlood * .5, wet );
  metal *= 1.0 - .85 * wet;
  rough = mix( rough, mix( .85, .5, max( plate, skin ) ), wet );
  vec3 under = mix( vec3( .020, .009, .007 ), uFlesh * ( .6 + .5 * coarse ), bare );
  under = mix( under, vec3( .07, .05, .033 ) * ( .6 + .8 * fine ), vKind.x * .7 );
  under = mix( under, under * vec3( .62, .13, .09 ), uGore * smoothstep( .25, .60, coarse ) );
  colour = mix( colour, under, torn );
  metal *= 1.0 - torn;
  rough = mix( rough, mix( 1.0, .6, bare ), torn );
  gSkin = mix( gSkin, bare * ( 1.0 - vKind.x ), torn );
  colour = mix( colour, mix( vec3( .012, .009, .007 ), colour * 1.5 + .02, plate ), rip * .9 );

  // a plate keeps its shape: a bright furrow with dark edges
  colour = mix( colour, colour * .35, rim * plate * .7 );
  colour = mix( colour, vec3( .26, .25, .235 ), cut * plate );
  rough = mix( rough, .45, cut * plate );

  float flesh = cut * ( 1.0 - plate ) * max( bare, skin );
  colour = mix( colour, colour * vec3( .9, .5, .45 ), rim * skin );
  colour = mix( colour, mix( vec3( .11, .026, .016 ), uBlood * 1.5, uGore ), flesh );
  float flow = max( flesh, runs * ( 1.0 - .5 * torn ) ) * uGore;
  colour = mix( colour, uBlood * ( .35 + .55 * fine ), flow * .92 );
  metal *= 1.0 - flow;
  // cloth drinks it
  rough = mix( rough, mix( .7, .42, max( plate, max( skin, torn ) ) ), flow );
  gHollow = .0012 * frayed - .005 * torn - .002 * flesh - .003 * cut * plate - .0003 * rip;
  if ( vCloak > .5 ) colour *= 1.0 - .6 * fray();
}`,
  /** After metalness, roughness and the kinds of cloth are known. */
  lay: /* glsl */ `
if ( vHurt > .01 ) {
  float steel = 0.0;
#if defined( USE_MAP ) && defined( USE_METALNESSMAP )
  // what is dark all around is none, and gold threads in cloth do not make a plate of it
  steel = smoothstep( .05, .14, dot( textureLod( map, vMapUv, 5.0 ).rgb, vec3( .33 ) ) );
  steel *= smoothstep( .4, .7, metalness * textureLod( metalnessMap, vMetalnessMapUv, 5.0 ).b );
#endif
  injure( steel, diffuseColor.rgb, metalnessFactor, roughnessFactor );
  float steepest = .8 * length( fwidth( vRest ) );
  gSlope += clamp( vec2( dFdx( gHollow ), dFdy( gHollow ) ), - steepest, steepest );
}`,
  /** At the end: points dropped earlier would spoil the slopes their neighbours are shaded with. */
  drop: 'if ( gGone ) discard;',
};

/** Farther away the points of a shape are darker and redder where he is wounded. */
export const INJURED_AFAR = {
  vertex: /* glsl */ `
attribute float iHurt;
varying float vHurt;
centroid varying float vWound;
${UNIFORMS}`,
  place: /* glsl */ `
vHurt = iHurt;
vWound = 0.0;
if ( vHurt > .01 ) for ( int i = 0; i < HURTS; i ++ ) {
  vec3 d = position - uHurtAt[ i ].xyz;
  float wide = openness( i ) / length( uHurtAlong[ i ].xyz );
  if ( wide > 0.0 ) vWound = max( vWound, smoothstep( 1.5 * wide, .4 * wide, length( d ) ) );
}`,
  fragment: /* glsl */ `
varying float vHurt;
centroid varying float vWound;
uniform vec3 uBlood;
uniform float uGore;`,
  lay: /* glsl */ `
{
  float worn = smoothstep( .0, 9.0, vHurt );
  diffuseColor.rgb = mix( diffuseColor.rgb, vec3( .060, .043, .028 ), .3 * worn );
  diffuseColor.rgb = mix( diffuseColor.rgb, mix( vec3( .05, .025, .018 ), uBlood * 1.5, uGore ), .75 * vWound );
  metalnessFactor *= 1.0 - max( .3 * worn, .75 * vWound );
}`,
};
