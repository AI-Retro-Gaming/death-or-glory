// music.js: plays the new recordings of the music for src/ui/WebMusicDeck.gd. The browser decodes a file beside the
// game, and a loop has no gap. A plain script in the head of the page.
(() => {
  const KEPT = 2;
  const context = new AudioContext();
  const all = new GainNode(context);
  all.connect(context.destination);
  /** url -> promise of the decoded file, the last used one at the end */
  const files = new Map();
  let voices = [];
  let resting = false;

  // Sound may only begin after the player has touched something.
  const wake = () => resting || context.resume();
  ['pointerdown', 'keydown'].forEach((type) => addEventListener(type, wake, { capture: true }));

  async function decode(url) {
    const answer = await fetch(new URL(url, document.baseURI));
    if (!answer.ok) throw new Error(`${url}: ${answer.status}`);
    return context.decodeAudioData(await answer.arrayBuffer());
  }

  function decoded(url) {
    const file = files.get(url) ?? decode(url);
    files.delete(url);
    files.set(url, file);
    while (files.size > KEPT) files.delete(files.keys().next().value);
    return file;
  }

  /** A volume that goes in a line from one value to another. */
  function slope(from, to, at, seconds) {
    const gain = new GainNode(context, { gain: from });
    gain.gain.setValueAtTime(from, at);
    gain.gain.linearRampToValueAtTime(to, at + seconds);
    return gain;
  }

  window.morganMusic = {
    /** Calls `done(url, ok)` when the file can be started. */
    prepare(url, done) {
      decoded(url).then(
        () => done(url, true),
        (error) => {
          console.warn('The music could not be loaded:', error);
          files.delete(url);
          done(url, false);
        },
      );
    },

    /** Starts a loop at the second `from`, after `delay` seconds, rising to `level` in `rise` seconds. */
    async start(url, from, delay, rise, level) {
      const voice = { begin: context.currentTime + delay, from };
      voices.push(voice);
      const buffer = await decoded(url);
      if (voice.ended) return;
      voice.begin = Math.max(voice.begin, context.currentTime);
      voice.length = buffer.duration;
      voice.source = new AudioBufferSourceNode(context, { buffer, loop: true });
      voice.out = new GainNode(context);
      voice.source
        .connect(slope(0, level, voice.begin, rise))
        .connect(voice.out)
        .connect(all);
      voice.source.start(voice.begin, from);
    },

    /** Lets what plays fade in `fall` seconds, after `delay` seconds; what has not begun yet does not begin. */
    stop(delay, fall) {
      const at = context.currentTime + delay;
      voices.forEach((voice) => {
        voice.ended = true;
        if (!voice.source) return;
        if (voice.begin > context.currentTime) return voice.source.stop();
        voice.out.gain.setValueAtTime(1, at);
        voice.out.gain.linearRampToValueAtTime(0, at + fall);
        voice.source.stop(at + fall);
      });
      voices = [];
    },

    /** How loud everything is, 0 to 1. */
    volume(level) {
      all.gain.value = level;
    },

    /** The second at which the piece is, -1 when none plays. */
    position() {
      const voice = voices.at(-1);
      const played = voice?.source ? context.currentTime - voice.begin : -1;
      return played < 0 ? -1 : (voice.from + played) % voice.length;
    },

    /** The game rests or goes on. */
    rest(on) {
      resting = on;
      if (on) context.suspend();
      else context.resume();
    },
  };
})();
