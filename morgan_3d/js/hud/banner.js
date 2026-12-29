import { escaped } from '../game/text.js';
import { Memory, element } from './dom.js';

/** So many rounds before the last one the banner warns. */
const SOON = 5;

/** Upper left: round, whose turn it is, gold. */
export class Banner {
  #memory = new Memory();

  constructor(base, words) {
    this.words = words;
    this.element = element(`<div class="at top-left"><div class="banner">
      <span class="round"></span><span class="turn"></span>
      <span class="gold"><img alt="" src="${base}images/coin.webp"><b></b></span><span class="note"></span>
    </div></div>`);
  }

  show({ round, lastRound, gold, isEnemyTurn, title }) {
    if (!this.#memory.isNew('all', round, lastRound, gold, isEnemyTurn, title)) return;
    const { words } = this;
    const put = (name, text) => (this.element.querySelector(name).innerHTML = escaped(text));
    this.element.firstElementChild.classList.toggle('foe', isEnemyTurn);
    put('.round', `${words.round} ${round}`);
    put('.turn', isEnemyTurn ? words.enemyTurn : words.yourTurn);
    put('.gold b', `${gold} ${words.gold}`);
    put('.note', lastRound ? `${title} · ${words.lastRound(lastRound)}` : title);
    this.element.querySelector('.note').classList.toggle('soon', lastRound > 0 && lastRound - round < SOON);
  }
}
