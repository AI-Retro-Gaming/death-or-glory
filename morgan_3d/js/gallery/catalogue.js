import { signOf } from '../game/spells.js';
import { nameOf } from './words.js';

/** The hands that hold something: how data/looks.json calls it. */
const HANDS = ['weapon', 'shield', 'left', 'gun'];
/** Who shows a weapon: somebody plain, so that one looks at it. */
const BEARER = { figure: 'guard' };

const handOf = (id) => (id.startsWith('shield_') ? 'shield' : id === 'bow' ? 'left' : 'weapon');

/**
 * Everything the gallery can show, by kinds: { kind, id, name, picture | sign }.
 * @param {object} names data/names.json
 * @param {object} looks data/looks.json
 */
export function catalogue(names, looks, language) {
  const at = language === 'de' ? 0 : 1;
  const weapons = new Set(
    Object.values(looks.looks).flatMap((look) => HANDS.map((hand) => look[hand]).filter(Boolean)),
  );
  if (Object.values(looks.looks).some((look) => look.bow)) weapons.add('bow');
  return {
    figure: Object.entries(looks.looks).map(([id, look]) => ({
      kind: 'figure',
      id,
      name: names.looks[id]?.[at] ?? nameOf(look.figure ?? look.among[0], language),
      picture: `assets/men/${id}.webp`,
    })),
    weapon: [...weapons].sort().map((id) => ({ kind: 'weapon', id, name: nameOf(id, language) })),
    spell: names.spells.map(({ id, name }) => ({ kind: 'spell', id: `${id}`, name: name[at], sign: signOf(id) })),
    thing: names.things.map(({ id, name }) => ({ kind: 'thing', id, name: name[at] })),
    land: names.lands.map(({ level, name }) => ({ kind: 'land', id: `${level}`, name: `${level}. ${name[at]}` })),
  };
}

/** A look for each weapon: somebody who holds it. */
export const bearer = (id) => ({ ...BEARER, [handOf(id)]: id });

/** Leaders have sheets of their own (ol, el), the others are men of a squad. */
export const isLeader = (look) => look[1] === 'l';
