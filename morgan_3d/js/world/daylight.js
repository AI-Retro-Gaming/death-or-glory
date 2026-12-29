/**
 * Light and weather over a battlefield. A mission says it in a few words ("light" in its file); here they
 * become all the numbers the picture is made with. Colours are linear, angles in degrees.
 */

/** Where the sun stands: height over the horizon and side of the sky, 0 = north, 90 = east. */
const AFTERNOON = {
  height: 28,
  side: 295,
  sun: [1.22, 0.965, 0.63],
  power: 5.6,
  ambient: 1.55,
  /** Share of the photographed sky; the rest is painted with the colours below. */
  photo: 1,
  zenith: [0.16, 0.3, 0.66],
  horizon: [0.62, 0.7, 0.8],
  glow: [1, 0.82, 0.55],
  clouds: [0.95, 0.95, 0.98],
  /** Haze away from the sun and towards it. */
  haze: [
    [0.38, 0.53, 0.76],
    [0.78, 0.77, 0.76],
  ],
  stars: 0,
  /** How much more light the sky gives in rain: wet ground is dark, and by night it would be black. */
  wetter: 0,
  /** Light from where one looks, so that figures are no silhouettes: less of it when the land is dark. */
  fill: 1,
  /** Colour laid over the picture, and how colourful it is: the eye sees few colours in the dark. */
  tone: [1, 1, 1],
  colour: 1,
};

const TIMES = {
  dawn: {
    ...{ height: 9, side: 72, sun: [1.42, 0.8, 0.52], power: 5.4, ambient: 2.5, photo: 0, stars: 0.1, fill: 0.75 },
    ...{ zenith: [0.12, 0.2, 0.42], horizon: [0.7, 0.46, 0.4], glow: [1.5, 0.62, 0.3], clouds: [0.52, 0.4, 0.44] },
    haze: [
      [0.27, 0.31, 0.46],
      [0.86, 0.55, 0.42],
    ],
  },
  morning: {
    ...{ height: 21, side: 84, sun: [1.28, 0.95, 0.68], power: 5.4, ambient: 1.9, photo: 0, fill: 0.95 },
    ...{ zenith: [0.17, 0.33, 0.66], horizon: [0.78, 0.76, 0.74], glow: [1.2, 0.85, 0.5], clouds: [0.95, 0.9, 0.86] },
    haze: [
      [0.4, 0.52, 0.7],
      [0.88, 0.8, 0.7],
    ],
  },
  noon: { height: 56, side: 293, sun: [1.18, 0.99, 0.75], ambient: 1.6 },
  afternoon: {},
  evening: {
    ...{ height: 7, side: 281, sun: [1.5, 0.66, 0.28], power: 5.8, ambient: 3, photo: 0, stars: 0.06, fill: 0.8 },
    ...{ zenith: [0.1, 0.14, 0.31], horizon: [0.62, 0.32, 0.22], glow: [1.9, 0.62, 0.17], clouds: [0.4, 0.27, 0.29] },
    haze: [
      [0.19, 0.2, 0.31],
      [0.86, 0.38, 0.2],
    ],
  },
  night: {
    ...{
      height: 30,
      side: 305,
      sun: [0.5, 0.68, 1.1],
      power: 2.7,
      ambient: 9.5,
      wetter: 1.4,
      photo: 0,
      stars: 1,
      fill: 0.58,
    },
    ...{ zenith: [0.012, 0.022, 0.06], horizon: [0.04, 0.062, 0.12], glow: [0.05, 0.075, 0.13] },
    ...{ clouds: [0.05, 0.065, 0.1], tone: [0.85, 0.96, 1.2], colour: 0.62 },
    haze: [
      [0.028, 0.045, 0.092],
      [0.055, 0.082, 0.15],
    ],
  },
};

/** What clear weather does: nothing. */
const CLEAR = {
  /** Share of the light that is left: of the sun, of the sky. */
  sun: 1,
  sky: 1,
  /** How far clouds close the sky, and how bright they are. */
  deck: 0,
  shade: 1,
  /** Haze: how much thicker, and from how many metres on. */
  thick: 1,
  near: 45,
  /** Colour of the dust in the air and its share of the haze. */
  dust: [0, 0, 0],
  dusty: 0,
  tint: [1, 1, 1],
  wind: 1,
  wet: 0,
  snow: 0,
  falling: 0,
  bolts: 0,
};

/** The weathers at their strongest; `falls`: what comes down. */
const WEATHERS = {
  clear: {},
  cloudy: { sun: 0.1, sky: 0.9, deck: 1, shade: 0.8, thick: 1.6, wind: 1.3 },
  fog: { sun: 0.16, sky: 0.86, deck: 0.85, shade: 0.95, thick: 10, near: 8, wind: 0.2 },
  rain: {
    sun: 0.06,
    sky: 0.88,
    deck: 1,
    shade: 0.55,
    thick: 2.8,
    near: 32,
    wind: 1.9,
    wet: 1,
    falling: 1,
    falls: 'rain',
  },
  storm: {
    ...{ sun: 0.03, sky: 0.8, deck: 1, shade: 0.32, thick: 3.2, near: 32, wind: 3.2, wet: 1, bolts: 1 },
    ...{ falling: 1.6, falls: 'rain' },
  },
  snow: {
    sun: 0.2,
    sky: 0.95,
    deck: 1,
    shade: 0.9,
    thick: 3.5,
    near: 28,
    wind: 0.8,
    snow: 1,
    falling: 1,
    falls: 'snow',
  },
  ash: {
    ...{ sky: 0.42, dust: [0.51, 0.214, 0.14], dusty: 1.286, tint: [1.07, 0.637, 0.66] },
    ...{ falling: 1, falls: 'ash' },
  },
  sand: {
    ...{ sun: 0.3, sky: 0.8, dust: [0.74, 0.5, 0.29], dusty: 1.2, thick: 6.5, near: 14, wind: 3 },
    ...{ tint: [1.05, 0.9, 0.7], falling: 1, falls: 'sand' },
  },
};

/** How far a weather goes at strength 1, 2 and 3. */
const STRENGTHS = [0.4, 0.7, 1];

/** Colour laid over the picture, how colourful it is, how bright the land; `veil`: light that hangs in the air. */
const MOODS = {
  plain: { tone: [1, 1, 1], colour: 1, light: 1 },
  gloomy: { tone: [0.96, 0.98, 1.02], colour: 0.82, light: 0.84 },
  warm: { tone: [1.06, 1, 0.9], colour: 1.08, light: 1.04 },
  cold: { tone: [0.9, 0.98, 1.1], colour: 0.82, light: 0.95 },
  eerie: { tone: [1.03, 0.93, 1.08], colour: 1, light: 0.95, veil: [0.34, 0.12, 0.5], veiled: 0.5 },
};

const SIDES = { n: 0, ne: 45, e: 90, se: 135, s: 180, sw: 225, w: 270, nw: 315 };

/** The words a mission can use. */
export const WORDS = {
  time: Object.keys(TIMES),
  weather: Object.keys(WEATHERS),
  mood: Object.keys(MOODS),
  sun: Object.keys(SIDES),
};

/** Thickest haze of its own a mission can ask for, as a multiple of clear air, and where it begins then, metres. */
const HAZE = { thick: 8, near: 10 };
const HAZE_PER_METRE = 0.00125;
/** How fast it thins out upwards. */
const THIN = 0.0045;
/** Under a roof there is no sun and no weather: light from shafts above, as if it came from everywhere. */
const INSIDE = { ...AFTERNOON, height: 62, side: 311, sun: [0.52, 0.68, 1], power: 0.94, ambient: 0.81 };
/** Lands with an air of their own. */
const DESERT = { dust: [0.94, 0.68, 0.45], dusty: 0.85, ambient: 1.1 };
/** Angle between the three moons; in an eerie night they are about to meet. */
const MOONS = { apart: 34, meeting: 5 };

const mix = (a, b, share) => a + (b - a) * share;
const blend = (a, b, share) => a.map((value, i) => mix(value, b[i], share));
const times = (a, b) => a.map((value, i) => value * (Array.isArray(b) ? b[i] : b));
const brightness = ([r, g, b]) => r * 0.2126 + g * 0.7152 + b * 0.0722;
const radians = (degrees) => (degrees * Math.PI) / 180;

function direction(height, side) {
  const [h, s] = [radians(height), radians(side)];
  return [Math.cos(h) * Math.sin(s), Math.sin(h), -Math.cos(h) * Math.cos(s)];
}

function weatherOf(name, strength) {
  const { falls = null, ...strongest } = WEATHERS[name];
  const share = STRENGTHS[strength - 1];
  const at = Object.entries({ ...CLEAR, ...strongest }).map(([key, value]) => {
    if (key === 'dust') return [key, value];
    return [key, Array.isArray(value) ? blend(CLEAR[key], value, share) : mix(CLEAR[key], value, share)];
  });
  return { ...Object.fromEntries(at), falls };
}

/** What a land has where its mission says nothing. */
export function usual({ climate, palette = [] }) {
  const isAsh = climate !== 'arid' && palette.includes('ash');
  return {
    time: climate === 'arid' ? 'noon' : 'afternoon',
    weather: isAsh ? 'ash' : 'clear',
    strength: 2,
    haze: 0,
    mood: 'plain',
  };
}

/**
 * All numbers of the light over a land.
 * @param {{ time?: string, weather?: string, strength?: number, haze?: number, mood?: string, sun?: string }} setting
 * @param {{ climate?: string, palette?: string[], closed?: boolean }} land
 */
export function daylight(setting = {}, land = {}) {
  const wanted = { ...usual(land), ...setting };
  const { closed = false } = land;
  const desert = land.climate === 'arid' ? DESERT : null;
  const time = closed ? INSIDE : { ...AFTERNOON, ...TIMES[wanted.time] };
  const weather = weatherOf(closed ? 'clear' : wanted.weather, wanted.strength);
  const mood = MOODS[wanted.mood];
  const extra = wanted.haze / 100;

  const height = time.height;
  const side = closed || !wanted.sun ? time.side : SIDES[wanted.sun];
  const isNight = !closed && wanted.time === 'night';
  const grey = brightness(time.sun);
  const sun = times(blend(time.sun, [grey, grey, grey], weather.deck * 0.6), weather.tint);
  const power = time.power * weather.sun * mood.light;
  const open = time.ambient * (desert?.ambient ?? 1) * (1 + time.wetter * weather.wet);
  const ambient = open * weather.sky * mood.light;

  // how bright the land is compared with a clear afternoon: what is not lit by the sun itself follows it
  const sky = brightness(blend(time.zenith, time.horizon, 0.5)) / brightness([0.39, 0.5, 0.73]);
  const share = Math.min(1, time.photo + (1 - time.photo) * sky);
  const level = Math.min(1, share * weather.sky * mood.light);
  const deck = times(blend(time.clouds, [1, 1, 1].map(() => brightness(time.clouds)), 0.45), weather.shade * 0.62); // prettier-ignore
  const clouded = (colour) => blend(colour, times(deck, 1.05), weather.deck * 0.8);

  const [dust, dusty] = closed
    ? [[0, 0, 0], 1]
    : weather.dusty
      ? [times(weather.dust, share), Math.min(1, weather.dusty)]
      : [clouded(times(desert?.dust ?? [0, 0, 0], share * weather.shade)), desert?.dusty ?? 0];
  const veil = mood.veil && times(mood.veil, closed ? 0.12 : Math.max(0.16, share));
  const veiled = (colour) => (veil ? blend(colour, veil, mood.veiled) : colour);
  const seen = (colour) => times(veiled(colour), mood.light);
  const hazy = (colour) => seen(clouded(colour));

  return {
    closed,
    sun: { direction: direction(height, side), color: sun, power },
    ambient,
    level,
    fill: closed ? 1 : time.fill * mix(1, 0.85, weather.deck) * mood.light,
    /** Light of the sky on water and foam. */
    skyLight: times([0.85, 1.1, 1.45], (ambient / AFTERNOON.ambient) * share),
    sky: {
      photo: time.photo,
      turn: radians(side - AFTERNOON.side),
      zenith: seen(time.zenith),
      horizon: seen(time.horizon),
      glow: times(time.glow, (1 - 0.92 * weather.deck) * mood.light),
      clouds: times(time.clouds, mood.light),
      deck: times(deck, mood.light),
      closedBy: weather.deck,
      stars: closed ? 0 : time.stars * (1 - weather.deck) * (1 - extra),
      /** How bright it is compared with a clear afternoon. */
      level: share,
      moons: isNight ? radians(wanted.mood === 'eerie' ? MOONS.meeting : MOONS.apart) : 0,
      disc: isNight ? 0 : 1 - weather.deck,
    },
    air: {
      cool: hazy(time.haze[0]),
      warm: hazy(time.haze[1]),
      dust: seen(dust),
      dusty,
      density: HAZE_PER_METRE * (weather.thick + extra * HAZE.thick),
      near: mix(weather.near, Math.min(weather.near, HAZE.near), extra),
      thin: THIN,
    },
    tone: times(time.tone, mood.tone),
    colour: time.colour * mood.colour,
    wind: weather.wind,
    wet: weather.wet,
    snow: weather.snow,
    falls: weather.falling ? weather.falls : null,
    falling: weather.falling,
    bolts: weather.bolts,
  };
}
