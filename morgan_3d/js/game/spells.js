/** How the spells of the game look in the display: their sign, and the colour of the cells they will strike. */
const SIGNS = {
  0: ['hail', [0.55, 0.82, 1]],
  1: ['heal', [1, 0.82, 0.36]],
  2: ['fire', [1, 0.42, 0.1]],
  3: ['bolt', [0.55, 0.72, 1]],
  4: ['breath', [1, 0.48, 0.1]],
  5: ['beam', [1, 0.55, 0.14]],
  6: ['rocket', [1, 0.64, 0.22]],
  7: ['blind', [1, 0.96, 0.8]],
  8: ['ice', [0.62, 0.9, 1]],
  9: ['heal', [1, 0.84, 0.42]],
  10: ['fire', [1, 0.36, 0.06]],
  11: ['shield', [0.98, 0.8, 0.34]],
  12: ['arrow', [0.72, 0.46, 1]],
  13: ['trap', [0.5, 0.95, 0.9]],
  14: ['chain', [0.66, 0.34, 0.95]],
  15: ['hail', [0.52, 0.86, 0.22]],
  16: ['time', [0.86, 0.9, 1]],
  17: ['rocket', [1, 0.6, 0.2]],
};
const UNKNOWN = ['spell', [0.9, 0.75, 1]];

export const signOf = (spell) => (SIGNS[spell] ?? UNKNOWN)[0];
export const colourOf = (spell) => (SIGNS[spell] ?? UNKNOWN)[1];
