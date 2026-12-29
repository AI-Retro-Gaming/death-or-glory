import * as THREE from 'three';

const { degToRad } = THREE.MathUtils;
/** The eyes are below the top of the head by this share of the height. */
const EYES = 0.08;
/** Before a speaker: turned away from where he looks, in the order in which one likes to see it, degrees. */
const TURNS = [20, -20, 42, -42, 65, -65];
/** … how far away, in heights of the speaker, and how much higher than his eyes, metres. */
const AWAY = [1.8, 1.35, 2.5, 1];
const ABOVE = [0.05, 0.7, 1.6];
/** Directions a speaker without a listener can look in: towards the south first, where the eye mostly is. */
const LOOKS = [0.25, -0.5, 1, -1.2, 1.8, -2, 2.6, -2.8];
/**
 * Over the left shoulder of the listener, for in his right hand he may hold a staff: behind him, beside him, above the
 * higher of the two, metres.
 */
const SHOULDERS = [
  [1.05, 0.62, 0.12],
  [0.8, 0.8, 0.5],
];
/** Nothing stands so near beside the eye, metres. */
const ELBOW = 0.35;

const ahead = (look) => new THREE.Vector3(Math.sin(look), 0, Math.cos(look));
const beside = (look) => new THREE.Vector3(Math.cos(look), 0, -Math.sin(look));

/** The point a man looks from. */
export function eyesOf({ body }) {
  return body.position.clone().setY(body.top - body.height * EYES);
}

/** What the eye has to see of a speaker: his face, his chest, his shoulders. */
function points(man, from) {
  const face = eyesOf(man);
  const side = face
    .clone()
    .sub(from)
    .setY(0)
    .normalize()
    .cross(new THREE.Vector3(0, 1, 0))
    .multiplyScalar(0.3);
  const chest = face.clone().setY(face.y - man.body.height * 0.28);
  return [face, chest, chest.clone().add(side), chest.clone().sub(side)];
}

/** Every place of the eye that shows a speaker well, the best ones first: { from, look }. */
function* places(man, listener) {
  const eyes = eyesOf(man);
  if (listener) {
    const his = eyesOf(listener);
    const look = Math.atan2(his.x - eyes.x, his.z - eyes.z);
    for (const [back, side, up] of SHOULDERS) {
      const from = his.clone().addScaledVector(ahead(look), back).addScaledVector(beside(look), -side);
      yield { from: from.setY(Math.max(his.y, eyes.y) + up), look };
    }
  }
  const looks = listener ? [Math.atan2(listener.x - man.x, listener.z - man.z)] : LOOKS;
  for (const up of ABOVE) {
    for (const look of looks) {
      for (const turn of TURNS) {
        for (const away of AWAY) {
          const from = eyes.clone().addScaledVector(ahead(look + degToRad(turn)), man.body.height * away);
          yield { from: from.setY(eyes.y + up), look };
        }
      }
    }
  }
}

/**
 * The place of the eye for a conversation: over the listener's shoulder or before the speaker, where nothing stands
 * between them. When every place is hidden, the one that shows most.
 * @param {object} man who speaks
 * @param {object | null} listener
 * @param {(from: THREE.Vector3, to: THREE.Vector3) => boolean} isClear nothing stands between two points
 * @returns {{ from: THREE.Vector3, look: number }}
 */
export function findShot(man, listener, isClear) {
  let best = null;
  let most = -1;
  for (const place of places(man, listener)) {
    const { from } = place;
    const wanted = points(man, from);
    const side = beside(Math.atan2(wanted[0].x - from.x, wanted[0].z - from.z)).multiplyScalar(ELBOW);
    const seen =
      wanted.filter((point) => isClear(from, point)).length +
      [side, side.clone().negate()].filter((elbow) => isClear(from.clone().add(elbow), wanted[0])).length;
    if (seen > most) [best, most] = [place, seen];
    if (most === wanted.length + 2) break;
  }
  return best;
}
