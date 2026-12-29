import test from 'node:test';
import assert from 'node:assert/strict';
import { listen } from '../js/play/keys.js';

/** The keyboard of a view in which `open` (conversation, windows, display or parley) lies on top. */
function setUp(open = '', isWatching = false, isShowing = false) {
  const done = [];
  const note = (name) => () => done.push(name);
  const hud = {
    conversation: { isOpen: open === 'conversation', next: note('next page'), skip: note('skip') },
    windows: { isOpen: open === 'windows', key: (key) => key !== 'Tab' && done.push(`answer ${key}`) > 0 },
    display: { isOpen: open === 'display', toggle: note('display') },
    parley: { isOpen: open === 'parley' },
  };
  const player = { orders: () => [{ id: 'move' }, { id: 'fight' }], order: note('order'), cancel: () => false };
  let down;
  globalThis.addEventListener = (type, heard) => type === 'keydown' && (down = heard);
  listen({
    hud: () => hud,
    player,
    isAwake: () => true,
    isShowing: () => isShowing,
    isWatching: () => isWatching,
    act: (name) => done.push(name),
  });
  return (key, code = key, isWriting = false) => {
    let isTaken = false;
    done.length = 0;
    down({ key, code, target: { matches: () => isWriting }, preventDefault: () => (isTaken = true) });
    return [...done, isTaken ? 'taken' : 'left'];
  };
}

test('on the battlefield the keys give orders, the others are left to the camera', () => {
  const press = setUp();
  assert.deepEqual(press('Enter'), ['end', 'taken']);
  assert.deepEqual(press('Escape'), ['menu', 'taken']);
  assert.deepEqual(press('2'), ['order', 'taken']);
  assert.deepEqual(press('F3'), ['leader', 'taken']);
  assert.deepEqual(press('F9'), ['left']);
  assert.deepEqual(press('w', 'KeyW'), ['left']);
});

test('while a window asks something no key reaches the battlefield', () => {
  const press = setUp('windows');
  assert.deepEqual(press('Enter'), ['answer Enter', 'taken']);
  assert.deepEqual(press('Escape'), ['answer Escape', 'taken']);
  assert.deepEqual(press('Tab'), ['left']);
});

test('in a conversation the keys turn the page', () => {
  const press = setUp('conversation');
  assert.deepEqual(press('Enter'), ['next page', 'taken']);
  assert.deepEqual(press('Escape'), ['skip', 'taken']);
  assert.deepEqual(press('g', 'KeyG'), ['taken']);
});

test('the settings are closed with Escape and take nothing else', () => {
  const press = setUp('display');
  assert.deepEqual(press('Escape'), ['display', 'taken']);
  assert.deepEqual(press('Enter'), ['left']);
});

test('any key ends the flight over the land or a fight that is being shown, and does nothing else', () => {
  const press = setUp('', false, true);
  assert.deepEqual(press('Escape'), ['skip', 'taken']);
  assert.deepEqual(press('w', 'KeyW'), ['skip', 'taken']);
  assert.deepEqual(press('Shift'), ['left']);
  assert.deepEqual(press('n', 'KeyN'), ['music', 'taken']);
});

test('while somebody else plays the space bar stops and goes on, also over a conversation', () => {
  assert.deepEqual(setUp('', true)(' '), ['pause', 'taken']);
  assert.deepEqual(setUp('conversation', true)(' '), ['pause', 'taken']);
  assert.deepEqual(setUp('conversation', true)('Enter'), ['next page', 'taken']);
});

test('who writes to the language model gives no orders with it', () => {
  assert.deepEqual(setUp('', true)('t', 'KeyT'), ['talk', 'taken']);
  assert.deepEqual(setUp('conversation', true, true)('t', 'KeyT'), ['talk', 'taken']);
  assert.deepEqual(setUp('', false)('t', 'KeyT'), ['left']);
  assert.deepEqual(setUp('parley', true)('Escape'), ['talk', 'taken']);
  for (const key of ['t', ' ', 'Enter', 'm', 'Escape']) {
    assert.deepEqual(setUp('', true)(key, key, true), ['left']);
    assert.deepEqual(setUp('conversation', true)(key, key, true), ['left']);
  }
});
