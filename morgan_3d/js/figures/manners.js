/**
 * What a figure does with its body: which movement it uses for standing, running, striking and so on. That depends on
 * what it carries and what it is; the movements themselves lie in assets/moves (people) or in its own file (animals).
 *
 * A move: { clip, mount, duration, loop, at, source, speed, then }; `mount` is the movement of the animal below, `at` the
 * moment a blow lands, a shot leaves or a spell is let go, seconds, `source` from where: a hand, 'r' or 'l', the 'tip' of
 * the weapon or the 'staff' in the left hand, `then` the move that follows at once: whoever was thrown on the ground gets up.
 */

const COMMON = {
  run: 'run',
  hit: ['one_hit', 'one_reel'],
  parry: ['one_parry'],
  death: ['fall_back', 'fall_face'],
  cast: 'cast',
  great: 'cast_big',
  talk: 'talk_armed',
  dazed: 'blind',
  blown: 'blown',
  /** Dies thrown through the air. */
  flung: 'blown',
  rise: 'rise',
  swept: 'swept',
};

/** Who fights with magic does it with the movement of a spell, near and far. */
const SPELLS = { strike: ['cast'], shoot: 'cast' };

/** With a shield on the arm: it stays before the chest, and nobody talks from behind it. */
const SHIELDED = {
  run: 'shield_run',
  cast: 'shield_cast',
  great: 'shield_cast',
  talk: 'shield_idle',
  dazed: 'shield_blind',
};

/** How they take a blow: a light one, and one that costs them a step. */
const struck = (kind) => ({ hit: [`${kind}_hit`, `${kind}_reel`] });

/** How a kind of weapon is held in a fight: the stance, in which all its blows, parries and hits begin and end. */
const fighting = (kind, ...blows) => ({
  ready: `${kind}_ready`,
  strike: blows.map((blow) => `${kind}_${blow}`),
  parry: [`${kind}_parry`],
  ...struck(kind),
});

const MANNERS = {
  sword: { ...COMMON, ...fighting('one', 'slash', 'rise', 'back', 'stab'), stand: 'guard_stand' },
  shield: { ...COMMON, ...fighting('shield', 'rise', 'smash', 'stab'), ...SHIELDED, stand: 'shield_idle' },
  club: { ...COMMON, ...fighting('one', 'slash', 'back', 'smash'), stand: ['club_a', 'club_b', 'club_c'] },
  axe: { ...COMMON, ...fighting('two', 'smash', 'slash', 'sweep'), stand: 'axe_idle', run: 'axe_run' },
  spear: {
    ...COMMON,
    ...fighting('spear', 'stab', 'smash'),
    stand: 'spear_idle',
    run: 'spear_run',
    talk: 'staff_talk',
  },
  /** A spear in one hand and a shield on the other arm. */
  pike: {
    ...COMMON,
    ...fighting('pike', 'stab'),
    ...SHIELDED,
    stand: 'pike_idle',
    run: 'pike_run',
    talk: 'pike_idle',
  },
  /** A long staff in both hands: it is led like a spear. */
  staff: {
    ...COMMON,
    ...fighting('spear', 'smash', 'stab'),
    stand: 'staff_stand',
    run: 'staff_run',
    talk: 'staff_talk',
  },
  /** A staff that does not strike: whoever knows magic fights with it. */
  mage: {
    ...COMMON,
    ...SPELLS,
    stand: 'staff_stand',
    run: 'staff_run',
    parry: ['two_parry'],
    talk: 'staff_talk',
  },
  wand: { ...COMMON, stand: 'guard_stand', ready: 'one_ready', ...SPELLS },
  /** A weapon in the right hand, a staff in the left one. */
  pair: {
    ...COMMON,
    ...fighting('pair', 'slash', 'stab'),
    stand: 'pair_idle',
    run: 'pair_run',
    cast: 'pair_cast',
    great: 'pair_cast',
  },
  /** A bow, which goes to the side when somebody comes near: then he fights with a knife. */
  bow: { ...COMMON, ...fighting('pair', 'stab', 'slash'), stand: 'bow_idle', run: 'pair_run', shoot: 'bow_shot' },
  aim: {
    ...COMMON,
    ...struck('aim'),
    parry: ['two_parry'],
    stand: 'aim_idle',
    run: 'aim_run',
    strike: ['two_smash'],
    shoot: 'aim_shot',
  },
  tube: {
    ...COMMON,
    ...struck('tube'),
    parry: ['two_parry'],
    stand: 'tube_idle',
    run: 'aim_run',
    strike: ['two_smash'],
    shoot: 'tube_shot',
  },
  claw: { ...COMMON, stand: 'idle', strike: ['dead_claw'] },
  dead: {
    ...COMMON,
    ...struck('dead'),
    stand: 'dead_idle',
    run: 'dead_run',
    strike: ['dead_claw'],
    parry: ['dead_hit'],
  },
  brute: {
    ...COMMON,
    ...struck('brute'),
    stand: 'brute_idle',
    run: 'brute_run',
    strike: ['brute_swing', 'brute_slash'],
    death: 'brute_fall',
    flung: 'brute_fall',
    talk: 'brute_idle',
  },
  hover: {
    ...COMMON,
    ...struck('hover'),
    stand: 'hover_idle',
    run: 'hover_move',
    strike: ['hover_cast'],
    shoot: 'hover_cast',
    parry: ['hover_idle'],
    death: 'hover_fall',
    flung: 'hover_fall',
    cast: 'hover_cast',
    great: 'hover_cast',
    talk: 'hover_idle',
    dazed: 'hover_blind',
    blown: 'hover_reel',
  },
  rider: {
    stand: 'ride_idle',
    run: 'ride_run',
    strike: ['ride_strike'],
    parry: ['ride_parry'],
    hit: 'ride_hit',
    death: 'ride_fall',
    flung: 'ride_fall',
    cast: 'ride_cast',
    great: 'ride_cast',
    talk: 'ride_idle',
    dazed: 'ride_blind',
    blown: 'ride_hit',
  },
  beast: {
    stand: 'idle',
    run: 'run',
    strike: ['attack'],
    parry: ['hit'],
    hit: 'hit',
    death: 'death',
    flung: 'death',
    cast: 'attack',
    great: 'attack',
    talk: 'idle',
    blown: 'hit',
  },
};
/** A staff in one hand and a shield at the side: the staff is raised, the shield stays down and keeps him on his feet. */
MANNERS.warden = {
  ...MANNERS.mage,
  strike: ['cast_big'],
  shoot: 'cast_big',
  cast: 'cast_big',
  parry: ['one_parry'],
  blown: 'one_reel',
  death: 'fall_back',
};
MANNERS.lance = { ...MANNERS.rider, strike: ['ride_lance'], parry: ['ride_hit'] };
/** An edge on a shaft as long as its bearer: who talks stands it beside him, hanging down it would go through him. */
MANNERS.halberd = { ...MANNERS.axe, talk: 'staff_talk' };
/** A brute with a club, which lies on his shoulder. */
MANNERS.maul = {
  ...MANNERS.brute,
  ...struck('maul'),
  stand: 'maul_ready',
  strike: ['maul_smash', 'maul_slash', 'maul_back'],
  talk: 'maul_ready',
};
/** One of the dead who has a weapon in the hand. */
MANNERS.eater = { ...MANNERS.dead, strike: ['one_smash', 'one_back'] };
/** Stands in a cart, also while it drives: he throws what he fights with, and there is no room to fall. */
MANNERS.driver = {
  ...MANNERS.club,
  strike: ['one_smash'],
  shoot: 'one_smash',
  run: 'club_a',
  blown: 'one_reel',
  death: 'slump',
  flung: 'slump',
};
/** What they throw instead of striking; those with a torch or a staff of fire throw flames. */
const CASTERS = ['mage', 'warden', 'wand', 'hover', 'driver'];
const FLAMES = ['fire_staff', 'magic_torch', 'flask'];

/** Movements of the animal under a rider. */
const BELOW = {
  stand: 'idle',
  run: 'run',
  strike: 'attack',
  parry: 'hit',
  hit: 'hit',
  death: 'death',
  flung: 'death',
  cast: 'idle',
  great: 'attack',
  talk: 'idle',
  blown: 'hit',
};
const WEAPONS = {
  club: ['cudgel', 'war_mace', 'sea_club', 'morning_star', 'flask'],
  axe: ['double_axe', 'executioner_axe', 'golden_axe', 'flame_axe', 'halberd', 'hook_staff', 'skull_club', 'bone_axe'],
  spear: ['lance', 'war_lance', 'war_spear', 'royal_spear', 'trident', 'harpoon', 'boarding_hook', 'torch_pole'],
  staff: [
    'jester_staff',
    'mage_staff',
    'fork_staff',
    'monk_staff',
    'fire_staff',
    'cross_staff',
    'red_staff',
    'scythe_staff',
    'skull_staff',
    'magic_torch',
  ],
};
const KIND_OF = Object.fromEntries(Object.entries(WEAPONS).flatMap(([kind, ids]) => ids.map((id) => [id, kind])));

/** Axes as long as a spear. */
const LONG = ['halberd', 'hook_staff'];

/** Weapons and shields of wood and bone; no staff throws sparks either. */
const DULL = [
  'cudgel',
  'sea_club',
  'skull_club',
  'troll_club',
  'bone_axe',
  'torch_pole',
  'wand',
  'flask',
  'shield_bone',
];

/** What is only in the right hand in some movements: `drawn`, or as long as an arrow is on the string (extras.js). */
const SIDE_ARMS = {
  bow: [
    {
      id: 'hunting_knife',
      hand: 'r',
      joint: 'sideArm',
      drawn: Object.values(fighting('pair', 'stab', 'slash')).flat(),
    },
    { id: 'arrow', hand: 'r', joint: 'arrow' },
  ],
};

/** From where a spell or a shot leaves in a movement: the open hand, the tip of the raised staff; else the right hand. */
const SOURCES = {
  cast: 'l',
  pair_cast: 'staff',
  cast_big: 'tip',
  shield_cast: 'tip',
  ride_cast: 'tip',
  hover_cast: 'tip',
};

/** Whether both hands hold the weapon in a movement of people. */
export const isTwoHanded = (clip) => /^(axe|two|spear|aim|tube)_/.test(clip);

/** When somebody lies on the ground in a movement: at its 'start', at its 'end', or null; riders fall from their seat. */
export const liesAt = (clip) =>
  clip === 'rise' ? 'start' : /^(fall_back|fall_face|blown|brute_fall|hover_fall|death)$/.test(clip) ? 'end' : null;

/** Whether the weapon goes across in a movement of people, not along its shaft: what is in front must hit. */
export const isStroke = (clip) =>
  /^(ride_strike|(one|shield|pair|two|maul|spear)_(slash|rise|back|smash|sweep))$/.test(clip);

/** The manner of a look (data/looks.json) worn by a figure of a family. */
export function mannerOf(look, { family, manner }) {
  if (look.mount === 'war_cart') return 'driver';
  if (look.mount) return look.weapon === 'lance' ? 'lance' : 'rider';
  if (family !== 'man') return 'beast';
  if (look.hover) return 'hover';
  if (manner) return manner === 'brute' && look.weapon ? 'maul' : manner;
  if (look.bow) return 'bow';
  if (look.gun) return look.gun === 'fire_tube' ? 'tube' : 'aim';
  if (!look.weapon) return 'claw';
  if (look.weapon === 'wand') return 'wand';
  const kind = KIND_OF[look.weapon] ?? 'sword';
  if (kind === 'staff') return look.weapon === 'monk_staff' ? 'staff' : look.shield ? 'warden' : 'mage';
  if (KIND_OF[look.left] === 'staff') return 'pair';
  const isLong = LONG.includes(look.weapon);
  if (!look.shield) return isLong ? 'halberd' : kind;
  return kind === 'spear' || isLong ? 'pike' : 'shield';
}

/** What a leader with this look throws at those who run at him (effects/shots.js). */
export function thrownOf({ weapon }) {
  if (!weapon) return 'spit';
  return { club: 'mace', axe: 'axe', spear: 'spear', staff: 'spear' }[KIND_OF[weapon]] ?? 'sword';
}

/** What flies when a look of this manner fights from afar (effects/shots.js), null when it cannot. */
export function shotOf(look, manner) {
  if (CASTERS.includes(manner)) return FLAMES.includes(look.weapon) ? 'flame' : 'spark';
  return look.bow || look.fire ? 'arrow' : (look.gun ?? null);
}

/** Whether a look holds steel, which throws sparks where it meets other steel. */
export const hasSteel = ({ weapon, shield }) =>
  [weapon, shield].some((id) => id && KIND_OF[id] !== 'staff' && !DULL.includes(id));

/** What the blows of a kind of weapon do to a body, see scene/wounds.js. */
const HARMS = { sword: 'cut', axe: 'cleave', club: 'crush', spear: 'pierce', staff: 'crush' };

/** What the blow of a look does to a body; the claws of a beast that is taller than a man are great edges. */
export function harmOf({ weapon, bow, gun, fire }, manner) {
  if (FLAMES.includes(weapon) || (fire && weapon === 'torch_pole')) return 'burn';
  if (!weapon) return manner === 'brute' ? 'cleave' : gun ? 'crush' : 'pierce';
  return DULL.includes(weapon) || bow ? 'crush' : HARMS[KIND_OF[weapon] ?? 'sword'];
}

/** What somebody of a manner has in the hand for a while; nothing for most. */
export const sideArmsOf = (manner) => SIDE_ARMS[manner] ?? [];

/** Whether a manner fights with magic, also when the enemy stands before it. */
export const isCaster = (manner) => CASTERS.includes(manner);

/**
 * All moves of a manner, by role; `clips` and `below` tell duration, loop and moments of the movements. A movement that
 * is not there is replaced by standing. Whoever wears a robe falls on his back.
 */
export function movesOf(manner, clips, below = null, isRobed = false) {
  const names = { ...MANNERS[manner] };
  if (isRobed) names.death = [names.death].flat().filter((clip) => clip !== 'fall_face');
  const move = (role, clip) => {
    const known = clips[clip] ? clip : [names.stand].flat()[0];
    const { duration, loop, speed_mps: speed = 0, hit_s, loose_s, cast_s } = clips[known];
    const at = hit_s ?? loose_s ?? cast_s ?? duration * 0.45;
    const made = { clip: known, duration, loop, speed, at, source: SOURCES[known] ?? 'r' };
    if (!below) return made;
    const under = below[BELOW[role]] ? BELOW[role] : 'idle';
    return { ...made, mount: under, stride: below[under].duration, speed: below[under].speed_mps ?? speed };
  };
  const roles = Object.keys(COMMON).concat('stand', 'ready', 'strike', 'shoot');
  const own = ['ready', 'shoot']; // not everybody has these
  const moves = Object.fromEntries(
    roles
      .filter((role) => names[role] || !own.includes(role))
      .map((role) => [role, [names[role] ?? names.stand].flat().map((clip) => move(role, clip))]),
  );
  for (const thrown of moves.blown) if (liesAt(thrown.clip)) [thrown.then] = moves.rise;
  return moves;
}
