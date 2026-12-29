import * as THREE from 'three';
import { hash, noise } from '../world/math.js';

function gemstone(add, scale, lean, angle) {
  const r = 0.117 * scale;
  const side = [0.36, 0.73, 0.45, 0.24, 0.53, 0.91];
  const ring = (i, k) => {
    const a = (i * Math.PI) / 3 + angle;
    const radius = r * [0.84, 1, 0.07][k];
    const t = [-0.1, 0.77 + 0.047 * Math.cos(a), 1][k];
    const x = radius * Math.sin(a) + lean * t * Math.cos(angle);
    const z = radius * Math.cos(a) + lean * t * Math.sin(angle);
    return [x, t * scale, z];
  };
  for (let i = 0; i < 6; i++) {
    for (let j = 0; j < 2; j++) {
      const tint = side[i] * (j ? 1.87 : 0.82);
      const a = ring(i, j),
        b = ring(i + 1, j),
        c = ring(i, j + 1),
        d = ring(i + 1, j + 1);
      const low = j ? tint : 0.031,
        high = j ? tint * 2.1 : tint;
      add(a, low);
      add(b, low);
      add(c, high);
      add(c, high);
      add(b, low);
      add(d, high);
    }
  }
}

function toadstool(add, scale, angle) {
  const profile = [
    [0.065, -0.12, 0.09],
    [0.041, 0.76, 0.47],
    [0.36, 0.69, 1.2],
    [0.29, 0.91, 0.72],
    [0, 1, 0.23],
  ];
  const point = (i, j) => {
    const [r, y, light] = profile[j];
    const a = (i * Math.PI) / 4;
    const x = r * Math.sin(a),
      z = r * Math.cos(a);
    add([x * scale, (y + 0.28 * x) * scale, (z + 0.16 * y * Math.sin(angle)) * scale], light);
  };
  for (let i = 0; i < 8; i++) {
    for (let j = 0; j < 4; j++) {
      point(i, j);
      point(i + 1, j);
      point(i, j + 1);
      point(i, j + 1);
      point(i + 1, j);
      point(i + 1, j + 1);
    }
  }
}

/** Combine all small luminous shapes in a single vertex-coloured batch. */
export function colonies(w, sites, group) {
  const p = [],
    c = [];
  for (const { x, z, dx, dz, seed, crystal } of sites) {
    const rand = (i) => hash(seed, i, w.seed);
    const tint = crystal ? [0.058, 0.57, 1.23] : [0.12, 1.18, 0.67];
    for (let j = 0; j < (crystal ? 8 : 15); j++) {
      const a = j * 2.4;
      const span = j ? (rand(j + 1) - 0.5) * (crystal ? 1.23 : 2) : 0;
      const d = rand(j + 32) * (crystal ? 0.19 : 0.41) - (crystal ? 0 : 0.52);
      const u = x + dx * d - dz * span,
        v = z + dz * d + dx * span;
      const y = 0.23 * noise(u, v, 19, w.seed + 6) + 0.075 * noise(u, v, 3.3, w.seed + 7) + 0.042;
      function add([ax, ay, az], light) {
        p.push(u + ax, y + ay, v + az);
        c.push(tint[0] * light, tint[1] * light, tint[2] * light);
      }
      const h = rand(j + 51);
      if (crystal) gemstone(add, j ? 0.46 + 0.73 * h : 1.28, j ? 0.16 : 0.08, a);
      else toadstool(add, 0.14 + 0.18 * h, a);
    }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(p, 3));
  g.setAttribute('color', new THREE.Float32BufferAttribute(c, 3));
  const mesh = new THREE.Mesh(g, new THREE.MeshBasicMaterial({ vertexColors: true, side: THREE.DoubleSide }));
  mesh.layers.enable(1);
  group.add(mesh);
}

/** The sockets sit just inside the edge of the safe lane. The struts extend into the rock. */
export function brackets(lights, group) {
  const iron = new THREE.MeshStandardMaterial({ color: 0x50372b, metalness: 0.54, roughness: 0.36 });
  const bowl = new THREE.CylinderGeometry(0.228, 0.081, 0.22, 12);
  const stem = new THREE.CylinderGeometry(0.038, 0.056, 1.66, 6);
  const band = new THREE.TorusGeometry(0.217, 0.031, 5, 12);
  const pose = new THREE.Object3D();
  for (const g of [bowl, stem, band]) {
    const mesh = new THREE.InstancedMesh(g, iron, lights.length);
    lights.forEach(({ x, y, z, dx, dz }, i) => {
      pose.position.set(x, y - 0.206, z);
      pose.rotation.set(g === band ? Math.PI / 2 : 0, 0, 0);
      if (g === stem) {
        pose.position.set(x + dx * 0.75, y - 0.61, z + dz * 0.75);
        pose.quaternion.setFromUnitVectors(THREE.Object3D.DEFAULT_UP, new THREE.Vector3(-dx, 0.45, -dz).normalize());
      } else if (g === band) pose.position.y += 0.089;
      pose.updateMatrix();
      mesh.setMatrixAt(i, pose.matrix);
    });
    mesh.layers.enable(1);
    group.add(mesh);
  }
}
