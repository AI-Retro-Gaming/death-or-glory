/**
 * What a figure does with its body: which movement it uses for standing, running, striking and so on. That depends on
 * what it carries and what it is; the movements themselves lie in assets/moves (people) or in its own file (animals).
 *
 * A move: { clip, mount, stride, beat, duration, loop, at, source, speed, rate, line, reach, length, met, then, isThrust }; `mount`
 * is the movement of the animal below, which lasts `stride` seconds and has its own moment of the blow at `beat`; `at` the
 * moment a blow lands or is warded off, a shot leaves or a spell is let go, seconds, `source` from where: a hand, 'r' or
 * 'l', the 'tip' of the weapon or the 'staff' in the left hand, `then` the move that follows at once: whoever was thrown
 * on the ground gets up. `rate`: how fast it is played if not as usual. `against`: the lines on which a movement gets him
 * out of the way of a blow. For `line`, `reach`, `length`, `lunge`, `high` and `met`, the blow that is stopped, see
 * exchange.js.
 */

/** How he gets along: in a hurry, and slowly. */
const gait = (kind) => ({ run: `${kind}run`, trot: `${kind}trot` });
/** Whoever has only one way of getting along. */
const plods = (run) => ({ run, trot: null });

/** There is a ward for each line on which a blow can come. */
const wards = (kind) => ['left', 'high', 'right', 'low'].map((line) => `${kind}_ward_${line}`);
const warding = (kind) => ({ parry: wards(kind) });
/** Whoever is struck from a side shows it; a heavy blow costs him a step. */
const shaken = (kind) => ({ hit: ['hit', 'hit_left', 'hit_right', 'reel'].map((hit) => `${kind}_${hit}`) });

/** The falls in a direction: two that begin with the right foot in front, and the same two with the left one. */
const falls = (to) => ['', '_b'].flatMap((which) => ['', '_m'].map((side) => `die_${to}${which}${side}`));

const COMMON = {
  ...gait(''),
  ...warding('blade'),
  ...shaken('blade'),
  /** Everybody falls as the blow throws him, from the foot he stands on. */
  death: ['back', 'sink', 'left', 'right', 'high', 'low', 'leg', 'front'].flatMap(falls),
  cast: 'mage_bolt',
  great: 'mage_storm',
  talk: 'talk_armed',
  dazed: 'blind',
  blown: 'blown',
  /** Dies thrown through the air. */
  flung: falls('thrown'),
  rise: 'rise',
  swept: 'swept',
};

/** Who fights with magic does it with the movements of spells, near and far. */
const conjuring = (kind, ...spells) => {
  const clips = spells.map((spell) => `${kind}_${spell}`);
  return { ready: `${kind}_ready`, strike: clips, shoot: clips, ...shaken(kind) };
};

/** With a shield on the arm: it stays before the chest, and nobody talks from behind it. */
const SHIELDED = {
  ...gait('shield_'),
  cast: 'shield_cast',
  great: 'shield_cast',
  talk: 'shield_idle',
  dazed: 'shield_blind',
};

/** The blows of those on foot against somebody high above the ground: they go up to a rider, past the animal. */
const UPWARD = {
  blade: ['slash', 'smash', 'stab'],
  shield: ['slash', 'smash', 'stab'],
  two: ['smash', 'slash', 'back'],
  spear: ['stab', 'thrust', 'sweep'],
  pike: ['stab', 'thrust'],
  pair: ['stab', 'slash', 'smash'],
  wolf: ['right', 'left', 'leap'],
  brute: ['right', 'left', 'slam'],
  stone: ['fist', 'fist_b', 'slam'],
  dead: ['right', 'left'],
  claw: ['right', 'left'],
  maul: ['smash', 'sweep', 'back'],
  eater: ['smash', 'slash', 'back'],
};
/** And against what creeps and crawls. */
const DOWNWARD = {
  blade: ['slash', 'smash', 'stab'],
  shield: ['slash', 'smash', 'stab'],
  two: ['smash', 'slash', 'sweep'],
  spear: ['stab', 'thrust', 'smash'],
  pike: ['stab', 'thrust'],
  pair: ['stab', 'slash', 'smash'],
  wolf: ['right', 'left', 'leap'],
  brute: ['right', 'left', 'slam'],
  stone: ['fist', 'slam', 'smash'],
  dead: ['right', 'left'],
  claw: ['right', 'left'],
  maul: ['smash', 'sweep', 'slam'],
  eater: ['smash', 'slash'],
};

/**
 * How a kind of weapon is used in a fight: the stance, in which all its blows, wards and hits begin and end. Every blow
 * comes on a line (exchange.js).
 */
const fighting = (kind, ...blows) => ({
  ready: `${kind}_ready`,
  strike: blows.map((blow) => `${kind}_${blow}`),
  strikeHigh: UPWARD[kind]?.map((blow) => `${kind}_up_${blow}`),
  strikeLow: DOWNWARD[kind]?.map((blow) => `${kind}_low_${blow}`),
  ...warding(kind),
  ...shaken(kind),
});

/** With a sword or a club in one hand. */
const FENCING = fighting('blade', 'slash', 'sweep', 'smash', 'back', 'stab');

/** With nothing in the hand there is nothing that could stop a blow: whoever is quick gets out of its way. */
const dodging = (kind, ...ways) => ({ parry: ways.map((way) => `${kind}_${way}`) });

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
    ...conjuring('mage', 'bolt', 'tip', 'storm'),
    ...warding('mage'),
    stand: ways('staff_stand'),
    ...gait('staff_'),
    cast: 'mage_bless',
    great: 'mage_ground',
    talk: 'staff_talk',
  },
  /** The same with a stick as short as a hand, which stops no blade. */
  wand: {
    ...COMMON,
    ...conjuring('mage', 'bolt', 'tip', 'storm'),
    ...dodging('claw', 'dodge', 'sway'),
    stand: ways('guard_stand').slice(0, 2),
    cast: 'mage_bless',
    great: 'mage_ground',
  },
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
  claw: {
    ...COMMON,
    ...fighting('claw', 'right', 'left', 'push'),
    ...dodging('claw', 'dodge', 'sway'),
    stand: ways('idle'),
  },
  dead: {
    ...COMMON,
    ...fighting('dead', 'right', 'left', 'both'),
    ...dodging('dead', 'dodge', 'duck'),
    stand: ways('dead_idle'),
    ...plods('dead_run'),
  },
  /** Large and strong: what he strikes with is as good as a weapon, and his arms stop one. */
  brute: {
    ...COMMON,
    ...fighting('brute', 'right', 'left', 'slam', 'push'),
    stand: ways('brute_idle'),
    ...plods('brute_run'),
    talk: 'brute_idle',
  },
  /** A mage who floats above the ground. */
  hover: {
    ...COMMON,
    ...conjuring('hover', 'bolt', 'tip', 'storm'),
    ...warding('hover'),
    stand: 'hover_idle',
    ...plods('hover_move'),
    death: 'hover_fall',
    flung: 'hover_fall',
    cast: 'hover_bless',
    great: 'hover_ground',
    talk: 'hover_idle',
    dazed: 'hover_blind',
    blown: 'hover_reel',
  },
  /** On the back of an animal with a weapon in one hand: down at whoever is on foot, level against whoever is as high. */
  rider: {
    ...fighting('ride', 'cut', 'back', 'rise', 'stab'),
    strikeHigh: ['cut', 'back', 'slash', 'stab'].map((blow) => `joust_${blow}`),
    parryHigh: wards('joust'),
    stand: 'ride_idle',
    run: 'ride_run',
    death: ['ride_fall', 'ride_fall_b', 'ride_fall_c'],
    flung: ['ride_fall', 'ride_fall_b'],
    cast: 'ride_cast',
    great: 'ride_cast',
    talk: 'ride_idle',
    dazed: 'ride_blind',
    blown: 'ride_reel',
  },
  beast: {
    stand: 'idle',
    run: 'run',
    strike: ['attack', 'attack_b'],
    parry: ['dodge', 'dodge_b'],
    hit: ['hit', 'hit_left', 'hit_right'],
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
  ...conjuring('warden', 'tip', 'storm'),
  ...warding('warden'),
  cast: 'warden_tip',
  great: 'warden_storm',
  blown: 'warden_reel',
};
MANNERS.lance = {
  ...MANNERS.rider,
  ...fighting('lance', 'stab', 'thrust'),
  strikeHigh: ['tilt_stab', 'tilt_thrust'],
  parryHigh: wards('tilt'),
  blown: 'lance_reel',
};
/** An edge on a shaft as long as its bearer: who talks stands it beside him, hanging down it would go through him. */
MANNERS.halberd = { ...MANNERS.axe, talk: 'staff_talk' };
/** Of stone: with fists, slowly and with all his weight. */
MANNERS.stone = { ...MANNERS.brute, ...fighting('stone', 'fist', 'fist_b', 'slam', 'smash') };
/** As large, but quick: he strikes with claws and leaps back before a blade. */
MANNERS.wolf = {
  ...MANNERS.brute,
  ...fighting('wolf', 'right', 'left', 'leap', 'rake'),
  ...dodging('wolf', 'dodge', 'dodge_b', 'duck'),
};
/** A brute with a club, which lies on his shoulder. */
MANNERS.maul = {
  ...MANNERS.brute,
  ...fighting('maul', 'smash', 'slam', 'sweep', 'back'),
  stand: 'maul_ready',
  talk: 'maul_ready',
};
/** One of the dead who has a weapon in the hand. */
MANNERS.eater = { ...MANNERS.dead, ...fighting('eater', 'smash', 'slash', 'sweep', 'back') };
/** Stands in a cart, also while it drives: he throws over its boards and ducks behind them; there is no room to fall. */
MANNERS.driver = {
  ...COMMON,
  ...conjuring('cart', 'throw'),
  ...dodging('cart', 'duck'),
  hit: ['cart_hit', 'cart_hit_left', 'cart_hit_right'],
  stand: MANNERS.club.stand,
  ...plods('club_a'),
  cast: 'cart_throw',
  great: 'cart_throw',
  blown: 'cart_hit',
  death: 'slump',
  flung: 'slump',
};
/** What they throw instead of striking; those with a torch or a staff of fire throw flames. */
const CASTERS = ['mage', 'warden', 'wand', 'hover', 'driver'];
const FLAMES = ['fire_staff', 'magic_torch', 'flask'];

/** Movements of the animal under a rider: it is restless in a fight, steps into a blow, braces itself and shies. */
const BELOW = {
  stand: 'idle',
  ready: 'fight',
  run: 'run',
  strike: 'press',
  strikeHigh: 'press',
  strikeLow: 'press',
  shoot: 'press',
  met: 'press',
  parry: 'brace',
  parryHigh: 'brace',
  hit: 'shy',
  death: 'death',
  flung: 'death',
  cast: 'idle',
  great: 'attack',
  talk: 'idle',
  blown: 'shy',
};
/** So far to the left, degrees, somebody's animal is turned in a fight: then his weapon is free of its neck. */
const VEERS = { rider: 35, lance: 20 };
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
      drawn: withStopped(
        ['ready', 'strike', 'strikeHigh', 'strikeLow', 'parry', 'hit'].flatMap((role) => MANNERS.bow[role]),
      ),
    },
    { id: 'arrow', hand: 'r', joint: 'arrow' },
  ],
};

/** Whoever floats higher than that, metres, is as high as somebody on a horse. */
const FLOATS = 0.6;

/** Whoever wards off a blow or is struck begins so long before it lands, seconds. */
const ANSWERS = 0.2;

/** Whether both hands hold the weapon in a movement of people. */
export const isTwoHanded = (clip) => /^(axe|two|spear|aim|tube|maul|eater)_/.test(clip);

/** Whether a movement was made for an axe and is also used with a gun. */
export const isAxeWork = (clip) => clip.startsWith('two_');

/** When somebody lies on the ground in a movement: at its 'start', at its 'end', or null; riders fall from their seat. */
export const liesAt = (clip) =>
  clip === 'rise' ? 'start' : /^(blown|brute_fall|hover_fall|death|die_.*)$/.test(clip) ? 'end' : null;

/** Whether the weapon goes across in a movement of people, not along its shaft: what is in front must hit. */
export const isStroke = (clip) =>
  /^(one|blade|shield|pair|two|maul|eater|spear|ride|joust)_((up|low)_)?(cut|slash|rise|back|smash|slam|sweep)(_met)?$/.test(
    clip,
  );

/** Whether the point of the weapon goes first in a movement of people. */
const isThrust = (clip) => /_(stab|thrust)$/.test(clip);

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

/**
 * Where blows have to reach somebody, see Body: 'high' on an animal and for whoever floats far above the ground, for a
 * beast what its movements (`own`) say; null for whoever is as tall as a man.
 */
export function levelOf({ mount, hover = 0 }, manner, own) {
  if (mount || hover > FLOATS) return 'high';
  return (manner === 'beast' && own.idle.level) || null;
}

/** What a leader with this look throws at those who run at him (effects/shots.js). */
export function thrownOf({ weapon }) {
  if (!weapon) return 'spit';
  return { club: 'mace', axe: 'axe', spear: 'spear', staff: 'spear' }[KIND_OF[weapon]] ?? 'sword';
}

/** What the guns shoot (effects/shots.js). */
const LOADS = { bolt_gun: 'bolt', rifle: 'bullet', fire_tube: 'ball' };

/** What flies when a look of this manner fights from afar (effects/shots.js), null when it cannot. */
export function shotOf({ weapon, bow, gun, fire }, manner) {
  if (CASTERS.includes(manner)) return FLAMES.includes(weapon) ? 'flame' : 'spark';
  if (bow) return fire ? 'fire' : 'arrow';
  return fire ? 'flame' : (LOADS[gun] ?? null);
}

/** Whether a look holds steel, which throws sparks where it meets other steel. */
export const hasSteel = ({ weapon, shield }) =>
  [weapon, shield].some((id) => id && KIND_OF[id] !== 'staff' && !DULL.includes(id));

/** What the blows of a kind of weapon do to a body, see scene/wounds.js. */
const HARMS = { sword: 'cut', axe: 'cleave', club: 'crush', spear: 'pierce', staff: 'crush' };
/** And blows without any. */
const HARMS_BARE = { brute: 'cleave', wolf: 'cleave', stone: 'crush', claw: 'cut', dead: 'cut' };

/**
 * What the blow of a look does to a body; whoever is made of fire (`burns`) sets him alight, and the claws of a beast
 * that is taller than a man are great edges.
 */
export function harmOf({ weapon, bow, gun, fire }, manner, burns = false) {
  if (burns || FLAMES.includes(weapon) || (fire && weapon === 'torch_pole')) return 'burn';
  if (!weapon) return HARMS_BARE[manner] ?? (gun ? 'crush' : 'pierce');
  return DULL.includes(weapon) || bow ? 'crush' : HARMS[KIND_OF[weapon] ?? 'sword'];
}

/** What somebody of a manner has in the hand for a while; nothing for most. */
export const sideArmsOf = (manner) => SIDE_ARMS[manner] ?? [];

/** How far an animal is turned to the left of the enemy under somebody who fights, radians. */
export const veerOf = (manner) => ((VEERS[manner] ?? 0) * Math.PI) / 180;

/** Whether a manner fights with magic, also when the enemy stands before it. */
export const isCaster = (manner) => CASTERS.includes(manner);

/**
 * All moves of a manner, by role; `clips` and `below` tell duration, loop and moments of the movements. A movement that
 * is not there is replaced by standing. Whoever wears a robe falls on his back, and nobody changes his feet to fall.
 */
export function movesOf(manner, clips, below = null, isRobed = false) {
  const names = { ...MANNERS[manner] };
  const isOnFace = (clip) => clips[clip]?.lies === 'face';
  const foot = clips[[names.ready ?? names.stand].flat()[0]]?.foot;
  const fits = (clip) => !foot || !clips[clip]?.foot || clips[clip].foot === foot;
  for (const role of ['death', 'flung']) names[role] = [names[role]].flat().filter(fits);
  if (isRobed) names.death = names.death.filter((clip) => !isOnFace(clip));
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
      lunge_m: lunge,
      high_m: high,
      against,
      hand,
      rate,
    } = clips[known];
    const isAnswer = role === 'hit' || role.startsWith('parry');
    const at = hit_s ?? loose_s ?? cast_s ?? (isAnswer ? ANSWERS : duration * 0.45);
    const made = { clip: known, duration, loop, speed, at, source: hand ?? 'r' };
    Object.assign(made, line && { line, reach }, length && { length }, lunge && { lunge }, high && { high });
    Object.assign(made, rate && { rate }, against && { against }, isThrust(known) && { isThrust: true });
    if (role.startsWith('strike') && clips[`${known}_met`]) made.met = move('met', `${known}_met`);
    if (!below) return made;
    const under = below[BELOW[role]] ? BELOW[role] : 'idle';
    const { duration: stride, hit_s: beat, speed_mps: pace } = below[under];
    return { ...made, mount: under, stride, beat: beat ?? null, speed: pace ?? speed };
  };
  const own = ['trot', 'ready', 'shoot', 'strikeHigh', 'strikeLow', 'parryHigh']; // not everybody has these
  const roles = Object.keys(COMMON).concat('stand', 'strike', own.slice(1));
  const moves = Object.fromEntries(
    roles
      .filter((role) => names[role] || !own.includes(role))
      .map((role) => [role, [names[role] ?? names.stand].flat().map((clip) => move(role, clip))]),
  );
  for (const thrown of moves.blown) if (liesAt(thrown.clip)) [thrown.then] = moves.rise;
  return moves;
}
