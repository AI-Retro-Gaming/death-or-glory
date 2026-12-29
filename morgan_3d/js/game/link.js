/**
 * The conversation with the game (src/app/ViewLink.gd): what it tells goes to who listens for that
 * type, what the player wants goes to it.
 */
export class Link {
  #send;
  #listeners = new Map();
  #answers = new Map();
  #asked = 0;

  /** @param {(message: object) => void} send takes a message to the game */
  constructor(send) {
    this.#send = send;
  }

  on(type, listener) {
    this.#listeners.set(type, listener);
    return this;
  }

  /** Returns what the listener returns: a promise when it takes longer. */
  receive(message) {
    if (message.type !== 'answer') return this.#listeners.get(message.type)?.(message);
    this.#answers.get(message.id)?.({ ...message.answer, ok: message.ok });
    this.#answers.delete(message.id);
  }

  /** What an own figure can do; for any leader also the cells it commands. */
  choices(unit) {
    return this.#ask({ type: 'ask', unit });
  }

  /** The walk of an own figure to a cell it can reach. */
  way(unit, [x, y]) {
    return this.#ask({ type: 'way', unit, x, y });
  }

  /** An action of the game (AgentBridge.act). The answer has `ok` and, if it was refused, `error`. */
  act(action, values) {
    return this.#ask({ type: 'act', action, ...values });
  }

  /** What the player does with a window or the turn; it has no answer. */
  order(name, values = {}) {
    this.#send({ type: 'order', name, ...values });
  }

  /** The event with this number has been shown: the game goes on. */
  shown(n) {
    this.#send({ type: 'shown', n });
  }

  /** The open window of the game is on screen. */
  opened() {
    this.#send({ type: 'opened' });
  }

  /** The player sees the battlefield the game has told of. */
  arrived() {
    this.#send({ type: 'arrived' });
  }

  /** Something is to be heard on the battlefield (scene/sounds.js). */
  cue(values) {
    this.#send({ type: 'cue', ...values });
  }

  sound(name) {
    this.#send({ type: 'sound', name });
  }

  /** There is nothing on screen any more: the game shows the battle itself. */
  lost() {
    this.#send({ type: 'lost' });
  }

  rest(on) {
    this.#send({ type: 'rest', on });
  }

  #ask(message) {
    const id = ++this.#asked;
    return new Promise((resolve) => {
      this.#answers.set(id, resolve);
      this.#send({ ...message, id });
    });
  }
}
