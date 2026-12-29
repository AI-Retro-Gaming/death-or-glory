// window.morgan (morgan_godot/web/agent.js): requests find their answers, and an assistant in the browser gets a tool.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const script = readFileSync(new URL('../../morgan_godot/web/agent.js', import.meta.url), 'utf8');
const tool = readFileSync(new URL('../../morgan_godot/data/play_tool.json', import.meta.url), 'utf8');

/** A page with the script in it, and the requests that have reached the game. */
function openPage(page = {}) {
  const window = {};
  vm.runInNewContext(script, { window, document: {}, navigator: {}, ...page });
  const requests = [];
  const start = () => window.morgan.join((...request) => requests.push(request), tool);
  return { morgan: window.morgan, requests, start };
}

const settle = () => new Promise((resolve) => setImmediate(resolve));

test('a request waits for the game and gets its own answer', async () => {
  const { morgan, requests, start } = openPage();
  const played = morgan.play({ orders: ['rest 9'] });
  const seen = morgan.legalActions(9);
  await settle();
  assert.equal(requests.length, 0);
  start();
  await settle();
  assert.deepEqual(requests, [
    [1, 'POST', '/api/play', '{"orders":["rest 9"]}'],
    [2, 'GET', '/api/legal_actions?unit_id=9', ''],
  ]);
  morgan.answer(2, '{"ok":true,"cells":[]}');
  morgan.answer(1, '{"ok":true,"kind":"question","text":"ROUND 1"}');
  assert.equal((await played).text, 'ROUND 1');
  assert.ok('cells' in (await seen));
});

test('a browser with an assistant gets play() as a tool', async () => {
  const tools = [];
  const { morgan, requests, start } = openPage({
    document: { modelContext: { registerTool: (one) => tools.push(one) } },
  });
  start();
  assert.equal(tools.length, 1);
  assert.equal(tools[0].name, 'play');
  assert.ok(tools[0].inputSchema.properties.orders);
  const done = tools[0].execute({});
  await settle();
  assert.deepEqual(requests, [[1, 'POST', '/api/play', '{}']]);
  morgan.answer(1, '{"ok":true,"text":"ROUND 1"}');
  assert.equal(await done, 'ROUND 1');
  const refused = tools[0].execute({ order: [] });
  await settle();
  morgan.answer(2, '{"ok":false,"error":"Unknown parameter: order"}');
  assert.equal(await refused, 'Not possible: Unknown parameter: order');
});
