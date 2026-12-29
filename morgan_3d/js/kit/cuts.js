/** A sail is taken down when somebody is on deck so far from the mast: metres to the sides, and to the bow and stern. */
const ABEAM = 11;
const ALONG = [-3, 12];

/** What makes room for who stands there: furniture, houses without a free side, sails over a manned deck. */
export function cutaways(items, world) {
  const place = (key) => {
    const [x, y] = key.split(',').map(Number);
    return { x: 4 * x + 2, z: 4 * y + 2, isDeck: world.stand?.[(y - 1) * world.w + x - 1]?.surface === 'deck' };
  };
  const covers = (mast, { x, z, isDeck }) =>
    isDeck && Math.abs(x - mast.x) < ABEAM && z - mast.z > ALONG[0] && z - mast.z < ALONG[1];
  return {
    /** @param {Set<string>} cells keys such as "3,5" of the cells somebody stands in */
    set(cells) {
      const places = [...cells].map(place);
      for (const item of items) {
        const isInTheWay =
          item.name === 'mast' ? places.some((at) => covers(item, at)) : item.keys.some((key) => cells.has(key));
        item.target = isInTheWay ? 1 : 0;
      }
    },
  };
}
