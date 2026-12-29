/** The sign on the badge of a squad says how it fights (figures/manners.js). */
const MARKS = {
  sword: 'sword',
  shield: 'sword',
  club: 'club',
  axe: 'axe',
  halberd: 'axe',
  spear: 'spear',
  pike: 'spear',
  staff: 'mage',
  mage: 'mage',
  warden: 'mage',
  wand: 'mage',
  bow: 'bow',
  aim: 'gun',
  tube: 'gun',
  claw: 'claw',
  dead: 'skull',
  eater: 'skull',
  brute: 'troll',
  maul: 'troll',
  hover: 'mage',
  rider: 'rider',
  lance: 'rider',
  driver: 'rider',
  beast: 'claw',
};

export const markOf = (manner) => MARKS[manner] ?? 'sword';
