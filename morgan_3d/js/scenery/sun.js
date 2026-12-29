import * as THREE from 'three';

/** How much deeper than its near end the picture may be for the finest map to hold it alone: once it does, a bit more. */
const SHALLOW = [2.5, 2.7];

/**
 * The maps are drawn anew in turn, one for each picture, so that every picture costs the same: the map near the eye twice
 * as often as the others, from high above as often as they.
 */
const TURNS = [0, 1, 0, 2];
const HIGH = 80;
const turnOf = (turn, away) => (away > HIGH && turn % 4 === 2 ? null : TURNS[turn % 4]);
/** So much more than the picture needs is in a map, a share of its width: the eye moves on until its turn comes. */
const SPARE = [0.02, 0.05, 0.05];

/** Fit three directional shadow boxes in stable world texel increments. SUN: where it stands, may change (invalidate). */
export function makeSun(scene, SUN, sizes = [4096, 3072, 2048]) {
  const L = sizes.map((n, i) => {
    const l = new THREE.DirectionalLight(0xffffff, i ? 0 : 1); // the first one shines, the others carry shadow maps
    l.castShadow = true;
    l.shadow.mapSize.set(n, n);
    l.shadow.camera.near = 1;
    l.shadow.camera.far = 500;
    l.shadow.autoUpdate = false;
    l.shadow.needsUpdate = true;
    l.shadow.bias = -0.0004;
    scene.add(l, l.target);
    return l;
  });
  const V = new THREE.Matrix4().lookAt(SUN, new THREE.Vector3(), new THREE.Vector3(0, 1, 0)),
    X = new THREE.Vector3(),
    Y = new THREE.Vector3(),
    Z = new THREE.Vector3();
  V.extractBasis(X, Y, Z);
  const p = new THREE.Vector3(),
    dir = new THREE.Vector3(),
    a = new THREE.Vector3(),
    eye = new THREE.Vector3(),
    held = L.map(() => ({ half: 0 }));
  let one = false; // seen from high up the finest map holds the whole picture
  return {
    lights: L,
    invalidate() {
      V.lookAt(SUN, new THREE.Vector3(), new THREE.Vector3(0, 1, 0)).extractBasis(X, Y, Z);
      held.forEach((h) => (h.half = 0));
    },
    resize(k) {
      L.forEach((l, i) => {
        const n = Math.round(sizes[i] * k);
        if (l.shadow.mapSize.x === n) return;
        l.shadow.mapSize.set(n, n);
        l.shadow.map?.dispose();
        l.shadow.map = null;
        held[i].half = 0;
      });
    },
    /** Boxes around the visible land, one after the other. `turn` counts the pictures. */
    fit(cam, turn, ground = 0) {
      eye.setFromMatrixPosition(cam.matrixWorld);
      const R = [],
        fwd = new THREE.Vector3(0, 0, -1).transformDirection(cam.matrixWorld);
      let zn = 1e9,
        zf = 0;
      for (const x of [-1, 0, 1])
        for (const y of [-1, 0, 1]) {
          dir.set(x, y, 0.5).unproject(cam).sub(eye).normalize();
          const c = dir.dot(fwd);
          R.push([dir.clone(), c, x, y]);
          const t0 = eye.y > ground + 9 ? (dir.y < -1e-3 ? (eye.y - ground - 9) / -dir.y : 1e9) : cam.near,
            t1 = dir.y < -1e-3 ? (eye.y - ground + 3) / -dir.y : 1e9;
          zn = Math.min(zn, t0 * c);
          zf = Math.max(zf, Math.min(t1, 1e9) * c);
        }
      zn = Math.max(cam.near, Math.min(zn, 1e6));
      zf = Math.min(zf, zn + 330 + zn * 0.6);
      const q = zf / zn;
      one = q < SHALLOW[+one];
      const cut = one
        ? [zf, zf * 1.12, zf * 1.5]
        : [
            Math.max(zn + 9, zn * Math.pow(q, 0.3) * 0.5 + (zn + (zf - zn) * 0.06) * 0.5),
            Math.max(zn + 34, zn * Math.pow(q, 0.62) * 0.5 + (zn + (zf - zn) * 0.24) * 0.5),
            zf,
          ];
      const due = turnOf(turn, zn);
      for (let i = 0; i < 3; i++) {
        const l = L[i],
          from = i === 1 && !one ? cut[0] * 0.92 : zn,
          to = cut[i],
          h = held[i];
        if (i && one && l.shadow.map) {
          h.half = 0;
          l.shadow.radius = 0;
          continue;
        }
        let x0 = 1e9,
          x1 = -1e9,
          y0 = 1e9,
          y1 = -1e9,
          zmax = -1e9,
          zmin = 1e9;
        for (const [d, c, x, y] of R)
          if (x && y)
            for (const t of [from, to]) {
              p.copy(eye).addScaledVector(d, t / c);
              if (p.y > ground + 14 && d.y > 0) p.y = ground + 14;
              const u = p.dot(X),
                v = p.dot(Y),
                w = p.dot(Z);
              x0 = Math.min(x0, u);
              x1 = Math.max(x1, u);
              y0 = Math.min(y0, v);
              y1 = Math.max(y1, v);
              zmax = Math.max(zmax, w);
              zmin = Math.min(zmin, w);
            }
        const pad = 0.6 + (x1 - x0) * SPARE[i],
          step = Math.pow(1.12, Math.ceil(Math.log(Math.max(x1 - x0, y1 - y0) + pad * 2) / Math.log(1.12))),
          tex = step / l.shadow.mapSize.x;
        if (
          h.half &&
          i !== due &&
          x0 >= h.x - h.half &&
          x1 <= h.x + h.half &&
          y0 >= h.y - h.half &&
          y1 <= h.y + h.half &&
          zmax <= h.top + 100 &&
          zmin >= h.low - 50 &&
          h.half * 2 < step * 1.3
        )
          continue;
        l.shadow.needsUpdate = true;
        const cx = Math.round((x0 + x1) / 2 / tex) * tex,
          cy = Math.round((y0 + y1) / 2 / tex) * tex;
        a.copy(X).multiplyScalar(cx).addScaledVector(Y, cy).addScaledVector(Z, zmax);
        l.userData.box = { X, Y, x: cx, y: cy, h: step / 2 };
        Object.assign(h, { x: cx, y: cy, half: step / 2, top: zmax, low: zmin });
        l.target.position.copy(a);
        l.position.copy(a).addScaledVector(SUN, 190);
        l.target.updateMatrixWorld();
        l.updateMatrixWorld();
        const c = l.shadow.camera;
        c.left = c.bottom = -step / 2;
        c.right = c.top = step / 2;
        c.near = 1;
        c.far = 190 + (zmax - zmin) + 70;
        c.updateProjectionMatrix();
        l.shadow.bias = -(0.012 + tex * 0.55) / (c.far - c.near);
        l.shadow.normalBias = tex * 0.9;
        l.shadow.radius = tex;
      }
    },
  };
}
