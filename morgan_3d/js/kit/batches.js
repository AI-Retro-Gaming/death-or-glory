import * as T from 'three';
import { cutaways } from './cuts.js';

/** Seconds in which a shape becomes the finer or the coarser one, or something steps aside. */
const FADE = 0.24;
/**
 * The coarse shape comes at so many times the distance a piece names, the fine one below the smaller number. Between
 * them everything stays as it is: a piece is never left half in one shape and half in the other.
 */
const COARSE = 1.4;
const FINE = 1.2;

const probe = new T.Mesh(undefined, new T.MeshBasicMaterial({ side: T.DoubleSide }));

const towards = (value, target, step) => value + T.MathUtils.clamp(target - value, -step, step);

function batch(geometries, count, material) {
  const shapes = new Set(geometries);
  let verts = 0,
    indices = 0;
  for (const g of shapes) {
    verts += g.attributes.position.count;
    indices += g.index.count;
  }
  const mesh = new T.BatchedMesh(count, verts, indices, material);
  mesh.sortObjects = false;
  const ids = new Map();
  for (const g of shapes) ids.set(g, mesh.addGeometry(g));
  function place(g, matrix) {
    const id = mesh.addInstance(ids.get(g));
    mesh.setMatrixAt(id, matrix);
    return id;
  }
  return { mesh, place };
}

function insert(item, body, shadow) {
  const { x, y, z, yaw, sx, sy, sz, geometry } = item;
  const matrix = new T.Matrix4()
    .makeRotationY(yaw)
    .scale(new T.Vector3(sx, sy, sz))
    .setPosition(x, y, z);
  if (item.sample) {
    const bounds = geometry.near.boundingBox;
    const center = bounds.getCenter(new T.Vector3());
    const size = bounds.getSize(new T.Vector3());
    const scale = Math.min(7.5 / size.x, 5.2 / size.y, 6.3 / size.z);
    matrix.makeScale(scale, scale, scale);
    matrix.setPosition(x - center.x * scale, -bounds.min.y * scale, z - center.z * scale);
  }
  item.matrix = matrix;
  item.near = body.place(geometry.near, matrix);
  item.far = body.place(geometry.far, matrix);
  item.cast = shadow.place(geometry.cast, matrix);
  item.cut = 0;
  item.target = 0;
  item.isFine = true;
  item.weight = -1;
  item.visible = true;
  item.traits = new T.Vector4(item.tint, 0, item.loose ? 1 : 0, 1);
}

/** Whether a ray hits a piece that has not stepped aside; the coarse shape is good enough. */
function isHit(item, ray) {
  if (item.cut > 0.5) return false;
  probe.geometry = item.geometry.far;
  probe.matrixWorld.copy(item.matrix);
  const hits = [];
  probe.raycast(ray, hits);
  return hits.length > 0;
}

function fade(mesh, item, factor) {
  const { near, far, traits } = item;
  if (factor > 0 !== item.weight > 0 || item.weight < 0) mesh.setVisibleAt(near, factor > 0);
  if (factor < 1 !== item.weight < 1 || item.weight < 0) mesh.setVisibleAt(far, factor < 1);
  traits.y = item.cut;
  traits.w = factor;
  if (factor > 0) mesh.setColorAt(near, traits);
  traits.w = factor - 1;
  if (factor < 1) mesh.setColorAt(far, traits);
  item.weight = factor;
}

/** Build one batch for the camera and one closed proxy batch for all shadow cascades. */
export function batches(items, stage, material, parts, world) {
  if (!items.length) return { update() {}, dispose() {}, occupy() {}, blocks: () => false, boxes: () => [] };
  for (const p of items) p.geometry = parts.get(p.name) ?? p.name;
  const body = batch(
    items.flatMap((p) => [p.geometry.near, p.geometry.far]),
    2 * items.length,
    material,
  );
  // Only shadows are thrown with these shapes: they need none of what the walls look like.
  const cast = batch(
    items.map((p) => p.geometry.cast),
    items.length,
    new T.MeshBasicMaterial({ side: material.side }),
  );
  const cuts = cutaways(items, world);
  const lights = stage.sun?.lights ?? [];
  body.mesh.receiveShadow = true;
  body.mesh.layers.enable(1);
  cast.mesh.castShadow = true;
  cast.mesh.intersectsFrustum = (f) => lights.some((l) => l.shadow.getFrustum() === f);
  for (const p of items) insert(p, body, cast);
  stage.scene.add(body.mesh, cast.mesh);
  let last = performance.now();
  const previous = new T.Vector3(Infinity, 0, 0);
  let oldZoom = -1,
    moving = true;
  function update(eye, zoom = 1) {
    const now = performance.now();
    const step = Math.min(1, (now - last) / 1000 / FADE);
    last = now;
    if (!moving && oldZoom === zoom && previous.distanceToSquared(eye) < 0.0001) return;
    moving = false;
    previous.copy(eye);
    oldZoom = zoom;
    for (const p of items) {
      const away = (Math.hypot(p.x - eye.x, p.y - eye.y, p.z - eye.z) * zoom) / p.detail;
      p.isFine = away < FINE || (p.isFine && away < COARSE);
      const weight = p.weight < 0 ? +p.isFine : towards(p.weight, +p.isFine, step);
      const cut = towards(p.cut, p.target, step);
      if (p.weight === weight && p.cut === cut) continue;
      moving = true;
      p.cut = cut;
      if (p.visible !== p.cut < 0.5) {
        p.visible = !p.visible;
        cast.mesh.setVisibleAt(p.cast, p.visible);
        stage.sun?.invalidate?.();
      }
      fade(body.mesh, p, weight);
    }
  }
  update(stage.shared?.uEye?.value ?? new T.Vector3());
  stage.sun?.invalidate?.();
  return {
    update,
    occupy(cells) {
      cuts.set(cells);
      moving = true;
    },
    boxes() {
      return items.map(({ geometry: { far }, matrix }) => {
        if (!far.boundingBox) far.computeBoundingBox();
        return far.boundingBox.clone().applyMatrix4(matrix);
      });
    },
    /** Whether something stands between two points. */
    blocks(from, to) {
      const line = to.clone().sub(from);
      const ray = new T.Raycaster(from, line.clone().normalize(), 0, line.length());
      return items.some((p) => isHit(p, ray));
    },
    dispose() {
      for (const { mesh } of [body, cast]) {
        mesh.removeFromParent();
        mesh.dispose();
      }
      cast.mesh.material.dispose();
      stage.sun?.invalidate?.();
    },
  };
}
