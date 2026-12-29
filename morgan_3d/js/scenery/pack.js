const bitmap = async (u) =>
  createImageBitmap(await (await fetch(u)).blob(), {
    premultiplyAlpha: 'none',
    colorSpaceConversion: 'none',
  });
const pixels = async (u) => {
  const b = await bitmap(u),
    c = new OffscreenCanvas(b.width, b.height),
    g = c.getContext('2d', { willReadFrequently: true });
  g.drawImage(b, 0, 0);
  const d = g.getImageData(0, 0, b.width, b.height).data;
  b.close();
  return { d };
};

self.onmessage = async ({ data: { base, indices } }) => {
  try {
    const S = 1024,
      L = indices.length,
      col = new Uint8Array(S * S * 4 * L),
      nor = new Uint8Array(S * S * 4 * L); // colour + height; normal, roughness, hollow
    await Promise.all(
      Array.from({ length: L }, async (_, i) => {
        const [c, m, h] = await Promise.all(['c', 'n', 'h'].map((t) => pixels(`${base}land${indices[i]}_${t}.webp`))),
          o = i * S * S * 4;
        for (let k = 0; k < S * S * 4; k += 4) {
          col[o + k] = c.d[k];
          col[o + k + 1] = c.d[k + 1];
          col[o + k + 2] = c.d[k + 2];
          col[o + k + 3] = h.d[k];
          nor[o + k] = m.d[k];
          nor[o + k + 1] = m.d[k + 1];
          nor[o + k + 2] = m.d[k + 2];
          nor[o + k + 3] = h.d[k + 1];
        }
      }),
    );

    self.postMessage({ col, nor, S, L }, [col.buffer, nor.buffer]);
  } catch (e) {
    self.postMessage({ error: String(e) });
  }
};
