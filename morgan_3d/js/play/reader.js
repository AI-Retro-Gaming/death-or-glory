/** Seconds a banner stays before the game goes on. */
const BANNER = 1.1;
/** Between two pages the game closes its window for a moment; only after so many seconds the talk is over. */
const PAUSE = 0.25;
const TALK = ['dialogue', 'death'];

/** Shows the windows of the game: conversations, questions, records, banners. */
export class Reader {
  /** The window of the game that is open now, or null. */
  open = null;
  #parts;
  #skips = false;
  #turn = 0;

  /**
   * @param {object} parts
   * @param {import('../game/link.js').Link} parts.link
   * @param {import('../game/field.js').Field} parts.field
   * @param {import('./director.js').Director} parts.director
   * @param {import('./clock.js').Clock} parts.clock
   * @param {import('../hud/hud.js').Hud} parts.hud
   * @param {import('../scene/dialogue.js').Dialogue} parts.dialogue
   */
  constructor(parts) {
    this.#parts = parts;
  }

  /** @param {object} window as the game tells it; without `kind`: it is closed */
  async show(window) {
    const turn = ++this.#turn;
    const { director, hud, clock } = this.#parts;
    this.open = window.kind ? window : null;
    if (!this.open) return this.#close(turn);
    await director.quiet();
    if (turn !== this.#turn) return;
    this.#parts.link.opened();
    if (TALK.includes(window.kind)) return this.#talk(window);
    this.#endTalk();
    if (window.kind !== 'banner') return hud.windows.show(window);
    hud.windows.hide();
    hud.notes.call(window.text);
    await clock.wait(BANNER);
    if (turn === this.#turn) this.next();
  }

  /** The player has read it. */
  next() {
    if (this.open) this.#parts.link.order('advance');
  }

  /** Passes over the rest of the conversation. */
  skip() {
    this.#skips = true;
    this.next();
  }

  #talk(window) {
    if (this.#skips) return this.next();
    const { hud, dialogue, field } = this.#parts;
    hud.windows.hide();
    hud.hush(true);
    const name = /^\((.+)\)$/.exec(window.lines[0]?.trim() ?? '')?.[1];
    const who = [...field.figures.values()].find((figure) => figure.name === name);
    hud.conversation.show(window, who?.title ?? '', window.kind === 'death');
    return dialogue.show(window);
  }

  /** Something happens on the battlefield: a talk whose last page is closed does not wait for another one. */
  goOn() {
    if (!this.open) this.#endTalk();
  }

  async #close(turn) {
    this.#parts.hud.windows.hide();
    if (!this.#parts.hud.conversation.isOpen && !this.#skips) return;
    await this.#parts.clock.wait(PAUSE);
    if (turn === this.#turn) this.#endTalk();
  }

  #endTalk() {
    const { hud, dialogue } = this.#parts;
    this.#skips = false;
    if (!hud.conversation.isOpen) return;
    hud.conversation.close();
    hud.hush(false);
    dialogue.close();
  }

  /** The game is somewhere else now. */
  reset() {
    this.#turn++;
    this.open = null;
    this.#parts.hud.windows.hide();
    this.#endTalk();
  }
}
