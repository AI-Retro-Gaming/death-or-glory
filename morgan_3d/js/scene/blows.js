import * as THREE from 'three';
import { harmOfShot } from '../effects/shots.js';
import { meetingOf } from '../figures/exchange.js';
import { direction } from './wounds.js';

const HEAVY = 2.2;
/** How many of the blows that nobody wards off meet steel, when both hold it. */
const GLANCES = 0.2;
/** How far behind a man a shot comes down that goes past him, metres, and how far before his chest what he wards off. */
const PAST = 1.8;
const BEFORE = 0.55;
/** From the middle of a body to the skin, and as far up or down a wound is from a joint, as a part of his height. */
const DEEP = 0.12;
/** The point of an edge does not cut, it goes in. */
const PIERCING = { cut: 'pierce', cleave: 'pierce' };
const spread = (width) => (Math.random() - 0.5) * width;

/** What a fight leaves behind: sparks, dust and wounds where blows land, shots, the number of the lost, and its sounds. */
export class Blows {
  #clock;
  #effects;
  #posts;
  #numbers;
  #sounds;
  #wounds;

  /**
   * @param {object} parts
   * @param {import('../play/clock.js').Clock} parts.clock
   * @param {import('../effects/effects.js').Effects} parts.effects
   * @param {() => import('../figures/posts.js').Posts} parts.posts
   * @param {(troop: object, number: number) => void} parts.numbers shows a number over a troop
   * @param {import('./sounds.js').Sounds} parts.sounds
   * @param {import('./wounds.js').Wounds} parts.wounds
   */
  constructor({ clock, effects, posts, numbers, sounds, wounds }) {
    this.#clock = clock;
    this.#effects = effects;
    this.#posts = posts;
    this.#numbers = numbers;
    this.#sounds = sounds;
    this.#wounds = wounds;
  }

  /**
   * A blow of one man at another lands after `late` seconds, wherever the two stand by then, or goes through the air.
   * @param {{ blow?: object, ward?: object | null }} [how] with what, and how it is warded off (figures/exchange.js)
   */
  async clash(man, foe, late, { blow = {}, ward = null } = {}) {
    if (ward?.against) return;
    const isStopped = !!ward || (man.body.steel && foe.body.steel && Math.random() < GLANCES);
    this.#harm(man, foe, blow);
    const { hurt } = foe;
    if (late > 0) await this.#clock.wait(late);
    const at = isStopped ? this.#between(man, foe, ward && meetingOf(blow, foe, man)) : this.#skin(foe, hurt);
    if (!isStopped) this.#wounds.strike(man, foe, at, hurt);
    else if (man.body.steel && foe.body.steel) this.#effects.clash(at, { heavy: hurt.heavy });
    if (hurt.heavy) this.#effects.dust(foe.x, foe.z, { count: 5, size: 0.7 });
    void this.#sounds.make('clash', at, { ...this.#voice(man, 'clash'), of: foe.party?.look });
  }

  /**
   * @param {{ misses?: boolean, isStopped?: boolean, seconds?: number, thrown?: string }} [how] whether it goes past him
   *   or bursts on what he holds against it, how long it flies, and what flies when he has nothing that shoots
   */
  async shot(man, foe, late, { source }, how = {}) {
    const { misses = Math.random() < 0.3, isStopped = false, seconds, thrown = 'arrow' } = how;
    await this.#clock.wait(late); // it leaves from where the hand has got to by then
    const from = man.body.source(source, new THREE.Vector3());
    const to = foe.body.chest(new THREE.Vector3());
    if (misses) {
      const past = PAST / Math.max(PAST, Math.hypot(to.x - from.x, to.z - from.z));
      to.x += (to.x - from.x) * past + spread(1.2);
      to.z += (to.z - from.z) * past + spread(1.2);
      to.y = this.#posts().top(to.x, to.z);
    }
    if (isStopped) to.lerp(from, BEFORE / Math.max(2 * BEFORE, to.distanceTo(from)));
    const kind = man.body.shoots ?? thrown;
    const harm = harmOfShot(kind);
    const blood = isStopped ? null : this.#wounds.flow(foe, harm);
    const lands = this.#effects.shot(kind, from, to, { misses, seconds, blood });
    if (!misses && !isStopped) {
      foe.hurt = { way: direction(man, foe), harm, heavy: false };
      void this.#wounds.mark(foe, harm, lands);
    }
    void this.#sounds.make('shot', from, this.#voice(man, 'shot'));
  }

  /** A man is about to fall, by the blow of another if somebody stands before him. */
  fall(man, late = 0, by = null, blow = {}) {
    this.#cry(man, late);
    if (by) this.#harm(by, man, { line: blow.line, isThrust: blow.isThrust });
    else if (man.hurt) this.#wound(man, man.hurt);
    void this.#wounds.die(man, late);
  }

  /** Somebody who fights on has been hurt badly. */
  hurt(man) {
    this.#cry(man, 0);
    this.#wounds.hurt(man);
  }

  /** Where a blow is stopped: where the weapons meet, or between the two. */
  #between(man, foe, meeting) {
    const at = foe.body.chest(new THREE.Vector3());
    if (meeting) return at.copy(meeting);
    at.lerp(man.body.chest(new THREE.Vector3()), 0.38);
    return at.setY(at.y + spread(0.5));
  }

  /** Where a blow that lands now is seen on the skin of the one it hits. */
  #skin(foe, hurt) {
    const { at, edge } = this.#wound(foe, hurt);
    const deep = foe.body.height * DEEP;
    const rise = Math.max(-deep, Math.min(deep, edge.y - at.y));
    return new THREE.Vector3(at.x - hurt.way.x * deep, at.y + rise, at.z - hurt.way.z * deep);
  }

  /** Finds out where somebody is wounded: where the weapon is when the blow lands, or when he falls by it. */
  #wound(foe, hurt) {
    if (!hurt.from) return null;
    const found = foe.body.struck(hurt.from());
    hurt.place ??= found.place;
    return found;
  }

  /** What the weapon of one does to another, on which line it comes, and `from` where: where it is now. */
  #harm(man, foe, blow) {
    const { harm, height } = man.body;
    foe.hurt = { way: direction(man, foe), harm: (blow.isThrust && PIERCING[harm]) || harm, heavy: height > HEAVY };
    if (blow.line) foe.hurt.line = blow.line;
    if (blow.clip) foe.hurt.from = () => man.body.edges(blow);
  }

  #cry(man, late) {
    void this.#sounds.make('cry', man.body.chest(new THREE.Vector3()), this.#voice(man, 'cry'), late);
  }

  #voice({ party }, what) {
    return { by: party?.look, own: party?.sounds?.[what] };
  }

  lost(troop, number) {
    this.#numbers(troop, number);
  }
}
