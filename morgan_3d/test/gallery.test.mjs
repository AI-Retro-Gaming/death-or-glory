import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { bearer, catalogue } from '../js/gallery/catalogue.js';
import { MIDDLE, SIZE, area, battle, figure, ground, land, plainTile, round } from '../js/gallery/showground.js';
import { wordsOf } from '../js/gallery/words.js';
import { Field } from '../js/game/field.js';

const read = (path) => JSON.parse(readFileSync(new URL(`../data/${path}`, import.meta.url), 'utf-8'));
const names = read('names.json');
const looks = read('looks.json');

test('everything has a name in both languages, and an id of its own', () => {
  const [german, english] = ['de', 'en'].map((language) => catalogue(names, looks, language));
  for (const items of [german, english]) {
    assert.deepEqual(Object.keys(items), ['figure', 'weapon', 'spell', 'thing', 'land']);
    for (const [kind, list] of Object.entries(items)) {
      assert.ok(list.length, kind);
      assert.equal(new Set(list.map(({ id }) => id)).size, list.length, kind);
      for (const item of list) assert.ok(item.name && !item.name.includes('undefined'), `${kind} ${item.id}`);
    }
  }
  assert.equal(german.figure.length, Object.keys(looks.looks).length);
  assert.notEqual(german.thing.find(({ id }) => id === 'barn').name, english.thing.find(({ id }) => id === 'barn').name); // prettier-ignore
});

test('a weapon is held in the right hand of somebody plain, a shield and a bow in the left', () => {
  assert.deepEqual(bearer('halberd'), { figure: 'guard', weapon: 'halberd' });
  assert.deepEqual(bearer('shield_red'), { figure: 'guard', shield: 'shield_red' });
  assert.deepEqual(bearer('bow'), { figure: 'guard', left: 'bow' });
});

test('what stands on the lands is where the list says', () => {
  const field = new Field();
  for (const { id, places } of names.things) {
    assert.ok(places.length, id);
    for (const [level, x, y] of places) {
      const found = names.lands.find((each) => each.level === level);
      field.setMap(land(found));
      const { tiles } = read(`tiles/${found.set}.json`);
      assert.equal(tiles[field.tile(x, y)].thing, id, `${id} in land ${level}`);
    }
  }
});

test('every ground to choose from is what it is called', () => {
  const found = Object.keys(wordsOf('en').grounds).map((set) => {
    const tiles = read(`tiles/${set}.json`);
    return tiles.tiles[plainTile(tiles)].ground;
  });
  assert.deepEqual(found, ['grass', 'sand', 'cave floor', "ship's deck", 'dungeon floor', 'cobbles']);
  assert.deepEqual(Object.keys(wordsOf('de').grounds), Object.keys(wordsOf('en').grounds));
});

test('open ground is the same tile everywhere, in every set', () => {
  for (const set of new Set(names.lands.map((each) => each.set))) {
    const tiles = read(`tiles/${set}.json`);
    const tile = plainTile(tiles);
    assert.ok(tile >= 0, `set ${set}`);
    const field = new Field();
    field.setMap(ground(set, tile));
    for (const cell of [[1, 1], MIDDLE, SIZE]) assert.equal(field.tile(...cell), tile);
  }
});

test('a walk goes from cell to cell and ends where it began', () => {
  const cells = round(MIDDLE);
  assert.deepEqual(cells.at(-1), MIDDLE);
  for (let i = 1; i < cells.length; i++) {
    const [[ax, ay], [bx, by]] = [cells[i - 1], cells[i]];
    assert.equal(Math.abs(ax - bx) + Math.abs(ay - by), 1);
  }
});

test('the rings of a spell', () => {
  assert.deepEqual(area(MIDDLE, 1), [MIDDLE]);
  assert.equal(area(MIDDLE, 2).length, 5);
  assert.equal(area(MIDDLE, 3).length, 13);
});

test('a fight takes from both what it cost them', () => {
  const [own, foe] = [1, 2].map((id) => figure({ id, look: 'oa0', cell: MIDDLE }));
  const { fight } = battle(own, foe, { attacker: 2, defender: 5 }).report;
  assert.deepEqual([fight.setup.left_le, fight.left_le, fight.setup.right_le, fight.right_le], [9, 7, 9, 4]);
});
