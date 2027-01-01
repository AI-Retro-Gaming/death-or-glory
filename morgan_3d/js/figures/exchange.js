/**
 * A blow and what is done against it. Some weapons have movements that are made for each other: a blow comes on a line,
 * a ward closes that line, and when both reach their moment at the same time the weapons meet. Such a blow has a second
 * way to end: stopped by the ward, it bounces off.
 */

/**
 * Where two weapons meet, seen from the one who wards the blow off; null when their movements are not made for each other.
 * @param {{ x: number, z: number, height: () => number, body: { size: number } }} foe
 * @param {{ x: number, z: number }} man who strikes
 */
export function meetingOf({ meets }, foe, man) {
  if (!meets) return null;
  const yaw = Math.atan2(man.x - foe.x, man.z - foe.z);
  const [left, up, ahead] = meets.map((metres) => metres * foe.body.size);
  return {
    x: foe.x + ahead * Math.sin(yaw) + left * Math.cos(yaw),
    y: foe.height() + up,
    z: foe.z + ahead * Math.cos(yaw) - left * Math.sin(yaw),
  };
}

/** How far apart two stand when nothing says how far their blows reach, metres; whoever fights with magic keeps away. */
export const NEAR = 0.84;
const AWAY = 2;
/** So much nearer or farther than he stands somebody goes for a blow, metres. */
const LUNGE = 0.6;

/** So long at least a movement is seen before the next one begins, and so long after its moment, seconds. */
const SEEN = 0.45;
const FOLLOWS = 0.38;

/** In the middle of something: a movement that breaks off before its moment looks like a twitch. */
export const isBusy = ({ acting }) => !!acting && acting.time + acting.from < Math.max(SEEN, acting.move.at + FOLLOWS);

const any = (list) => list[Math.floor(Math.random() * list.length)];

const fitting = (list, wanted) => {
  const fit = list.filter(({ line }) => line === wanted);
  return fit.length ? fit : list.filter(({ line }) => !line);
};

/** How far a blow reaches with what somebody has in the hand, metres; it was made for a weapon of the usual length. */
const farOf = ({ reach = 0, length }, { size, weapon }) => (reach + (length && weapon ? weapon - length : 0)) * size;

/** How far from him an enemy has to stand so that his blows land, metres; a short weapon is no reason to crowd. */
export const reachOf = ({ moves, body }) =>
  Math.max(
    body.casts ? AWAY : NEAR,
    ...moves.strike.map((blow) => Math.max(farOf(blow, body), (blow.reach ?? 0) * body.size)),
  );

/**
 * How much nearer he has to go for a blow, or how much less near, so that it reaches the other and does not go through
 * him; null where nobody can step aside or nothing is known.
 * @returns {{ x: number, z: number } | null} metres
 */
export function lungeOf(blow, man, foe) {
  if (!blow.reach || man.y !== null || foe.y !== null) return null;
  const [x, z] = [foe.x - man.x, foe.z - man.z];
  const far = Math.hypot(x, z);
  const share = Math.min(LUNGE, Math.max(-LUNGE, far - farOf(blow, man.body))) / Math.max(far, 0.1);
  return { x: x * share, z: z * share };
}

/**
 * So that the moment of a movement comes in so many seconds: he waits, or skips what there is no time for. Until it has
 * come he stays where he is.
 * @param {{ at: number }} move one of body.moves
 * @param {number} lands seconds
 * @param {{ rate: number, lead?: number }} how how fast it is, and how much of its beginning is never seen, seconds
 */
export function inTime({ at }, lands, { rate, lead = 0 }) {
  const wait = lands * rate - (at - lead);
  return { rate, late: Math.max(0, wait), from: lead + Math.max(0, -wait), isPlanted: true };
}

/** From where somebody was struck, seen from himself: the line of the blow when it came from the front. */
function lineOf({ way, line }, yaw) {
  const [ahead, left] = [way.x * Math.sin(yaw) + way.z * Math.cos(yaw), way.x * Math.cos(yaw) - way.z * Math.sin(yaw)];
  if (ahead > 0.6) return 'behind';
  if (Math.abs(left) > 0.75) return left > 0 ? 'right' : 'left';
  return line ?? 'front';
}

/**
 * How somebody falls: as the blow throws him, if his way to fight knows such a fall.
 * @param {object[]} falls moves
 * @param {{ way: { x: number, z: number }, line?: string } | null} hurt see Man.hurt
 * @param {number} yaw where he looks, radians
 */
export function fallOf(falls, hurt, yaw) {
  const line = hurt && lineOf(hurt, yaw);
  const fit = falls.filter((fall) => fall.line === line);
  return any(fit.length ? fit : falls);
}

/** How somebody shows that a blow has struck him. */
export function painOf({ moves }, { line } = {}) {
  const fit = fitting(moves.hit, line);
  return any(fit.length ? fit : moves.hit);
}

/** Somebody whose blow is stopped comes at most so much nearer than where it was made for, metres. */
const CLOSER = 0.25;
/** Two places that lie so far past each other, metres, are as good as two that meet, but a metre nearer to the men. */
const OUTER = 0.12;

/** Moments round the one in which a blow is stopped, seconds, and what still counts as on the shield, metres. */
const ROUND = [-0.04, 0.04, 0.08, 0.12, 0.16, 0.2];
const ON = 0.05;

/**
 * Where a weapon and what stops it touch first when two men who look at each other come nearer, how far apart they are
 * then, and how far past each other these two places lie, metres.
 */
function touching(blades, guards) {
  let first = { cost: Infinity };
  for (const blade of blades)
    for (const guard of guards) {
      const far = blade.z + guard.z;
      const miss = Math.hypot(blade.x + guard.x, blade.y - guard.y);
      const cost = miss - OUTER * far;
      if (cost < first.cost) first = { cost, far, miss, at: [guard.x, guard.y, guard.z] };
    }
  return first;
}

/**
 * A blow as it is stopped between these two. No man is built like another and everybody holds something else: where
 * their weapons meet, and how far apart they stand then, follows from how the two are seen in that moment. A blade slides
 * along another one and past it, but at no moment through a shield.
 */
function stopped(blow, ward, man, foe) {
  const touch = (later) =>
    touching(man.body.holds({ ...blow, at: blow.at + later }, ['r']), foe.body.holds({ ...ward, at: ward.at + later }));
  const { far, at } = touch(0);
  const round = foe.body.isShielded ? ROUND.map(touch).filter(({ miss }) => miss < ON) : [];
  const farthest = Math.max(far, ...round.map((other) => other.far));
  const reach = Math.max(farthest / man.body.size, blow.reach - CLOSER);
  const [left, up, ahead] = at;
  const between = ahead + (reach * man.body.size - far) / 2; // they may stay a little short of each other
  return { ...blow, reach, length: undefined, meets: [left, up, between].map((metres) => metres / foe.body.size) };
}

/** A blow, and the ward for its line when it is warded off: { blow, ward }; ward is null when it lands. */
export function exchange(man, foe, isWarded) {
  const blow = any(man.moves.strike);
  if (!isWarded) return { blow, ward: null };
  const ward = blow.met && foe.moves.parry.find(({ line }) => line === blow.line);
  return ward ? { blow: stopped(blow.met, ward, man, foe), ward } : { blow, ward: any(foe.moves.parry) };
}
