/**
 * The marks on the ground, drawn over the finished picture: the depth of every point says where on the land it lies, so
 * the lines follow hills, stairs and bridges, lie on the grass, and never on walls, crowns or men.
 *
 * tCells holds four numbers for every cell: what the cell is (AREA …), the way through it, the direction of the way, and
 * the marks at its corners (CHOSEN …).
 */

const head = /* glsl */ `
#define CELL 4.0
#define AREA 1
#define HELD 2
#define SHUT 4
#define COMMAND 8
#define HOUSE 16
#define HIGH 32
#define SPELL 64
#define FOG 128
#define CHOSEN 1
#define GOAL 2
#define HOVER 4
#define TARGET 8
#define ACTIVE 16
#define START 16
#define END 32

uniform highp sampler2D tDepth;
uniform sampler2D tPicture, tHeights, tCells;
uniform mat4 uPI, uCW;
uniform vec3 uEye, uFill, uEdge, uLine, uWay, uSpell;
uniform vec2 uPx, uSpan;
uniform ivec2 uCells;
uniform float uScale, uArea, uGrid, uWater, uTime;
varying vec2 vUv;

vec4 sum = vec4(0.0);

void over(vec3 colour, float cover) {
  sum = sum * (1.0 - cover) + vec4(colour * cover, cover);
}

/** How much a line of this width covers a point so far away from its middle; px: metres of a point. */
float cover(float away, float wide, float px) {
  return clamp((wide * 0.5 - away) / px + 0.5, 0.0, 1.0);
}

/** A width in metres that stays between two widths on the screen. */
float wide(float metres, float least, float most, float px) {
  return clamp(metres, least * uScale * px, most * uScale * px);
}

/** How bright the ground is, 0 … 1: colours over a shadow are weaker, or they would shine there. */
float lightness() {
  return smoothstep(0.02, 0.3, dot(texture2D(tPicture, vUv).rgb, vec3(0.2126, 0.7152, 0.0722)));
}

ivec4 at(ivec2 cell) {
  return ivec4(texelFetch(tCells, clamp(cell, ivec2(0), uCells - 1), 0) * 255.0 + 0.5);
}

float height(vec2 at) {
  return texture2D(tHeights, (at * 2.0 + 0.5) / uSpan).r;
}

float heightOver(vec3 p) {
  return p.y - height(p.xz);
}

/** 0 on faces of rock, where lines would smear down; the edge of a bridge is flat on one side and keeps its lines. */
float flatness(vec2 at) {
  vec2 s = vec2(0.5, 0.0);
  float y = height(at);
  vec2 ahead = abs(vec2(height(at + s.xy), height(at + s.yx)) - y);
  vec2 behind = abs(vec2(height(at - s.xy), height(at - s.yx)) - y);
  vec2 rise = min(ahead, behind) / s.x;
  return smoothstep(1.5, 0.8, max(rise.x, rise.y));
}

vec3 ray(vec2 uv) {
  vec4 p = uPI * vec4(uv * 2.0 - 1.0, 1.0, 1.0);
  return mat3(uCW) * (p.xyz / p.w);
}

struct Place {
  vec3 p;
  vec2 f; // from the north-west corner of the cell, metres
  vec2 e; // to the nearest border
  vec2 px; // metres of a point of the picture, east and south
  float near; // 1 where a cell is large in the picture
  float far;
  float size;
};`;

const layers = /* glsl */ `
void grid(Place o) {
  vec2 g = vec2(wide(0.05, 0.8, 1.5, o.px.x), wide(0.05, 0.8, 1.5, o.px.y));
  vec2 dark = g + 2.2 * o.px * uScale;
  float seen = smoothstep(3.0, 13.0, o.size) * uGrid;
  over(vec3(0.05, 0.06, 0.04), 0.34 * max(cover(o.e.x, dark.x, o.px.x), cover(o.e.y, dark.y, o.px.y)) * seen);
  over(vec3(1.0, 0.95, 0.8), 0.52 * max(cover(o.e.x, g.x, o.px.x), cover(o.e.y, g.y, o.px.y)) * seen);
}

/** Too hard to enter: hatched, with a cross. */
void shut(Place o) {
  over(vec3(0.16, 0.05, 0.055), 0.34 * o.far * uArea);
  vec2 s = gl_FragCoord.xy / uScale;
  float stripe = abs(fract((s.x + s.y) / 9.0) - 0.5) * 9.0;
  over(vec3(0.93, 0.72, 0.5), 0.3 * o.near * clamp(1.1 - stripe, 0.0, 1.0) * uArea);
  vec2 x = o.f - CELL * 0.5;
  float px = max(o.px.x, o.px.y);
  float d = min(abs(x.x - x.y), abs(x.x + x.y)) * 0.7071;
  if (max(abs(x.x), abs(x.y)) > 0.34 + px) return;
  over(vec3(0.1, 0.03, 0.03), 0.7 * cover(d, 0.13 + 2.0 * px, px) * o.near * uArea);
  over(vec3(1.0, 0.86, 0.72), 0.95 * cover(d, 0.11, px) * o.near * uArea);
}

void fill(Place o, int cell) {
  if ((cell & (AREA | HELD)) == AREA) over(uFill, mix(0.05, 0.17, lightness()) * o.far * uArea);
  if ((cell & SPELL) != 0) over(uSpell, (0.2 + 0.1 * sin((o.p.x + o.p.z) * 1.6 - uTime * 3.0)) * o.far);
  if ((cell & COMMAND) != 0) over(vec3(0.72, 0.52, 0.18), 0.17 * o.far);
  if ((cell & SHUT) != 0) shut(o);
  if ((cell & AREA) == 0) return;
  vec2 g = vec2(wide(0.055, 0.8, 1.4, o.px.x), wide(0.055, 0.8, 1.4, o.px.y));
  vec2 dark = g + 2.0 * o.px;
  over(vec3(0.06, 0.09, 0.12), 0.26 * max(cover(o.e.x, dark.x, o.px.x), cover(o.e.y, dark.y, o.px.y)) * o.near * uArea);
  over(uLine, 0.5 * max(cover(o.e.x, g.x, o.px.x), cover(o.e.y, g.y, o.px.y)) * o.near * uArea);
}

/** Lines around the area, the struck cells and, dashed, the cells in command. */
void outlines(Place o, int cell, ivec4 around) {
  vec4 away = vec4(o.f.y, CELL - o.f.x, CELL - o.f.y, o.f.x);
  vec4 px = vec4(o.px.y, o.px.x, o.px.y, o.px.x);
  vec4 along = vec4(o.p.x, o.p.z, o.p.x, o.p.z);
  float area = 0.0, command = 0.0, spell = 0.0, dark = 0.0;
  for (int i = 0; i < 4; i++) {
    int differs = around[i] ^ cell;
    float g = wide(0.11, 1.8, 2.6, px[i]);
    float line = cover(away[i], g, px[i]);
    float edge = cover(away[i], g + 2.4 * px[i] * uScale, px[i]);
    if ((differs & AREA) != 0) area = max(area, line);
    if ((differs & SPELL) != 0) spell = max(spell, line);
    if ((differs & COMMAND) != 0) command = max(command, line * step(fract(along[i]), 0.66));
    if ((differs & (SPELL | COMMAND)) != 0) dark = max(dark, edge);
    else if ((differs & AREA) != 0) dark = max(dark, edge * uArea);
  }
  float keep = mix(0.65, 1.0, o.near);
  over(vec3(0.05, 0.07, 0.1), 0.62 * dark * keep);
  over(uEdge, area * keep * uArea);
  over(vec3(1.0, 0.87, 0.56), command * keep);
  over(mix(uSpell, vec3(1.0), 0.35), spell * keep);
}

/** The way from cell to cell: a line with arrows, a large one at its end. */
void way(Place o, ivec4 cell) {
  vec2 x = o.f - CELL * 0.5;
  vec2 g = vec2(wide(0.14, 2.5, 3.6, o.px.x), wide(0.14, 2.5, 3.6, o.px.y));
  vec2 dark = g + 4.0 * uScale * o.px;
  bool isEnd = (cell.g & END) != 0;
  float stop = isEnd ? 0.5 : 0.0;
  bool north = (cell.g & 1) != 0 && x.y < g.y * 0.5 - stop, south = (cell.g & 4) != 0 && x.y > stop - g.y * 0.5;
  bool east = (cell.g & 2) != 0 && x.x > stop - g.x * 0.5, west = (cell.g & 8) != 0 && x.x < g.x * 0.5 - stop;
  float line = 0.0, edge = 0.0;
  if (north || south) {
    line = cover(abs(x.x), g.x, o.px.x);
    edge = cover(abs(x.x), dark.x, o.px.x);
  }
  if (east || west) {
    line = max(line, cover(abs(x.y), g.y, o.px.y));
    edge = max(edge, cover(abs(x.y), dark.y, o.px.y));
  }
  vec2 to = cell.b == 1 ? vec2(0, -1) : cell.b == 2 ? vec2(1, 0) : cell.b == 3 ? vec2(0, 1) : vec2(-1, 0);
  float u = dot(x, to), v = abs(dot(x, vec2(-to.y, to.x))), px = max(o.px.x, o.px.y);
  if (isEnd) {
    float t = min(u + 0.55, (0.95 - u - v * 1.55) * 0.54);
    edge = max(edge, clamp((t + 2.0 * uScale * px) / px + 0.5, 0.0, 1.0));
    line = max(line, clamp(t / px + 0.5, 0.0, 1.0));
  } else if ((cell.g & START) == 0 && cell.b != 0 && v < 0.52) {
    float t = abs(u + v - 0.34) * 0.7071;
    line = max(line, cover(t, 0.17, px));
    edge = max(edge, cover(t, 0.17 + 3.0 * uScale * px, px));
  }
  over(vec3(0.14, 0.09, 0.06), 0.78 * edge);
  over(uWay, line);
}

/** Brackets at the corners of a cell. */
void corners(Place o, int marks) {
  bool isTarget = (marks & TARGET) != 0, isGold = (marks & (GOAL | CHOSEN)) != 0;
  bool isStrong = (marks & ~HOVER) != 0;
  vec3 colour = isTarget ? vec3(1.0, 0.46, 0.34) : (marks & ACTIVE) != 0 ? vec3(1.0) : isGold ? uWay : vec3(1.0, 0.95, 0.84);
  if (isTarget) over(vec3(0.66, 0.12, 0.08), 0.26);
  else if (isGold) over(uWay, 0.16);
  vec2 g = vec2(wide(0.14, 2.0, 3.4, o.px.x), wide(0.14, 2.0, 3.4, o.px.y));
  vec2 dark = g + 2.4 * uScale * o.px;
  vec2 i = abs(o.e - 0.16);
  float reach = (isStrong ? 1.15 : 0.8) + 0.16;
  float line = 0.0, edge = 0.0;
  if (o.e.y < reach && o.e.y > 0.16 - g.y * 0.5) {
    line = cover(i.x, g.x, o.px.x);
    edge = cover(i.x, dark.x, o.px.x);
  }
  if (o.e.x < reach && o.e.x > 0.16 - g.x * 0.5) {
    line = max(line, cover(i.y, g.y, o.px.y));
    edge = max(edge, cover(i.y, dark.y, o.px.y));
  }
  over(vec3(0.07, 0.05, 0.04), 0.7 * edge);
  over(colour, line * (isStrong ? 1.0 : 0.8));
}

/** A house takes the colour as a whole. */
vec4 whole(ivec4 cell) {
  if ((cell.a & TARGET) != 0) return vec4(0.8, 0.2, 0.12, 0.3);
  if ((cell.a & (CHOSEN | GOAL)) != 0 || cell.g != 0) return vec4(uWay, 0.26);
  if ((cell.a & HOVER) != 0) return vec4(1.0, 0.95, 0.84, 0.17);
  if ((cell.r & SPELL) != 0) return vec4(uSpell, 0.24);
  if ((cell.r & SHUT) != 0) return vec4(0.16, 0.05, 0.055, 0.3 * uArea);
  if ((cell.r & AREA) != 0) return vec4(uFill, mix(0.08, 0.24, lightness()) * uArea);
  return vec4(0.0);
}`;

const main = /* glsl */ `
/** The colours above are meant for the screen; the picture is still made of light here. */
vec4 lit(vec4 c) {
  if (c.a <= 0.0) return vec4(0.0);
  return vec4(pow(c.rgb / c.a, vec3(2.2)) * c.a, c.a);
}

/** What lies in the picture here; the surface of the water counts as ground. */
vec3 seen(out vec3 way) {
  float z = texture2D(tDepth, vUv).r;
  if (z >= 1.0) discard;
  vec4 q = uPI * vec4(vUv * 2.0 - 1.0, z * 2.0 - 1.0, 1.0);
  way = mat3(uCW) * (q.xyz / q.w);
  vec3 p = uEye + way;
  return p.y < uWater && way.y < 0.0 ? uEye + way * ((uWater - uEye.y) / way.y) : p;
}

Place place(vec3 p, ivec2 cell) {
  vec3 a = ray(vUv + vec2(uPx.x, 0.0)), b = ray(vUv + vec2(0.0, uPx.y));
  float dy = p.y - uEye.y;
  vec2 da = uEye.xz + a.xz * dy / a.y - p.xz, db = uEye.xz + b.xz * dy / b.y - p.xz;
  Place o;
  o.p = p;
  o.f = p.xz - vec2(cell) * CELL;
  o.e = min(o.f, CELL - o.f);
  o.px = min(sqrt(da * da + db * db), vec2(2.0));
  o.size = CELL / max(o.px.x, o.px.y) / uScale;
  o.near = smoothstep(9.0, 32.0, o.size);
  o.far = smoothstep(5.0, 20.0, o.size);
  return o;
}

void main() {
  vec3 sight, p = seen(sight);
  ivec2 c = ivec2(floor(p.xz / CELL));
  if (any(lessThan(c, ivec2(1))) || any(greaterThan(c, uCells - 2))) discard;
  ivec4 cell = at(c);
  float h = heightOver(p);
  bool isWhole = (cell.r & HOUSE) != 0 ? h > 0.55 && h < 9.0 : (cell.r & HIGH) != 0 && h < -0.35;
  if (isWhole) {
    vec4 colour = whole(cell);
    if (colour.a <= 0.0) discard;
    gl_FragColor = lit(vec4(colour.rgb * colour.a, colour.a));
    return;
  }
  float on = smoothstep(0.62, 0.34, h) * smoothstep(-0.8, -0.35, h) * flatness(p.xz);
  if (on <= 0.0) discard;
  // Down to the land under the grass, so that the lines stay straight.
  for (int i = 0; i < 2; i++) p += sight * (heightOver(p) / max(0.15 * length(sight), -sight.y));
  on *= flatness(p.xz);
  c = clamp(ivec2(floor(p.xz / CELL)), ivec2(1), uCells - 2);
  cell = at(c);
  ivec4 around = ivec4(at(c + ivec2(0, -1)).r, at(c + ivec2(1, 0)).r, at(c + ivec2(0, 1)).r, at(c + ivec2(-1, 0)).r);
  Place o = place(p, c);
  if (uGrid > 0.0) grid(o);
  fill(o, cell.r);
  outlines(o, cell.r, around);
  if (cell.g != 0) way(o, cell);
  if (cell.a != 0) corners(o, cell.a);
  gl_FragColor = lit(sum * on);
}`;

export const fragment = head + layers + main;
