import { escaped } from '../game/text.js';

/** The picture of one badge: a small banner with the leader's initials or the kind of weapon, and the men left. */

const SIDES = ['own', 'ally', 'enemy'];
const CLOTH = [['#a87a16', '#5f4108'], ['#24517f', '#10294a'], ['#93322a', '#5f1b15']]; // prettier-ignore
/** The colours of the handbook of 1994: own yellow, allies blue, enemies red. */
export const FLAT = { own: '#d9a227', ally: '#2f6fc0', enemy: '#c23a2c' };
const SPENT = '#6a6860';

/** The shape tells the side as well, not only the colour. */
const FIELD = {
  own: 'M-26-16H26V9L0 17-26 9Z',
  ally: 'M-26-16H26V17L0 10-26 17Z',
  enemy: 'M-26-16H26V9L19 16H-19L-26 9Z',
};
const TAB = 'M-14 8H14V30L0 36-14 30Z';
const CROWN = 'M-21-17-25-31-12.500-24.500 0-34 12.500-24.500 25-31 21-17Z';

const gradient = (id, stops) =>
  `<linearGradient id="${id}" x2="0" y2="1">${stops.map(([at, c]) => `<stop offset="${at}" stop-color="${c}"/>`).join('')}</linearGradient>`;

/** Colours all badges share; stands once in the page. */
export const DYES = `<svg class="dyes"><defs>
  ${CLOTH.map(([light, dark], i) => gradient(`cloth-${SIDES[i]}`, [[0, light], [1, dark]])).join('')}
  ${gradient('cloth-spent', [[0, '#5c5a55'], [1, '#3a3935']])}
  ${gradient('gold', [[0, '#ffe9a8'], [0.55, '#e0ad4e'], [1, '#9a6a24']])}</defs></svg>`; // prettier-ignore

const mark = (name, x, y, size) =>
  `<use href="#i-${name}" x="${x - size / 2}" y="${y - size / 2}" width="${size}" height="${size}" color="#FFF0CE"/>`;
const text = (x, y, size, colour, words, look = '') =>
  `<text class="${look}" x="${x}" y="${y}" font-size="${size}" fill="${colour}">${escaped(words)}</text>`;

/**
 * @param {object} badge
 * @param {'own' | 'ally' | 'enemy'} badge.side
 * @param {boolean} badge.leads the figure is a leader
 * @param {string} badge.initials of the leader
 * @param {string} badge.weapon id of the icon
 * @param {boolean} badge.isLed the squad stands where its leader's command reaches
 * @param {boolean} badge.isSpent an own figure that has acted
 * @param {boolean} badge.isChosen
 * @param {number} badge.men
 * @param {string} badge.name shown above a leader, or ''
 */
export function badge(badge) {
  return (
    (badge.leads ? '' : tab(badge)) + field(badge) + (badge.leads ? crown(badge) : '') + tick(badge) + plate(badge)
  );
}

/** From high above only the side and the kind can be told. */
export function smallBadge({ side, leads, initials, weapon, isSpent, isChosen }) {
  const look = `transform="scale(${leads ? 0.58 : 0.42})" fill="${isSpent ? SPENT : FLAT[side]}"`;
  const shape = FIELD[side];
  const what = leads
    ? `<path d="${CROWN}" transform="scale(.58)" fill="url(#gold)" stroke="#15120c" stroke-width="2"/>
      ${text(0, -1, 13, '#FFF0CE', initials)}`
    : mark(weapon, 0, 0, 12);
  return `<path d="${shape}" ${look} stroke="#15120c" stroke-width="8"/>
    <path d="${shape}" ${look} stroke="${isChosen ? '#fff' : '#FFF0CE'}" stroke-width="4"/>${what}`;
}

function cloth(shape, { side, isSpent, isChosen }) {
  return `<path d="${shape}" fill="none" stroke="#101013" stroke-width="5"/>
    <path d="${shape}" fill="url(#cloth-${isSpent ? 'spent' : side})" stroke="${isChosen ? '#FFF3CF' : 'url(#gold)'}"
      stroke-width="1.700" stroke-linejoin="round"/>`;
}

function field(badge) {
  const { side, leads, initials, weapon, men, isChosen } = badge;
  const rim = isChosen
    ? `<path d="${FIELD[side]}" fill="none" stroke="#101013" stroke-width="10"/>
      <path d="${FIELD[side]}" fill="none" stroke="#FFF3CF" stroke-width="7.500"/>`
    : '';
  const what = leads ? text(-12, -2, 17, '#FFE7A8', initials, 'serif') : mark(weapon, -11, -3, 22);
  return `${rim}${cloth(FIELD[side], badge)}${what}<path d="M2-11V6" stroke="#FFE7A899"/>${text(14, -2.5, 22, '#fff', men)}`;
}

/** The tab below names the leader; struck out when the command does not reach. */
function tab(badge) {
  const { initials, isLed } = badge;
  if (isLed) return cloth(TAB, badge) + text(0, 24.5, 13, '#FFE7A8', initials);
  return `<path d="${TAB}" fill="#22221c" stroke="#101013" stroke-width="4"/>
    <path d="${TAB}" fill="none" stroke="#d9d0ba" stroke-width="1.300" stroke-dasharray="3 2"/>
    ${text(0, 24.5, 13, '#cfc7b2', initials)}<path d="M-12 31 12 18" stroke="#ff9d84" stroke-width="2"/>`;
}

const crown = () =>
  `<path d="${CROWN}" fill="url(#gold)" stroke="#101013" stroke-width="1.700" stroke-linejoin="round"/>`;

const tick = ({ isSpent }) =>
  isSpent
    ? `<circle cx="23" cy="-13" r="9" fill="#17170f" stroke="#FFF0CE" stroke-width="1.600"/>
      <path d="M19-13l3 3.200 5.500-6" fill="none" stroke="#FFF0CE" stroke-width="2.200"/>`
    : '';

const plate = ({ name }) =>
  name
    ? `<g transform="translate(0 -50)"><rect x="${-(name.length * 4.8 + 13)}" y="-13" width="${name.length * 9.6 + 26}"
      height="26" rx="5" fill="#17140eee" stroke="#c8a25c" stroke-width="1.300"/>${text(0, 0, 19, '#FFF0CE', name, 'serif')}</g>`
    : '';
