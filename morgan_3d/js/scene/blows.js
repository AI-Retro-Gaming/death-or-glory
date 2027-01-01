import * as THREE from 'three';
import { harmOfShot } from '../effects/shots.js';
import { meetingOf } from '../figures/exchange.js';
import { direction } from './wounds.js';

const HEAVY = 2.2;
/** How many of the blows that nobody wards off meet steel, when both hold it. */
const GLANCES = 0.2;
/** How far behind a man a shot comes down that goes past him, metres. */
const PAST = 1.8;
/** From the middle of a chest to the skin, as a part of his height. */
const DEEP = 0.12;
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
   * A blow of one man at another lands after `late` seconds, wherever the two stand by then.
   * @param {{ blow?: object, ward?: object | null }} [how] with what, and how it is warded off (figures/exchange.js)
   */
  async clash(man, foe, late, { blow = {}, ward = null } = {}) {
    const isStopped = !!ward || (man.body.steel && foe.body.steel && Math.random() < GLANCES);
    this.#harm(man, foe, blow.line);
    const { hurt } = foe;
    if (late > 0) await this.#clock.wait(late);
    const at = this.#where(man, foe, isStopped, ward && meetingOf(blow, foe, man));
    if (!isStopped) this.#wounds.strike(man, foe, at, hurt);
    else if (man.body.steel && foe.body.steel) this.#effects.clash(at, { heavy: hurt.heavy });
    if (hurt.heavy) this.#effects.dust(foe.x, foe.z, { count: 5, size: 0.7 });
    void this.#sounds.make('clash', at, { ...this.#voice(man, 'clash'), of: foe.party?.look });
  }

  /**
   * @param {{ misses?: boolean, seconds?: number, thrown?: string }} [how] whether it goes past him, how long it flies,
   *   and what flies when he has nothing that shoots
   */
  async shot(man, foe, late, { source }, { misses = Math.random() < 0.3, seconds, thrown = 'arrow' } = {}) {
    await this.#clock.wait(late); // it leaves from where the hand has got to by then
    const from = man.body.source(source, new THREE.Vector3());
    const to = foe.body.chest(new THREE.Vector3());
    if (misses) {
      const past = PAST / Math.max(PAST, Math.hypot(to.x - from.x, to.z - from.z));
      to.x += (to.x - from.x) * past + spread(1.2);
      to.z += (to.z - from.z) * past + spread(1.2);
      to.y = this.#posts().top(to.x, to.z);
    }
    const kind = man.body.shoots ?? thrown;
    const harm = harmOfShot(kind);
    const blood = this.#wounds.flow(foe, harm);
    const lands = this.#effects.shot(kind, from, to, { misses, seconds, blood });
    if (!misses) {
      foe.hurt = { way: direction(man, foe), harm, heavy: false };
      void this.#wounds.mark(foe, harm, lands);
    }
    void this.#sounds.make('shot', from, this.#voice(man, 'shot'));
  }

  /** A man is about to fall, by the hand of another if somebody stands before him. */
  fall(man, late = 0, by = null) {
    this.#cry(man, late);
    if (by) this.#harm(by, man);
    void this.#wounds.die(man, late);
  }

  /** Somebody who fights on has been hurt badly. */
  hurt(man) {
    this.#cry(man, 0);
    this.#wounds.hurt(man);
  }

  /** Where a blow is seen to land: where the weapons meet, between the two, or on the skin of the one it hits. */
  #where(man, foe, isStopped, meeting) {
    const at = foe.body.chest(new THREE.Vector3());
    if (meeting) return at.copy(meeting);
    const from = man.body.chest(new THREE.Vector3());
    if (isStopped) at.lerp(from, 0.38);
    else
      at.add(
        from
          .sub(at)
          .setY(0)
          .setLength(foe.body.height * DEEP),
      );
    return at.setY(at.y + spread(0.5));
  }

  /** What the weapon of one does to another, and on which line it comes. */
  #harm(man, foe, line) {
    foe.hurt = { way: direction(man, foe), harm: man.body.harm, heavy: man.body.height > HEAVY };
    if (line) foe.hurt.line = line;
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
