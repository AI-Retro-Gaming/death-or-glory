/** The texts of 1994 are broken for a narrow window, words divided. This gives running text again. */
export function joined(lines) {
  let text = '';
  for (const line of lines.map((l) => l.trim())) {
    if (!line) text = text && `${text.trimEnd()}\n`;
    else if (/[a-zäöüß]-$/.test(text) && /^[a-zäöüß]/.test(line)) text = text.slice(0, -1) + line;
    else text += (text && !text.endsWith('\n') ? ' ' : '') + line;
  }
  return text.trim();
}

/** A page of a dialogue: "(Raven)" on its first line names who speaks. */
export function spoken(lines) {
  const [, name] = /^\((.+)\)$/.exec(lines[0]?.trim() ?? '') ?? [];
  const text = joined(name ? lines.slice(1) : lines);
  return { name: name ?? '', text: text.replace(/^"([^"]*)"$/, '$1') };
}

export const escaped = (text) => String(text).replace(/[<&"]/g, (c) => `&#${c.charCodeAt(0)};`);

/** The picture of a portrait. Its name comes from a campaign file: whatever it holds, it stays part of the address. */
export const faceAddress = (base, portrait) =>
  `${base}assets/faces/${encodeURIComponent(portrait).replaceAll("'", '%27')}.webp`;

/** +2, −1, 0 */
export const signed = (n) => (n > 0 ? '+' : n < 0 ? '−' : '') + Math.abs(n);

/** What comes on top of a value, or off it: "18 + 4", "15 − 2". */
export const summed = (value, more) => `${value} ${more < 0 ? '−' : '+'} ${Math.abs(more)}`;

/** Movement points of a cost in 1/256. */
export const points = (cost) => +(cost / 256).toFixed(1);

/** Two letters for the badge of a leader: of his names, or the beginning of the only one. */
export function initials(name) {
  const words = name.split(/[\s-]+/).filter((word) => /^\p{Lu}/u.test(word));
  return words.length > 1 ? words[0][0] + words[1][0] : name.slice(0, 2);
}
