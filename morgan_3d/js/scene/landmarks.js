/** What of the land is worth a look, the best first, and how far it reaches from its middle, metres. */
const REACH = {
  volcano: 24,
  throne: 6,
  dais: 8,
  chapel: 8,
  gallows: 5,
  'cave mouth': 8,
  shipwreck: 9,
  ship: 11,
  statue: 5,
  'round bastion': 8,
  gate: 8,
  tent: 5,
  well: 5,
  barn: 8,
  hut: 6,
};
const IDS = Object.keys(REACH);

/**
 * @param {object} world the land (world/world.js)
 * @returns {{ x: number, z: number, reach: number }[]} the most interesting first
 */
export function landmarks({ things, walls, groups, bastions = [] }) {
  return [...things, ...groups, ...bastions, ...walls]
    .filter(({ id }) => id in REACH)
    .sort((a, b) => IDS.indexOf(a.id) - IDS.indexOf(b.id))
    .map(({ id, x, z }) => ({ x, z, reach: REACH[id] }));
}
