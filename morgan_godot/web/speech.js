// speech.js: plays the recordings of the texts for src/ui/WebSpeechDeck.gd, one at a time; a file beside the game is
// heard while it is still being loaded. A plain script in the head of the page.
(() => {
  /** So long a voice takes to fall silent when it is cut off, seconds. */
  const FALL = 0.09;
  const context = new AudioContext();
  const all = new GainNode(context);
  all.connect(context.destination);
  /** What is being read, { sound, out }, or null */
  let voice = null;
  let resting = false;

  // Sound may only begin after the player has touched something.
  const wake = () => resting || context.resume();
  ['pointerdown', 'keydown'].forEach((type) => addEventListener(type, wake, { capture: true }));

  window.morganSpeech = {
    /** Calls `done()` when the recording is over or cannot be played, but not when it is stopped. */
    start(url, done) {
      const sound = new Audio(new URL(url, document.baseURI).href);
      const out = new GainNode(context);
      context.createMediaElementSource(sound).connect(out).connect(all);
      const mine = { sound, out };
      const end = () => {
        if (voice !== mine) return;
        voice = null;
        done();
      };
      voice = mine;
      sound.onended = end;
      sound.play().catch((error) => {
        if (voice === mine && !resting) console.warn('The text could not be read:', url, error);
        if (!resting) end();
      });
    },

    stop() {
      if (!voice) return;
      const { sound, out } = voice;
      voice = null;
      out.gain.setValueAtTime(1, context.currentTime);
      out.gain.linearRampToValueAtTime(0, context.currentTime + FALL);
      setTimeout(() => sound.pause(), FALL * 1000);
    },

    /** How loud everything is, 0 to 1. */
    volume(level) {
      all.gain.value = level;
    },

    /** The game rests or goes on. */
    rest(on) {
      resting = on;
      if (on) voice?.sound.pause();
      else voice?.sound.play();
      if (on) context.suspend();
      else context.resume();
    },
  };
})();
