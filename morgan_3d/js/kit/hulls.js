import * as T from 'three';

function surface() {
  const pos = [],
    uv = [],
    color = [],
    index = [];
  function quad(a, b, c, d, tint, scale = 3, phase = null) {
    const start = pos.length / 3;
    pos.push(...a, ...b, ...c, ...d);
    const distance = (p, q) => Math.hypot(p[0] - q[0], p[1] - q[1], p[2] - q[2]) / scale;
    const w = distance(a, b),
      h = distance(a, d);
    if (phase === null) uv.push(0, 0, 0, w, h, w, h, 0);
    else for (const [x, , z] of [a, b, c, d]) uv.push(x / 3.3, z / 4.6 + phase);
    for (let i = 0; i < 4; i++) color.push(tint, tint * 0.83, tint * 0.63, 2 / 16);
    index.push(start, start + 1, start + 2);
    if (c !== d) index.push(start, start + 2, start + 3);
  }
  function finish() {
    const g = new T.BufferGeometry();
    g.setIndex(index);
    g.setAttribute('position', new T.Float32BufferAttribute(pos, 3));
    g.setAttribute('uv', new T.Float32BufferAttribute(uv, 2));
    g.setAttribute('color', new T.Float32BufferAttribute(color, 4));
    g.computeVertexNormals();
    return g;
  }
  return { quad, finish };
}

function loft(mesh, rings, detailed) {
  const n = rings[0].length;
  const bottom = rings.at(-1);
  const middle = bottom.reduce((v, a) => v.map((k, i) => k + a[i] / n), [0, 0, 0]);
  for (let i = 0; i < n; i++) {
    const j = (i + 1) % n;
    for (let k = 1; k < rings.length; k++) {
      const a = rings[k - 1],
        b = rings[k];
      const rows = detailed ? 6 : 1;
      for (let t = 0; t < rows; t++) {
        const point = (u, r) => a[u].map((v, l) => T.MathUtils.lerp(v, b[u][l], r / rows));
        const shade = k === 1 ? 0.69 : 0.38;
        mesh.quad(point(i, t), point(j, t), point(j, t + 1), point(i, t + 1), t % 3 ? shade : shade * 0.66);
      }
    }
    if (detailed) {
      const a = rings[0][i],
        b = rings[0][j];
      const dx = b[0] - a[0],
        dz = b[2] - a[2];
      const length = Math.hypot(dx, dz) || 1;
      const rim = (p, y, r) => [p[0] + (r * dz) / length, p[1] - y, p[2] - (r * dx) / length];
      for (const y of [0.12, 1.37]) {
        mesh.quad(rim(a, y, 0.13), rim(b, y, 0.13), rim(b, y + 0.23, 0.13), rim(a, y + 0.23, 0.13), 0.34);
        mesh.quad(rim(a, y, -0.28), rim(b, y, -0.28), rim(b, y, 0.13), rim(a, y, 0.13), 0.65);
      }
    }
    mesh.quad(bottom[i], bottom[j], middle, middle, 0.25);
  }
}

function deck(mesh, a, b, y, low, detailed) {
  const n = detailed ? Math.ceil(Math.max(a.r - a.l, b.r - b.l) / 0.32) : 1;
  for (let j = 0; j < n; j++) {
    const t = j / n,
      u = (j + 1) / n;
    const p = (row, f) => [T.MathUtils.lerp(row.l, row.r, f), y, row.z];
    const edge = detailed ? u - 0.026 / n : u;
    const noise = Math.sin(j * 39.12 + a.z * 0.372);
    mesh.quad(p(a, t), p(b, t), p(b, edge), p(a, edge), detailed ? 0.93 + 0.14 * noise : 0.93, 3, noise);
    if (detailed) mesh.quad(p(a, edge), p(b, edge), p(b, u), p(a, u), 0.24, 3, noise);
  }
  const rim = [
    [a.r, a.z],
    [b.r, b.z],
    [b.l, b.z],
    [a.l, a.z],
  ];
  for (let j = 0; j < 4; j++) {
    const [x, z] = rim[j],
      [u, v] = rim[(j + 1) % 4];
    mesh.quad([x, y, z], [u, y, v], [u, low, v], [x, low, z], 0.56);
  }
}

function shipGeometry(ship, world, detailed) {
  const mesh = surface();
  for (const section of ship.sections) loft(mesh, section, detailed);
  const rows = new Map();
  for (const i of ship.cells) {
    const z = (Math.floor(i / world.w) + 1) * 4;
    const stand = world.stand[i];
    const y = stand.ramp?.from ?? stand.y;
    rows.set(z, Math.min(rows.get(z) ?? Infinity, y));
    if (!ship.stations.length) {
      const l = ((i % world.w) + 1) * 4;
      deck(mesh, { l, r: l + 4, z }, { l, r: l + 4, z: z + 4 }, y, ship.gunwale - 0.1, detailed);
    }
  }
  for (let j = 1; j < ship.stations.length; j++) {
    const a = ship.stations[j - 1],
      b = ship.stations[j];
    deck(mesh, a, b, rows.get(a.z), ship.gunwale - 0.01, detailed);
  }
  return mesh.finish();
}

/** Loft the supplied rings and cover the entire width between successive deck stations. */
export function hull(ship, world) {
  const far = shipGeometry(ship, world, false);
  return { near: shipGeometry(ship, world, true), far, cast: far };
}
