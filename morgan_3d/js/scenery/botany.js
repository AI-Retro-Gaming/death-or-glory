import * as THREE from 'three';

const v = (x, y, z) => new THREE.Vector3(x, y, z);
const dir = (a, d, y) => v(Math.sin(a) * d, y, Math.cos(a) * d);
const color = (hex) => new THREE.Color(hex);

class Branches {
  vertices = [];
  colors = [];
  indices = [];
  seed = 1757;

  random() {
    this.seed = (this.seed * 16807) % 2147483647;
    return this.seed / 2147483647;
  }

  point(p, c) {
    this.vertices.push(p.x, p.y, p.z);
    this.colors.push(c.r, c.g, c.b);
    return this.vertices.length / 3 - 1;
  }

  // Tapered segments, with optional alternating ridges for a succulent stem.
  limb(a, b, r, s, c, n = 5, ribs = 0) {
    const axis = b.clone().sub(a).normalize();
    const side = v(1, 0, 0).cross(axis).normalize();
    const up = axis.clone().cross(side);
    const start = this.vertices.length / 3;
    for (let i = 0; i < n; i++) {
      const phi = (2 * Math.PI * i) / n;
      const radial = side.clone().multiplyScalar(Math.cos(phi)).addScaledVector(up, Math.sin(phi));
      if (i % 2) radial.multiplyScalar(1 - ribs);
      const tone = c.clone().multiplyScalar((i % 2 ? 1 - ribs : 1) * (0.68 + 0.46 * this.random()));
      this.point(a.clone().addScaledVector(radial, r), tone);
      this.point(b.clone().addScaledVector(radial, s), tone);
      const j = start + 2 * i,
        k = start + 2 * ((i + 1) % n);
      this.indices.push(j, k, j + 1, k, k + 1, j + 1);
    }
  }

  blade(a, b, d, width, c) {
    const mid = a.clone().lerp(b, 0.36);
    mid.y += a.distanceTo(b) * 0.105;
    const j = this.point(a, c.clone().multiplyScalar(0.52));
    this.point(mid.clone().addScaledVector(d, width), c);
    this.point(b, c.clone().multiplyScalar(1.27));
    this.point(mid.addScaledVector(d, -width), c);
    this.indices.push(j, j + 1, j + 2, j, j + 2, j + 3);
  }

  build() {
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(this.vertices, 3));
    g.setAttribute('color', new THREE.Float32BufferAttribute(this.colors, 3));
    g.setIndex(this.indices);
    g.computeVertexNormals();
    return g;
  }
}

function palm(m, simple) {
  const trunk = (t) => v(0.67 * t * t, 5.85 * t - 0.19, 0.26 * Math.sin(4 * t));
  const steps = simple ? 5 : 42;
  for (let i = 0; i < steps; i++) {
    const t = i / steps;
    const r = 0.135 + 0.13 * Math.exp(-10 * t) + 0.015 * Math.sin(i * 2);
    m.limb(trunk(t), trunk(t + 1 / steps), r, r + 0.037, color(i % 2 ? 0x765037 : 0x63432f), simple ? 5 : 9);
  }
  const top = trunk(1);
  for (let j = 0; j < 19; j++) {
    const a = j * 2.399,
      f = j / 18,
      d = 1.15 + Math.sin(f * 2.3) * 1.36;
    const c = color(j > 15 ? 0x795024 : j % 2 ? 0x708530 : 0x526d23).multiplyScalar(1.04 - 0.42 * f);
    const front = dir(a, 1, 0),
      side = dir(a + Math.PI / 2, 1, 0);
    const frond = (t) =>
      top
        .clone()
        .addScaledVector(front, t * d)
        .add(v(0, Math.sin(t * 2.95) * 0.83 + (1.64 - 3.22 * f) * t, 0));
    if (simple) {
      m.blade(top, frond(1), side, 0.47, c);
      continue;
    }
    for (let i = 0; i < 6; i++) m.limb(frond(i / 6), frond((i + 1) / 6), 0.04 - i * 0.005, 0.035 - i * 0.005, c, 3);
    for (const s of [-1, 1])
      for (let i = 1; i < 26; i++) {
        const t = (i + 0.37 * m.random()) / 27;
        const len = (0.18 + 0.38 * Math.sin(t * 3.3)) * (0.79 + 0.37 * m.random());
        const tip = frond(t + 0.105).addScaledVector(side, s * len);
        tip.y -= len * (0.36 + m.random() * 0.65);
        m.blade(frond(t), tip, front, 0.059, c.clone().multiplyScalar(0.64 + m.random() * 0.66));
      }
  }
}

function cactus(m) {
  const c = color(0x668353);
  const tip = (x, y, z, r) => {
    const p = v(x, y, z);
    m.limb(p, v(x, y + 0.09, z), r, r * 0.64, c, 24, 0.19);
    m.limb(v(x, y + 0.09, z), v(x, y + 0.13, z), r * 0.64, 0, c, 24, 0.15);
  };
  m.limb(v(0, -0.11, 0), v(0, 2.12, 0), 0.125, 0.146, c, 28, 0.19);
  tip(0, 2.12, 0, 0.146);
  for (const s of [-1, 1]) {
    const t = s > 0 ? 0.68 : 1.21;
    const x = 0.36 * s,
      z = 0.14 * s;
    m.limb(v(0, t, 0), v(x * 0.83, t + 0.07, z), 0.085, 0.11, c, 14, 0.14);
    m.limb(v(x * 0.83, t + 0.07, z), v(x, t + 0.19, z), 0.11, 0.107, c, 14, 0.14);
    m.limb(v(x, t + 0.19, z), v(x, t + 0.71, z), 0.107, 0.095, c, 16, 0.17);
    tip(x, t + 0.71, z, 0.095);
  }
}

function tuft(m, reed) {
  for (let i = 0; i < 58; i++) {
    const a = i * 2.4,
      c = color(reed ? 0x839037 : 0xc69952);
    const r = m.random(),
      h = (1.12 - r * 0.68) * (reed ? 1.18 : 0.52);
    m.blade(
      dir(a, r * 0.12, -0.04),
      dir(a, r * 0.42, h),
      dir(a + 1.57, 1, 0),
      0.018,
      c.multiplyScalar(0.45 + m.random()),
    );
    if (reed && i % 10 === 0) {
      const p = dir(a, r * 0.16, h + 0.19);
      m.limb(v(0, 0, 0), p, 0.009, 0.009, c, 3);
      m.limb(p, p.clone().add(v(0, 0.17, 0)), 0.021, 0.019, color(0x733421), 4);
    }
  }
}

function shrub(m, kind) {
  const burnt = kind === 'char',
    dry = kind === 'thorn';
  const bark = color(burnt ? 0x32241d : 0x61412a);
  if (burnt) m.limb(v(0, -0.2, 0), v(0.31, 4.5, 0.14), 0.2, 0.05, bark, 8);
  for (let j = 0; j < 16; j++) {
    const a = j * 2.4,
      y = burnt ? 1.2 + 2.8 * m.random() : -0.08;
    const root = burnt ? v(y * 0.066, y, y * 0.03) : v(0, y, 0);
    const tip = root.clone().add(dir(a, 0.25 + m.random() * 0.42, 0.22 + m.random() * 0.41));
    m.limb(root, tip, burnt ? 0.086 : 0.029, 0.015, bark);
    for (let i = 0; i < 5; i++) {
      const p = tip.clone().add(dir(a + i, 0.26, 0.05 + m.random() * 0.33));
      m.limb(tip, p, 0.015, 0.004, bark, 3);
      if (!burnt && !dry)
        for (let k = 0; k < 7; k++) {
          const r = k * 2.4 + i;
          const c = color(i % 2 ? 0x67812b : 0x455c19).multiplyScalar(0.32 + 0.73 * p.y);
          m.blade(p, p.clone().add(dir(r, 0.15, m.random() * 0.17)), dir(r + 1.57, 1, 0), 0.052, c);
        }
    }
  }
}

/** Build a single species in local metres for instancing. */
export function specimen(kind) {
  const mesh = new Branches();
  if (kind.startsWith('palm')) palm(mesh, kind === 'palmFar');
  else if (kind === 'cactus') cactus(mesh);
  else if (kind === 'reed' || kind === 'straw') tuft(mesh, kind === 'reed');
  else shrub(mesh, kind);
  return mesh.build();
}
