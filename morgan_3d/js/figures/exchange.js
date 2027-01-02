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
/** So much nearer or farther than he stands somebody goes for a blow, metres, if his movement does not say it. */
const LUNGE = 0.6;
/** So high the blows are aimed at somebody of a level (see Body), and so far whoever flies rises or sinks for one, metres. */
const AIMS = { high: 1.9, low: 0.62 };
const AIM = 1.35;
const RISES = 0.9;
/** How much of its length in front the body of a beast has to the sides, and how far from it a warded blow ends, metres. */
const SIDEWARDS = 0.3;
const SHORT = 0.3;
/** So far from somebody who gets out of its way a blow goes past him, metres. */
const PAST = 0.2;

/** So long at least a movement is seen before the next one begins, and so long after its moment, seconds. */
const SEEN = 0.45;
const FOLLOWS = 0.38;

/** In the middle of something: a movement that breaks off before its moment looks like a twitch. */
export const isBusy = ({ acting }) => !!acting && acting.time + acting.from < Math.max(SEEN, acting.move.at + FOLLOWS);

const any = (list) => list[Math.floor(Math.random() * list.length)];

/** What everybody did last: nobody strikes twice in the same way while he knows another one. */
const last = new WeakMap();
const another = (man, list) => {
  const others = list.filter(({ clip }) => clip !== last.get(man));
  const move = any(others.length ? others : list);
  last.set(man, move.clip);
  return move;
};

const fitting = (list, wanted) => {
  const fit = list.filter(({ line }) => line === wanted);
  return fit.length ? fit : list.filter(({ line }) => !line);
};

/** How far a blow reaches with what somebody has in the hand, metres; it was made for a weapon of the usual length. */
const farOf = ({ reach = 0, length }, { size, weapon }) => (reach + (length && weapon ? weapon - length : 0)) * size;

/** What somebody has against this enemy: who sits on a horse is struck in another way than somebody on foot, or a rat. */
export const blowsAt = (foe, { moves }) =>
  ({ high: moves.strikeHigh, low: moves.strikeLow })[foe.body.level] ?? moves.strike;
const wardsAgainst = (man, { moves }) => (man.body.level === 'high' && moves.parryHigh) || moves.parry;

/** So far from his place the body of somebody begins for who stands there, metres. */
function frontOf({ x, z, yaw, body: { front } }, man) {
  if (!front) return 0;
  return front * Math.max(front > 0 ? SIDEWARDS : 0, Math.cos(yaw - Math.atan2(man.x - x, man.z - z)));
}

/** How far from him an enemy has to stand so that his blows land, metres; a short weapon is no reason to crowd. */
export const reachOf = ({ moves, body }) =>
  Math.max(
    body.casts ? AWAY : NEAR,
    ...moves.strike.map((blow) => Math.max(farOf(blow, body), (blow.reach ?? 0) * body.size)),
  );

const within = (most, metres) => Math.min(most, Math.max(-most, metres));

/**
 * How much nearer he has to go for a blow, or how much less near, so that it reaches the other and does not go through
 * him, and how much higher if he flies; null where nobody can step aside or nothing is known.
 * @returns {{ x: number, y: number, z: number } | null} metres
 */
export function lungeOf(blow, man, foe) {
  if (!blow.reach || man.y !== null || foe.y !== null) return null;
  const [x, z] = [foe.x - man.x, foe.z - man.z];
  const far = Math.hypot(x, z);
  const steps = within(blow.lunge ?? LUNGE, far - frontOf(foe, man) - farOf(blow, man.body)) / Math.max(far, 0.1);
  const aim = (AIMS[foe.body.level] ?? AIM) * foe.body.size;
  return { x: x * steps, y: blow.high ? within(RISES, aim - blow.high * man.body.size) : 0, z: z * steps };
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

/** Where somebody was struck, seen from himself: in a leg, from a side, or on the line of a blow from the front. */
function lineOf({ way, line, place }, yaw) {
  const [ahead, left] = [way.x * Math.sin(yaw) + way.z * Math.cos(yaw), way.x * Math.cos(yaw) - way.z * Math.sin(yaw)];
  if (place?.region === 'leg') return 'leg';
  if (ahead > 0.6) return 'behind';
  if (Math.abs(left) > 0.75) return left > 0 ? 'right' : 'left';
  return line ?? 'front';
}

/**
 * How somebody falls: as the blow throws him, if his way to fight knows such a fall.
 * @param {object[]} falls moves
 * @param {{ way: { x: number, z: number }, line?: string, place?: { region: string } } | null} hurt see Man.hurt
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

/** The ward somebody tries who is deceived: it closes the line on which no blow comes. */
const WRONG = { left: 'right', right: 'left', high: 'low', low: 'high' };
/** So much later than the blow it was meant for comes what saves nobody, seconds: a ward, and a leap out of the way. */
const TOO_LATE = { ward: 0.04, leap: 0.2 };

/** What somebody does against a blow that will strike him: { ward, late }; null if he knows nothing that could fail. */
export function failing({ line }, man, foe) {
  const wards = wardsAgainst(man, foe);
  const wrong = wards.find((ward) => ward.line && ward.line === WRONG[line]);
  if (wrong) return { ward: wrong, late: TOO_LATE.ward };
  const leaps = wards.filter(({ against }) => against?.includes(line));
  return leaps.length ? { ward: any(leaps), late: TOO_LATE.leap } : null;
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
    touching(
      man.body.holds({ ...blow, at: blow.at + later }, [blow.source]),
      foe.body.holds({ ...ward, at: ward.at + later }),
    );
  const { far, at } = touch(0);
  const round = foe.body.isShielded ? ROUND.map(touch).filter(({ miss }) => miss < ON) : [];
  const farthest = Math.max(far, ...round.map((other) => other.far));
  const reach = Math.max(farthest / man.body.size, blow.reach - CLOSER);
  const [left, up, ahead] = at;
  const between = ahead + (reach * man.body.size - far) / 2; // they may stay a little short of each other
  return { ...blow, reach, length: undefined, meets: [left, up, between].map((metres) => metres / foe.body.size) };
}

/**
 * A blow, and what is done against it: { blow, ward }; ward is null when it lands. A ward for its line stops it. Whoever
 * has nothing to stop it with gets out of its way, and it goes on through the air; what no weapon stops, the claws of a
 * beast, ends short of the one who wards it off.
 */
export function exchange(man, foe, isWarded) {
  const blow = another(man, blowsAt(foe, man));
  if (!isWarded) return { blow, ward: null };
  const wards = wardsAgainst(man, foe);
  const ward = blow.met && wards.find(({ line }) => line === blow.line);
  if (ward) return { blow: stopped(blow.met, ward, man, foe), ward };
  const ways = wards.filter(({ against }) => against?.includes(blow.line));
  const short = (metres) => ({ ...blow, reach: blow.reach && blow.reach + metres });
  if (ways.length) return { blow: short(PAST), ward: any(ways) };
  const fit = fitting(wards, blow.line);
  return { blow: short(SHORT), ward: any(fit.length ? fit : wards) };
}
