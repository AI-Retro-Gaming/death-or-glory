import * as THREE from 'three';

/** The place on a weapon whose way counts, metres from the hand. */
const END = 0.6;
/** So long before a stroke lands its way counts, seconds; what is slower than this share of the fastest does not. */
const WAY = 0.25;
const SLOW = 0.35;
/** A way that turns off by more than this from one moment to the next is another one, radians. */
const SHARP = 0.9;
/** When the weapon begins to turn and has turned, before the stroke lands; how long it stays so and takes to turn back. */
const TURN = { from: 0.3, to: 0.14, stays: 0.04, back: 0.35 };

const { smoothstep } = THREE.MathUtils;

/** How the end of a weapon goes from one moment to the next: how fast, and how far from its front, radians. */
function wayBetween(a, b) {
  const at = (matrix) => new THREE.Vector3(0, END, 0).applyMatrix4(matrix);
  const axis = (k) => new THREE.Vector3().setFromMatrixColumn(a, k).add(new THREE.Vector3().setFromMatrixColumn(b, k));
  const way = at(b).sub(at(a));
  const shaft = axis(1).normalize();
  const side = shaft.clone().cross(axis(2)).normalize();
  const front = side.clone().cross(shaft);
  const [x, z] = [way.dot(side), way.dot(front)];
  return { speed: Math.hypot(x, z), angle: Math.atan2(x, z) };
}

/**
 * The angles of the ways that count, { at: seconds, angle }, each less than half a turn from the one before: back from
 * where the stroke lands to where it set out. What turns off more sharply belongs to the backswing.
 */
function waysOf(hands, { hit, step }) {
  const all = hands.slice(1).map((hand, i) => ({ at: (i + 0.5) * step, ...wayBetween(hands[i], hand) }));
  const near = all.filter(({ at }) => at > hit - WAY && at < hit);
  const fastest = Math.max(...near.map(({ speed }) => speed));
  const ways = [];
  for (const { at, angle } of near.filter(({ speed }) => speed > SLOW * fastest).reverse()) {
    const last = ways[0]?.angle ?? 0;
    const turn = Math.atan2(Math.sin(angle - last), Math.cos(angle - last));
    if (ways.length && Math.abs(turn) > SHARP) break;
    ways.unshift({ at, angle: last + turn });
  }
  return ways;
}

function between(ways, time) {
  const next = ways.findIndex(({ at }) => at >= time);
  if (next <= 0) return ways.at(next).angle;
  const [a, b] = [ways[next - 1], ways[next]];
  return THREE.MathUtils.mapLinear(time, a.at, b.at, a.angle, b.angle);
}

/**
 * How far a weapon has to be turned about its shaft in every moment of a stroke, radians, so that its front (+z of the
 * hand: an edge, a hook) goes ahead when it lands and not its flat side.
 * @param {THREE.Matrix4[]} hands the hand that holds it, in every moment
 * @param {{ hit: number, step: number }} times when the stroke lands, and from one moment to the next, seconds
 */
export function turnsOf(hands, times) {
  const ways = waysOf(hands, times);
  return hands.map((_, i) => {
    const time = i * times.step;
    const before = times.hit - time;
    const share =
      before > 0 ? smoothstep(-before, -TURN.from, -TURN.to) : 1 - smoothstep(-before, TURN.stays, TURN.back);
    return ways.length ? share * between(ways, time) : 0;
  });
}
