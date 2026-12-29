const terms = {
  wiese: 'grass',
  baum: 'grass/broadleaf tree',
  wald: 'forest floor/fir',
  palme: 'sand/palm',
  berg: 'brown rock/mountain',
  hugel: 'brown rock/foothill',
  vulkan: 'ash/volcano',
  lava: 'ash/lava',
  dune: 'sand/dune',
  kaktus: 'sand/cactus',
  wuste: 'sand',
  strand: 'sand',
  kuste: 'sand',
  erde: 'dry earth',
  wadi: 'dry earth',
  sumpf: 'swamp',
  strasse: 'paved road',
  weg: 'dirt path',
  brucke: 'shallow water/bridge',
  schiff: "ship's deck",
  planke: "ship's deck/plank",
  mauer: 'cobbles/wall',
  turm: 'cobbles/square tower',
  tor: 'cobbles/gate',
  zaun: 'grass/fence',
  saule: 'cobbles/column',
  haus: 'grass/house',
  hutte: 'grass/hut',
  scheune: 'grass/barn',
  kapelle: 'grass/chapel',
  grab: 'grass/graves',
  brunnen: 'grass/well',
  tranke: 'grass/trough',
  hohle: 'cave floor',
  boden: 'dungeon floor',
  wand: 'dungeon floor/masonry',
  treppe: 'cobbles/stairs',
  aufgang: 'cobbles/stairs',
  truhe: 'cobbles/chest',
  tur: 'cobbles/door',
  mast: "ship's deck/mast",
  steuer: "ship's deck/helm",
  katapult: "ship's deck/catapult",
  riff: 'shallow water/reef',
  thron: 'cobbles/throne',
  feuer: 'dry earth/camp fire',
  podest: 'cobbles/dais',
  galgen: 'dry earth/gallows',
  gebaude: 'grass/city house',
  fasser: "ship's deck/barrel",
  insel: 'sand',
  graben: 'sand',
  step: 'nothing/boundary',
  first: 'nothing/boundary',
};

function guess(rule, rgb) {
  const key = (rule?.name || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace('ß', 'ss')
    .replace(/[<�]/g, 'a');
  let [ground, thing] = (terms[key] || '').split('/');
  const [r, g, b] = rgb;
  if (/^(wasser|ufer|fluss|riff)$/.test(key) || (!ground && b > r + 22 && b > g)) {
    ground = rule?.foot?.cost >= 3000 || (!rule && b < 135) ? 'deep water' : 'shallow water';
  }
  if (!ground) ground = r + g + b < 24 ? 'nothing' : g > r ? 'grass' : r > b * 1.5 ? 'sand' : 'dry earth';
  if (!thing && rule?.foot?.cost >= 3000 && !['nothing', 'deep water'].includes(ground)) thing = 'stones';
  return {
    ground,
    thing,
    shore: /water|kuste|insel/.test(ground + key),
    wood: key === 'wald',
    open: ['gate', 'door'].includes(thing) && rule?.foot?.cost < 3000,
  };
}

// Preserve the tile artwork at 8x8 coverage samples. The actual world filter
// runs across tile boundaries, after mosaicking, so seams are not privileged.
function pixels(sheet, t) {
  const a = sheet?.data ?? sheet?.d,
    w = sheet?.width ?? sheet?.w;
  const columns = Math.floor(w / 24),
    channels = sheet?.channels ?? 4;
  const p = new Float32Array(64 * 3),
    rgb = [0, 0, 0];
  if (!a || !columns || (Math.floor(t / columns) + 1) * 24 * w * channels > a.length) return { rgb: [70, 100, 50] };
  for (let y = 0; y < 24; y++)
    for (let x = 0; x < 24; x++) {
      const from = ((Math.floor(t / columns) * 24 + y) * w + (t % columns) * 24 + x) * channels;
      const r = a[from],
        g = a[from + 1],
        b = a[from + 2];
      const k = (Math.floor(y / 3) * 8 + Math.floor(x / 3)) * 3;
      if ((b > r + 30 && b >= g) || Math.min(r, g, b) > 170) p[k] += 1 / 9;
      if (g > r + 8 && g > b + 8) p[k + 1] += 1 / 9;
      if (r > b + 20 && r > g) p[k + 2] += 1 / 9;
      rgb[0] += r / 576;
      rgb[1] += g / 576;
      rgb[2] += b / 576;
    }
  return { p, rgb };
}

export function catalog({ set, meaning, sheet, rules, lfc, tiles }) {
  const data = meaning ?? (set && typeof set === 'object' ? set : {});
  const defs = data.tiles ?? data;
  const lookup = lfc ?? data.lfc ?? sheet?.lfc;
  const map = Array.isArray(lookup?.[set]) ? lookup[set] : lookup;
  const table = rules ?? data.rules ?? sheet?.rules;
  const pictures = Math.floor((sheet?.width ?? 0) / 24) * Math.floor((sheet?.height ?? 0) / 24);
  const count = Math.max(defs.length || map?.length || table?.length || pictures, 1 + Math.max(...tiles));
  const types = [];
  for (let t = 0; t < count; t++) {
    const { p, rgb } = pixels(sheet, t);
    const rule = table?.[map?.[t] ?? t],
      def = defs[t] ?? guess(rule, rgb);
    const ground = def.ground,
      thing = def.thing;
    const blocked = ['nothing', 'deep water'].includes(ground) || ['mountain', 'volcano', 'mast'].includes(thing);
    const foot = def.foot ?? rule?.foot?.cost ?? (blocked ? 3000 : 256);
    const wet = ground.endsWith('water');
    types.push({
      ...def,
      t,
      p,
      wet,
      foot,
      walk: foot < 3000,
      wood: def.wood ?? ground === 'forest floor',
      paved: ['paved road', 'cobbles'].includes(ground),
      waterArt: wet || def.shore,
      tree: ['fir', 'palm', 'broadleaf tree'].includes(thing),
      relief: ['mountain', 'foothill', 'crater', 'volcano', 'dune'].includes(thing),
    });
  }
  const used = Array.from(tiles, (t) => types[t]);
  const majority = (fn) => used.filter(fn).length > used.length / 2;
  let kind = data.kind;
  if (!kind) {
    const dominant = used.filter((c) => c.ground !== 'nothing' && !c.wet);
    const mostly = (g) => dominant.length && dominant.filter((c) => c.ground === g).length > dominant.length / 2;
    if (mostly('dungeon floor')) kind = 'dungeon';
    else if (mostly('cave floor')) kind = 'cave';
    else if (mostly("ship's deck")) kind = 'ships';
    else if (mostly('sand')) kind = used.some((c) => c.wet) ? 'coast' : 'desert';
    else kind = 'valley';
  }
  const sea = kind === 'ships' || kind === 'coast' || majority((c) => c.wet);
  const bases = { dungeon: 'dungeon floor', cave: 'cave floor', ships: "ship's deck", desert: 'sand' };
  return {
    types,
    kind,
    waterKind: data.water ?? (sea ? 'sea' : 'river'),
    climate: data.climate ?? (kind === 'desert' ? 'arid' : 'temperate'),
    base: data.base ?? bases[kind] ?? 'grass',
  };
}
