import * as THREE from 'three';
/** Make a reusable reflected camera with an oblique near plane at water level. */
export function mirror() {
  const reflCam = new THREE.PerspectiveCamera(),
    clip = new THREE.Plane(),
    cut = new THREE.Vector4(),
    turned = new THREE.Vector4(),
    bias = new THREE.Matrix4().set(0.5, 0, 0, 0.5, 0, 0.5, 0, 0.5, 0, 0, 0.5, 0.5, 0, 0, 0, 1);

  const reflT = new THREE.Matrix4();
  return (cam, eye, water, renderer, scene, pic) => {
    const rc = reflCam;
    rc.projectionMatrix.copy(cam.projectionMatrix);
    rc.projectionMatrixInverse.copy(cam.projectionMatrixInverse);
    rc.position.set(eye.x, 2 * water.mirror - eye.y, eye.z);
    const f = new THREE.Vector3(0, 0, -1).transformDirection(cam.matrixWorld),
      u = new THREE.Vector3(0, 1, 0).transformDirection(cam.matrixWorld);
    f.y *= -1;
    u.y *= -1;
    const x = new THREE.Vector3().crossVectors(f, u),
      z = f.clone().negate();
    rc.matrixAutoUpdate = false;
    rc.matrixWorldAutoUpdate = false;
    rc.matrixWorld.makeBasis(x, u, z).setPosition(rc.position);
    rc.matrixWorldInverse.copy(rc.matrixWorld).invert();
    rc.layers.set(1);
    {
      // the near plane becomes the surface of the water: nothing below it is drawn, and no material has to know
      // about it
      clip.normal.set(0, 1, 0);
      clip.constant = -(water.mirror - 0.02);
      clip.applyMatrix4(rc.matrixWorldInverse);
      cut.set(clip.normal.x, clip.normal.y, clip.normal.z, clip.constant);
      const e = rc.projectionMatrix.elements;
      turned.set((Math.sign(cut.x) + e[8]) / e[0], (Math.sign(cut.y) + e[9]) / e[5], -1, (1 + e[10]) / e[14]);
      cut.multiplyScalar(2 / cut.dot(turned));
      e[2] = cut.x;
      e[6] = cut.y;
      e[10] = cut.z + 1;
      e[14] = cut.w;
      rc.projectionMatrixInverse.copy(rc.projectionMatrix).invert();
    }
    reflT.copy(bias).multiply(rc.projectionMatrix).multiply(rc.matrixWorldInverse);
    water.U.uRefl.value.copy(reflT);

    renderer.setRenderTarget(pic.refl);
    renderer.render(scene, rc);
  };
}
