// agent.js: window.morgan, the game for scripts of its page. Every function returns a promise of the answer that a
// program on this computer gets over HTTP (src/app/AgentAPI.gd); await morgan.schema() describes them all. Where the
// browser lets a page offer tools to an assistant (WebMCP), play() is one. A plain script in the head of the page.
(() => {
  /** Who waits for an answer: the number of the request -> what gives it to him. */
  const waiting = new Map();
  let count = 0;
  let open;
  /** What takes a request to the game, as soon as the game is there. */
  const game = new Promise((resolve) => (open = resolve));

  async function ask(method, path, body) {
    const send = await game;
    return new Promise((resolve) => {
      count += 1;
      waiting.set(count, resolve);
      send(count, method, path, body === undefined ? '' : JSON.stringify(body));
    });
  }

  const play = (answer = {}) => ask('POST', '/api/play', answer);

  function offer(tool) {
    const assistant = document.modelContext ?? navigator.modelContext;
    assistant?.registerTool({
      ...tool,
      execute: async (answer) => {
        const { text, error } = await play(answer);
        return text ?? `Not possible: ${error}`;
      },
    });
  }

  window.morgan = {
    /** Hands in the answer to the last question and gets the next one: { ok, kind, text }. */
    play,
    /** One action of the player, e.g. { action: 'move', unit_id: 9, x: 20, y: 14 } or { action: 'advise' }. */
    act: (command) => ask('POST', '/api/act', command),
    state: () => ask('GET', '/api/state?ascii=1'),
    map: () => ask('GET', '/api/map'),
    legalActions: (figure) => ask('GET', `/api/legal_actions?unit_id=${figure}`),
    events: (since = 0) => ask('GET', `/api/events?since=${since}`),
    schema: () => ask('GET', '/api/schema'),

    /** For the game: `receive(number, method, path, body)` takes the requests, `tool` describes play() as JSON. */
    join(receive, tool) {
      open(receive);
      offer(JSON.parse(tool));
    },
    answer(number, text) {
      waiting.get(number)(JSON.parse(text));
      waiting.delete(number);
    },
  };
})();
