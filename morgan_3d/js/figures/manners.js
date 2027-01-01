/**
 * What a figure does with its body: which movement it uses for standing, running, striking and so on. That depends on
 * what it carries and what it is; the movements themselves lie in assets/moves (people) or in its own file (animals).
 *
 * A move: { clip, mount, duration, loop, at, source, speed, rate, line, reach, length, met, then }; `mount` is the movement
 * of the animal below, `at` the moment a blow lands or is warded off, a shot leaves or a spell is let go, seconds,
 * `source` from where: a hand, 'r' or 'l', the 'tip' of the weapon or the 'staff' in the left hand, `then` the move that
 * follows at once: whoever was thrown on the ground gets up. `rate`: how fast it is played if not as usual. For `line`,
 * `reach`, `length` and `met`, the blow that is stopped, see exchange.js.
 */

/** How he gets along: in a hurry, and slowly. */
const gait = (kind) => ({ run: `${kind}run`, trot: `${kind}trot` });
/** Whoever has only one way of getting along. */
const plods = (run) => ({ run, trot: null });

/** There is a ward for each line on which a blow can come. */
const warding = (kind) => ({ parry: ['left', 'high', 'right', 'low'].map((line) => `${kind}_ward_${line}`) });

const COMMON = {
  ...gait(''),
  ...warding('blade'),
  hit: ['one_hit', 'one_reel'],
  /** Everybody falls as the blow throws him. */
  death: ['back', 'left', 'right', 'high', 'low', 'front'].flatMap((to) => [`die_${to}`, `die_${to}_b`]),
  cast: 'cast',
  great: 'cast_big',
  talk: 'talk_armed',
  dazed: 'blind',
  blown: 'blown',
  /** Dies thrown through the air. */
  flung: ['die_thrown', 'die_thrown_b'],
  rise: 'rise',
  swept: 'swept',
};

/** Who fights with magic does it with the movement of a spell, near and far. */
const SPELLS = { strike: ['cast'], shoot: 'cast' };

/** With a shield on the arm: it stays before the chest, and nobody talks from behind it. */
const SHIELDED = {
  ...gait('shield_'),
  cast: 'shield_cast',
  great: 'shield_cast',
  talk: 'shield_idle',
  dazed: 'shield_blind',
};

/** How they take a blow: a light one, and one that costs them a step. */
const struck = (kind) => ({ hit: [`${kind}_hit`, `${kind}_reel`] });

/**
 * How a kind of weapon is used in a fight: the stance, in which all its blows, wards and hits begin and end. Every blow
 * comes on a line (exchange.js), and whoever is struck from a side shows it.
 */
const fighting = (kind, ...blows) => ({
  ready: `${kind}_ready`,
  strike: blows.map((blow) => `${kind}_${blow}`),
  ...warding(kind),
  hit: ['hit', 'hit_left', 'hit_right', 'reel'].map((hit) => `${kind}_${hit}`),
});

/** With a sword or a club in one hand. */
const FENCING = fighting('blade', 'slash', 'sweep', 'smash', 'back', 'stab');

/** Used with one hand where there is no room for steps. */
const STANDING = { ready: 'one_ready', parry: ['one_parry'], ...struck('one') };

/** With nothing in the hand there is nothing that could stop a blow: the arm goes up. */
const BARE = { parry: ['one_parry'] };

/** Three ways of standing with the same thing in the hand, so that a squad is not one man nine times. */
const ways = (clip) => [clip, `${clip}_b`, `${clip}_c`];

const MANNERS = {
  sword: { ...COMMON, ...FENCING, stand: ways('guard_stand') },
  shield: { ...COMMON, ...fighting('shield', 'slash', 'smash', 'stab'), ...SHIELDED, stand: ways('shield_idle') },
  club: {
    ...COMMON,
    ...FENCING,
    stand: ways('').flatMap((way) => ['club_a', 'club_b', 'club_c'].map((clip) => clip + way)),
  },
  axe: { ...COMMON, ...fighting('two', 'smash', 'slash', 'sweep', 'back'), stand: ways('axe_idle'), ...gait('axe_') },
  spear: {
    ...COMMON,
    ...fighting('spear', 'stab', 'thrust', 'smash', 'sweep'),
    stand: ways('spear_idle'),
    ...gait('spear_'),
    talk: 'staff_talk',
  },
  /** A spear in one hand and a shield on the other arm. */
  pike: {
    ...COMMON,
    ...fighting('pike', 'stab', 'thrust'),
    ...SHIELDED,
    stand: ways('pike_idle'),
    ...gait('pike_'),
    talk: 'pike_idle',
  },
  /** A long staff in both hands: it is led like a spear. */
  staff: {
    ...COMMON,
    ...fighting('spear', 'smash', 'sweep', 'stab'),
    stand: ways('staff_stand'),
    ...gait('staff_'),
    talk: 'staff_talk',
  },
  /** A staff that does not strike: whoever knows magic fights with it. */
  mage: {
    ...COMMON,
    ...SPELLS,
    stand: ways('staff_stand'),
    ...gait('staff_'),
    ...warding('spear'),
    talk: 'staff_talk',
  },
  wand: { ...COMMON, stand: ways('guard_stand').slice(0, 2), ready: 'one_ready', ...SPELLS },
  /** A weapon in the right hand, a staff in the left one. */
  pair: {
    ...COMMON,
    ...fighting('pair', 'slash', 'smash', 'stab'),
    stand: ways('pair_idle'),
    ...gait('pair_'),
    cast: 'pair_cast',
    great: 'pair_cast',
  },
  /** A bow, which goes to the side when somebody comes near: then he strikes and wards off with a knife. */
  bow: {
    ...COMMON,
    ...fighting('pair', 'stab', 'slash'),
    ...warding('bow'),
    stand: ways('bow_idle'),
    ...gait('pair_'),
    shoot: 'bow_shot',
  },
  /** A gun strikes like an axe when somebody comes near; `isAxeWork` tells in which movements. */
  aim: {
    ...COMMON,
    ...fighting('two', 'smash', 'slash'),
    stand: ways('aim_idle'),
    ...gait('aim_'),
    shoot: 'aim_shot',
  },
  tube: {
    ...COMMON,
    ...fighting('two', 'smash', 'slash'),
    stand: ways('tube_idle'),
    ...gait('aim_'),
    shoot: 'tube_shot',
  },
  claw: { ...COMMON, ...BARE, stand: ways('idle'), strike: ['dead_claw'] },
  dead: {
    ...COMMON,
    ...struck('dead'),
    stand: ways('dead_idle'),
    ...plods('dead_run'),
    strike: ['dead_claw'],
    parry: ['dead_hit'],
  },
  brute: {
    ...COMMON,
    ...BARE,
    ...struck('brute'),
    stand: ways('brute_idle'),
    ...plods('brute_run'),
    strike: ['brute_swing', 'brute_slash'],
    death: 'brute_fall',
    flung: 'brute_fall',
    talk: 'brute_idle',
  },
  hover: {
    ...COMMON,
    ...struck('hover'),
    stand: 'hover_idle',
    ...plods('hover_move'),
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
};
MANNERS.lance = { ...MANNERS.rider, strike: ['ride_lance'], parry: ['ride_hit'] };
/** An edge on a shaft as long as its bearer: who talks stands it beside him, hanging down it would go through him. */
MANNERS.halberd = { ...MANNERS.axe, talk: 'staff_talk' };
/** A brute with a club, which lies on his shoulder. */
MANNERS.maul = {
  ...MANNERS.brute,
  ...warding('blade'),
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
  ...STANDING,
  strike: ['one_smash'],
  shoot: 'one_smash',
  ...plods('club_a'),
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

/** Movements, and the blows among them also as they are when a ward stops them. */
const withStopped = (clips) => clips.flatMap((clip) => [clip, `${clip}_met`]);

/** What is only in the right hand in some movements: `drawn`, or as long as an arrow is on the string (extras.js). */
const SIDE_ARMS = {
  bow: [
    {
      id: 'hunting_knife',
      hand: 'r',
      joint: 'sideArm',
      drawn: withStopped(['ready', 'strike', 'parry', 'hit'].flatMap((role) => MANNERS.bow[role])),
    },
    { id: 'arrow', hand: 'r', joint: 'arrow' },
  ],
};

/** Whoever wards off a blow or is struck begins so long before it lands, seconds. */
const ANSWERS = 0.2;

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

/** Whether a movement was made for an axe and is also used with a gun. */
export const isAxeWork = (clip) => clip.startsWith('two_');

/** When somebody lies on the ground in a movement: at its 'start', at its 'end', or null; riders fall from their seat. */
export const liesAt = (clip) =>
  clip === 'rise' ? 'start' : /^(blown|brute_fall|hover_fall|death|die_.*)$/.test(clip) ? 'end' : null;

/** Whether the weapon goes across in a movement of people, not along its shaft: what is in front must hit. */
export const isStroke = (clip) =>
  /^(ride_strike|(one|blade|shield|pair|two|maul|spear)_(slash|rise|back|smash|sweep)(_met)?)$/.test(clip);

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
  const isOnFace = (clip) => clips[clip]?.lies === 'face';
  if (isRobed) names.death = [names.death].flat().filter((clip) => !isOnFace(clip));
  const move = (role, clip) => {
    const known = clips[clip] ? clip : [names.stand].flat()[0];
    const {
      duration,
      loop,
      speed_mps: speed = 0,
      hit_s,
      loose_s,
      cast_s,
      line,
      reach_m: reach,
      long_m: length,
      rate,
    } = clips[known];
    const isAnswer = role === 'parry' || role === 'hit';
    const at = hit_s ?? loose_s ?? cast_s ?? (isAnswer ? ANSWERS : duration * 0.45);
    const made = { clip: known, duration, loop, speed, at, source: SOURCES[known] ?? 'r' };
    Object.assign(made, line && { line, reach }, length && { length }, rate && { rate });
    if (role === 'strike' && clips[`${known}_met`]) made.met = move('met', `${known}_met`);
    if (!below) return made;
    const under = below[BELOW[role]] ? BELOW[role] : 'idle';
    return { ...made, mount: under, stride: below[under].duration, speed: below[under].speed_mps ?? speed };
  };
  const roles = Object.keys(COMMON).concat('stand', 'ready', 'strike', 'shoot');
  const own = ['trot', 'ready', 'shoot']; // not everybody has these
  const moves = Object.fromEntries(
    roles
      .filter((role) => names[role] || !own.includes(role))
      .map((role) => [role, [names[role] ?? names.stand].flat().map((clip) => move(role, clip))]),
  );
  for (const thrown of moves.blown) if (liesAt(thrown.clip)) [thrown.then] = moves.rise;
  return moves;
}
