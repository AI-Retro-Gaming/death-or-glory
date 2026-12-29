import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { isSameLand, land } from '../js/gallery/showground.js';
import { Bolts } from '../js/scenery/bolts.js';
import { WORDS, daylight } from '../js/world/daylight.js';

const read = (path) => JSON.parse(readFileSync(new URL(path, import.meta.url), 'utf-8'));
const VALLEY = { climate: 'temperate', palette: ['grass'] };
const brightness = ([r, g, b]) => r * 0.2126 + g * 0.7152 + b * 0.0722;
/** Light on level ground, about: from the sun and from the sky; wet ground is darker. */
const ground = ({ sun, ambient, level, wet }) =>
  (brightness(sun.color) * sun.power * sun.direction[1] + ambient * level * 1.6) * (1 - 0.36 * wet);

const numbers = (value) => (typeof value === 'object' && value ? Object.values(value).flatMap(numbers) : [value]);

test('the words for light are those of the campaign format', () => {
  const { fields } = read('../../morgan_godot/data/campaign_schema.json').types.light;
  for (const [field, words] of Object.entries(WORDS)) assert.deepEqual(words, fields[field].one, field);
  assert.deepEqual(Object.keys(fields).sort(), [...Object.keys(WORDS), 'haze', 'strength'].sort());
});

test('every setting gives numbers for every land', () => {
  for (const place of [VALLEY, { climate: 'arid' }, { palette: ['ash'] }, { closed: true }])
    for (const time of WORDS.time)
      for (const weather of WORDS.weather)
        for (const mood of WORDS.mood) {
          const light = daylight({ time, weather, mood, strength: 3, haze: 100 }, place);
          for (const value of numbers(light)) assert.ok(typeof value !== 'number' || Number.isFinite(value));
          for (const value of [light.sun.power, light.ambient, light.fill, light.air.density]) assert.ok(value > 0);
        }
});

test('without a setting there is an afternoon with a clear sky, noon in a desert, ash beside a volcano', () => {
  assert.deepEqual(daylight({}, VALLEY), daylight({ time: 'afternoon', weather: 'clear' }, VALLEY));
  assert.deepEqual(daylight({}, { climate: 'arid' }), daylight({ time: 'noon' }, { climate: 'arid' }));
  assert.equal(daylight({}, { palette: ['ash'] }).falls, 'ash');
});

test('evening: the sun is at the horizon in the west, red and with long shadows', () => {
  const { sun, sky } = daylight({ time: 'evening' }, VALLEY);
  assert.ok(sun.direction[1] > 0 && sun.direction[1] < 0.17);
  assert.ok(sun.direction[0] < -0.9);
  assert.ok(sun.color[0] > 3 * sun.color[2]);
  assert.equal(sky.moons, 0);
});

test('the darkest night and the heaviest weather stay bright enough to play', () => {
  const day = ground(daylight({}, VALLEY));
  for (const weather of WORDS.weather)
    for (const time of WORDS.time) {
      const share = ground(daylight({ time, weather, mood: 'gloomy', strength: 3 }, VALLEY)) / day;
      assert.ok(share > 0.12, `${time} ${weather}: ${share}`);
    }
});

test('weather: clouds hide the sun, the stronger the more; what falls belongs to it', () => {
  const power = (strength) => daylight({ weather: 'rain', strength }, VALLEY).sun.power;
  assert.ok(power(1) > power(2) && power(2) > power(3));
  const falls = WORDS.weather.map((weather) => daylight({ weather }, VALLEY).falls);
  assert.deepEqual(falls, [null, null, null, 'rain', 'rain', 'snow', 'ash', 'sand']);
  assert.ok(daylight({ weather: 'storm' }, VALLEY).bolts > 0);
});

test('under a roof only haze and mood count', () => {
  const cave = { closed: true };
  assert.deepEqual(daylight({ time: 'night', weather: 'storm', sun: 's' }, cave), daylight({}, cave));
  assert.notDeepEqual(daylight({ mood: 'eerie' }, cave), daylight({}, cave));
  assert.ok(daylight({ haze: 50 }, cave).air.density > daylight({}, cave).air.density);
});

test('three moons stand apart, and close together in an eerie night', () => {
  const moons = (mood) => daylight({ time: 'night', mood }, VALLEY).sky.moons;
  assert.ok(moons('eerie') > 0 && moons('eerie') < moons('cold') / 3);
});

test('lightning comes in a thunderstorm only, at intervals, and is over within a second', () => {
  const flashes = (strength, seconds) => {
    const bolts = new Bolts(() => 0);
    let [count, before] = [0, 0];
    for (let t = 0; t < seconds; t += 1 / 60) {
      const now = bolts.update(1 / 60, strength);
      if (now && !before) count++;
      before = now;
    }
    return count;
  };
  assert.equal(flashes(0, 60), 0);
  assert.equal(flashes(1, 60), 8);
  assert.ok(flashes(0.4, 60) <= 4);
});

test('a land at another time of day is the same land', () => {
  const map = { set: 1, width: 9, height: 9, tiles: 'AAAA' };
  assert.ok(isSameLand(land({ ...map, id: '1/1' }), land({ ...map, id: '1/2', light: { time: 'night' } })));
  assert.ok(!isSameLand(land(map), land({ ...map, tiles: 'AAAB' })));
  assert.deepEqual(land({ ...map, light: { time: 'night' } }).light, { time: 'night' });
});
