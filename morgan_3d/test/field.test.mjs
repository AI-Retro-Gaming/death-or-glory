import test from 'node:test';
import assert from 'node:assert/strict';
import { Field } from '../js/game/field.js';
import { faceAddress, joined, signed, spoken, summed } from '../js/game/text.js';
import { figure, mapMessage, stateMessage } from './messages.mjs';

test('the map has the terrain of its tiles', () => {
  const field = new Field();
  field.setMap(mapMessage(['...', '.#.']));
  assert.equal(field.terrain(2, 2).name, 'Mauer');
  assert.deepEqual(field.ground(figure(1), 1, 1), [256, 0]);
  field.setTiles({ tiles: [[2, 2, 0]] });
  assert.equal(field.terrain(2, 2).name, 'Wiese');
  assert.deepEqual(field.tiles(), [0, 0, 0, 0, 0, 0]);
  assert.ok(field.inside(3, 2) && !field.inside(0, 1) && !field.inside(3, 3));
});

test('figures are found by place, with their leader and their enemies', () => {
  const field = new Field();
  field.setMap(mapMessage(['...', '...']));
  const raven = figure(9, { x: 1, y: 1 });
  const guard = figure(1, { kind: 'unit', owner_id: 9, x: 2, y: 1 });
  const robber = figure(80, { side: 'enemy', x: 2, y: 2 });
  field.setState(stateMessage([raven, guard, robber]));
  assert.equal(field.at(2, 1), guard);
  assert.equal(field.leader(guard), raven);
  assert.deepEqual(field.neighbours(guard), [robber]);
  assert.deepEqual(field.ready(), [raven, guard]);
});

test('what has been shown is true before the game says it again', () => {
  const field = new Field();
  field.setMap(mapMessage(['...', '...']));
  field.setState(stateMessage([figure(9, { x: 1, y: 1 }), figure(80, { side: 'enemy', x: 3, y: 2 })]));
  field.follow({ type: 'spawn', entity: figure(90, { side: 'enemy', x: 1, y: 2 }) });
  field.follow({ type: 'move', eid: 90, path: [[1, 2], [2, 2]] }); // prettier-ignore
  field.follow({ type: 'battle', report: { left: { id: 9 }, right: { id: 90 }, fight: { left_le: 7, right_le: 2 } } });
  field.follow({ type: 'death', eid: 80 });
  field.follow({ type: 'quake', duration: 1 });
  assert.equal(field.at(2, 2).id, 90);
  assert.deepEqual([...field.figures.values()].map(({ id, le }) => [id, le]), [[9, 7], [90, 2]]); // prettier-ignore
  field.meet([figure(9, { x: 3, y: 1 }), figure(81, { x: 3, y: 2 })]);
  assert.deepEqual([field.at(1, 1).id, field.at(3, 2).id], [9, 81], 'Known figures stay as they are');
});

test('the narrow lines of 1994 become running text', () => {
  assert.equal(
    joined(['Prinz und einzig legi-', 'timer Sohn König', 'Werthas.']),
    'Prinz und einzig legitimer Sohn König Werthas.',
  );
  assert.equal(joined(['Nord-', 'Süd']), 'Nord- Süd');
  assert.deepEqual(spoken(['(Tscharkas)', '"Wohin', 'des Weges?"']), { name: 'Tscharkas', text: 'Wohin des Weges?' });
  assert.deepEqual(spoken(['Es wird still.']), { name: '', text: 'Es wird still.' });
  assert.equal(signed(-2), '−2');
  assert.deepEqual([summed(15, -2), summed(18, 4), summed(9, 0)], ['15 − 2', '18 + 4', '9 + 0']);
});

test('the name of a portrait never leaves its address', () => {
  assert.equal(faceAddress('3d/', 'rav'), '3d/assets/faces/rav.webp');
  assert.doesNotMatch(faceAddress('3d/', `x')"><img src=x onerror=alert(1)>`), /['"<> ]/);
});
