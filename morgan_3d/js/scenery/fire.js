import * as THREE from 'three';
import { release } from './assets.js';
import { brackets, colonies } from './grotto.js';
import { LIGHTS } from './shadows.js';

function embers(points, shared) {
  const pos = [],
    traits = [];
  for (const { x, y, z, strength = 1 } of points) {
    pos.push(x, y, z);
    traits.push(x + z, strength);
  }
  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  geo.setAttribute('traits', new THREE.Float32BufferAttribute(traits, 2));
  const mat = new THREE.ShaderMaterial({
    uniforms: { uTime: shared.uTime },
    transparent: true,
    depthWrite: false,
    blending: THREE.AdditiveBlending,
    vertexShader: `
attribute vec2 traits;
uniform float uTime;
varying float seed;
void main() {
  seed=uTime*6.8+traits.x;
  vec3 p=position;
  float s=2.4*traits.y;
  gl_Position=projectionMatrix*viewMatrix*vec4(p,1.);
  gl_PointSize=clamp(740.*s/gl_Position.w,1.,164.);
}
`,
    fragmentShader: `
varying float seed;
void main() {
  vec2 q=gl_PointCoord-.5;
  float r=length(q);
  float flicker=.86+.14*sin(seed*2.)*cos(seed*.73);
  float halo=pow(max(0.,1.-r*2.),4.)*flicker;
  q.x+=sin(seed+q.y*31.)*.085*min(.13,abs(q.y));
  q.x*=2.1;
  float flame=1.-smoothstep(.036,.113,length(q*vec2(1.,1./flicker)));
  gl_FragColor=vec4(vec3(2.8,.59,.064)*halo+vec3(12.,4.,.43)*flame,1.);
}
`,
  });
  const cloud = new THREE.Points(geo, mat);
  cloud.frustumCulled = false;
  return cloud;
}

/** Bake all pools into ground irradiance and use the closest lights for moving subjects. */
export function fire(stage, w, land, visibility, sources) {
  const group = new THREE.Group();
  const cave = land.sites;
  if (cave) {
    brackets(cave.lights, group);
    colonies(w, cave.growth, group);
  }
  const lamps = cave?.lights ?? sources ?? w.light.torches.map((t) => ({ ...t, y: t.y + 0.62 }));
  const lights = lamps.map((o) => ({ ...o, score: 0 }));
  visibility.update(lights, cave?.pools);
  if (lights.length) {
    const flames = embers(lights, stage.shared);
    if (cave) flames.layers.enable(1);
    group.add(flames);
  }
  const moving = Array.from({ length: Math.min(5, lights.length) }, () => {
    const l = new THREE.PointLight(0xff8c33, 0, 10, 1.8);
    l.layers.enable(1);
    l.layers.enable(2);
    l.layers.enable(LIGHTS);
    group.add(l);
    return l;
  });
  stage.scene.add(group);
  const centre = new THREE.Vector3();
  function update(camera, eye) {
    if (!moving.length) return;
    camera.getWorldDirection(centre);
    centre.multiplyScalar(Math.min(160, -eye.y / Math.min(-0.025, centre.y))).add(eye);
    for (const o of lights) o.score = (o.x - centre.x) ** 2 + (o.z - centre.z) ** 2;
    lights.sort((a, b) => a.score - b.score);
    const reach = Math.min(900, lights[moving.length]?.score ?? 900);
    const t = stage.shared.uTime.value;
    for (let i = 0; i < moving.length; i++) {
      const { x, y, z, score, strength = 1, dx = 0, dz = 0 } = lights[i];
      const pulse = 1 + 0.095 * Math.sin(t * 13 + x) + 0.066 * Math.sin(t * 21 + z);
      moving[i].position.set(x - dx * 0.32, y + 0.1, z - dz * 0.32);
      moving[i].intensity = 19 * strength * pulse * (1 - THREE.MathUtils.smoothstep(score, reach * 0.57, reach));
    }
  }
  return { update, dispose: () => release(group) };
}
