import * as THREE from 'three';
import { Bout } from '../figures/bout.js';

const { degToRad, radToDeg } = THREE.MathUtils;
/** So wide is what the eye sees of the place, metres; from how far it looks, how steeply, and how high above the ground. */
const WIDE = 15.6;
const [AWAY, TILT, HEIGHT] = [22, 11, 1.35];
/** What is nearer to the eye than this is not drawn, metres, when nothing stands before the fight. */
const NEAREST = 1;
const WIDEST_LENS = 60;
/** Seconds of the curtain between the map and the battle screen, and at most of a fight. */
const CURTAIN = 0.22;
const LONGEST = 15;

/**
 * The battle screen: a fight seen from the side, the two parties to the left and to the right as in the original. It is
 * played on an open strip of the battlefield near its place, while the troops of the battlefield are off stage.
 */
export class Combat {
  #screen;
  #game;
  #clock;
  #hud;
  #isOpen = false;
  #isSkipped = false;

  /**
   * @param {object} parts
   * @param {import('./screen.js').Screen} parts.screen
   * @param {import('../game/field.js').Field} parts.game
   * @param {import('../play/clock.js').Clock} parts.clock
   * @param {() => import('../hud/hud.js').Hud} parts.hud
   */
  constructor({ screen, game, clock, hud }) {
    this.#screen = screen;
    this.#game = game;
    this.#clock = clock;
    this.#hud = hud;
  }

  get isOpen() {
    return this.#isOpen;
  }

  /** The player has seen enough. */
  skip() {
    this.#isSkipped = true;
  }

  /**
   * @param {object} report the two sides and the fight, see BattleReport.gd
   * @param {object} course what happens in it, see BattleCourse.gd
   */
  async show(report, course) {
    const { theatre } = this.#screen;
    const sides = { left: theatre.troop(report.left.id), right: theatre.troop(report.right.id) };
    if (sides.left?.alive.length && sides.right?.alive.length) {
      this.#isOpen = true;
      this.#isSkipped = false;
      await this.#stage(report, course, sides).finally(() => (this.#isOpen = false));
    }
    const [, ...before] = course.strengths[0];
    const [, ...after] = course.strengths.at(-1);
    [report.left.id, report.right.id].forEach((id, side) => theatre.lose(id, before[side] - after[side]));
  }

  async #stage(report, course, sides) {
    await this.#darken();
    const { bout, place } = this.#open(report, course, sides);
    this.#hud().veil(false);
    const { battle } = this.#hud();
    const isOver = () => {
      battle.count(bout.strengths);
      return bout.isOver || this.#isSkipped;
    };
    await this.#clock.until(isOver, LONGEST);
    battle.count(course.strengths.at(-1).slice(1));
    await this.#darken();
    this.#close(bout, place);
    this.#hud().veil(false);
  }

  /** Takes the troops off the stage and brings the two parties onto it. */
  #open(report, course, sides) {
    const { theatre, camera, field } = this.#screen;
    const hud = this.#hud();
    const place = field.arena(this.#wish(sides, report));
    const party = (side) => ({
      look: sides[side].look,
      sounds: report[side].sounds,
      recruit: (number) => sides[side].recruit(number),
    });
    const bout = new Bout({ course, place, left: party('left'), right: party('right'), blows: theatre.blows });
    theatre.interlude = bout;
    field.isMarked = false;
    camera.shoot(this.#view(place), true);
    hud.hush(true);
    hud.battle.show(this.#about(report.left), this.#about(report.right), bout.strengths);
    return { bout, place };
  }

  /** The battlefield is again as it was. */
  #close(bout, place) {
    const { theatre, camera, field } = this.#screen;
    const hud = this.#hud();
    hud.battle.hide();
    hud.hush(false);
    theatre.interlude = null;
    bout.leave();
    place.leave();
    field.isMarked = true;
    camera.release(true);
  }

  #darken() {
    this.#hud().veil(true);
    return this.#clock.wait(CURTAIN);
  }

  /** Where the fight is: at whom it is aimed, and in the water if somebody lives there. */
  #wish(sides, { fight }) {
    const { cell } = fight.att_left ? sides.right : sides.left;
    const isAfloat = Object.values(sides).some(({ mover }) => mover === 'aquatic');
    return { cell, isAfloat, isHidden: (x, y) => this.#game.isFogged(x, y) };
  }

  /** What hides the fight is cut off where it begins, but none of the ground that is in the picture. */
  #view({ x, z, yaw, open }) {
    const { posts } = this.#screen.field;
    const { aspect } = this.#screen.camera.camera;
    const target = new THREE.Vector3(x, Math.max(posts.floor(x, z), posts.waterLevel) + HEIGHT, z);
    const lens = Math.min(WIDEST_LENS, 2 * radToDeg(Math.atan(WIDE / 2 / AWAY / aspect)));
    const [sin, cos] = [Math.sin(degToRad(TILT)), Math.cos(degToRad(TILT))];
    const high = AWAY * sin + HEIGHT;
    const edge = AWAY * cos - high / Math.tan(degToRad(TILT + lens / 2));
    const near = Math.max(NEAREST, (AWAY * cos - Math.max(open, edge)) * cos + high * sin);
    return { target, distance: AWAY, yaw, tilt: TILT, lens, near };
  }

  /** What the frame says about a side. */
  #about(side) {
    const game = this.#game;
    const figure = game.figures.get(side.id);
    const leader = game.leader(figure);
    return {
      figure,
      leader: leader === figure ? null : leader,
      portrait: side.portrait,
      ground: { name: game.terrain(figure.x, figure.y).name, bonus: side.terrain },
      attack: [side.base_ap, side.bonus_ap],
      defense: [side.base_vp, side.bonus_vp],
    };
  }
}
