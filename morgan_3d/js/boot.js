// boot.js: the 3D view beside the game's canvas. A plain script in the head of the page: the game looks for
// window.morganView when it starts (src/app/ViewPage.gd). The view itself is loaded with the first map it gets.
(() => {
  const base = new URL('..', document.currentScript.src).href;
  if (!document.createElement('canvas').getContext('webgl2')) return;

  const names = { three: `${base}lib/three.module.js`, 'three/addons/': `${base}lib/addons/` };
  const map = Object.assign(document.createElement('script'), { type: 'importmap' });
  map.textContent = JSON.stringify({ imports: names });
  document.head.append(map);

  const waiting = [];
  let toGame = () => {};
  const tell = (message) => toGame(JSON.stringify(message));
  let app = null;
  let loading = null;

  function load() {
    loading ??= import(`${base}js/app.js`)
      .then((module) => module.makeApp({ base, send: tell, renew }))
      .then((made) => {
        app = made;
        waiting.splice(0).forEach((message) => app.receive(message));
      });
    loading.catch((error) => {
      console.error('The 3D view could not start:', error);
      tell({ type: 'lost' });
    });
  }

  /** The graphics card holds nothing of the view any more: another one takes its place with the map that comes now. */
  function renew() {
    app.close();
    app = loading = null;
    tell({ type: 'loaded' });
  }

  window.morganView = {
    /** The game is there: `receive` takes what the view says, as JSON. */
    join(receive) {
      toGame = receive;
      tell({ type: 'loaded' });
    },
    receive(text) {
      const message = JSON.parse(text);
      if (app) return app.receive(message);
      waiting.push(message);
      if (message.type === 'map') load();
    },
  };
})();
