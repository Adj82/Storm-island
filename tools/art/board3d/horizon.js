// Something on the horizon: the island is not alone in the sea.
//  - far islands: low dark hills well out to sea, fading into the haze;
//  - sea stacks: a few pillars of rock standing off the coast, wet at the foot;
//  - a distant ship: a small dark hull with a mast and a lantern at the stern, drifting slowly
//    round the island far out, its light glinting on the water.
// All of it is a handful of draws, no shadows (it is all beyond the shadow camera), and it is lit
// by the same moon and lightning as the board.
import * as THREE from 'three';
import { gustCPU } from './anim.js';

const SEA = -0.30;
const rndOf = (seed) => { let s = seed >>> 0 || 1; return () => ((s = (s * 16807) % 2147483647) / 2147483647); };

// a hill: a round patch of ground raised into one or two peaks, rough, flat shaded
function hillGeometry(rnd, w, d, h) {
  // a polar grid: rings out from the middle
  const R = 9, S = 28, pos = [], idx = [];
  // a ridge of several summits along the long axis, one the highest
  const peaks = [];
  const np = 3 + Math.floor(rnd() * 3), top = Math.floor(rnd() * np);
  for (let i = 0; i < np; i++) peaks.push([-0.7 + 1.4 * (i + 0.3 + rnd() * 0.4) / np, (rnd() - 0.5) * 0.3, i === top ? 1 : 0.35 + rnd() * 0.45, 0.35 + rnd() * 0.3]);
  const ph = [rnd() * 6, rnd() * 6, rnd() * 6];
  pos.push(0, 0, 0);
  for (let r = 1; r <= R; r++) for (let s = 0; s < S; s++) {
    const a = (s / S) * Math.PI * 2, k = r / R;
    const jr = k * (1 + (r === R ? 0 : (rnd() - 0.5) * 0.08));
    pos.push(Math.cos(a) * jr, 0, Math.sin(a) * jr);
  }
  for (let i = 0; i < pos.length; i += 3) {
    const x = pos[i], z = pos[i + 2];
    let y = 0;
    for (const [px, pz, hh, rr] of peaks) {
      const dd = Math.hypot((x - px) / rr, (z - pz) / (rr * 1.6));
      y = Math.max(y, hh * Math.pow(Math.max(0, 1 - dd * 0.75), 1.8));
    }
    const edge = Math.hypot(x, z);
    // gullies and spurs: a few sines across it, more on the high ground
    y *= 0.82 + 0.1 * Math.sin(x * 13 + ph[0]) * Math.sin(z * 9 + ph[1]) + 0.08 * Math.sin(x * 29 + z * 17 + ph[2]);
    y *= 1 - Math.pow(edge, 4);
    y += (rnd() - 0.5) * 0.04 * (1 - edge);
    pos[i] = x * w; pos[i + 1] = y * h - 0.08; pos[i + 2] = z * d;
  }
  for (let s = 0; s < S; s++) idx.push(0, 1 + ((s + 1) % S), 1 + s);
  for (let r = 1; r < R; r++) for (let s = 0; s < S; s++) {
    const a = 1 + (r - 1) * S + s, b = 1 + (r - 1) * S + (s + 1) % S, c = a + S, e = b + S;
    idx.push(a, b, c, b, e, c);
  }
  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  geo.setIndex(idx);
  return geo.toNonIndexed();
}

// a sea stack: a rough, slightly leaning pillar, darker and wet at the foot, paler on top
function stackGeometry(rnd, r, h) {
  const g = new THREE.CylinderGeometry(r * (0.45 + rnd() * 0.3), r, h, 7, 7, false);
  g.translate(0, h / 2, 0);
  const p = g.attributes.position, lean = [(rnd() - 0.5) * 0.25, (rnd() - 0.5) * 0.25];
  const col = [];
  const keyOf = (i) => `${p.getX(i).toFixed(4)},${p.getY(i).toFixed(4)},${p.getZ(i).toFixed(4)}`;
  const jit = new Map();
  for (let i = 0; i < p.count; i++) {
    const k = keyOf(i);
    if (!jit.has(k)) jit.set(k, [(rnd() - 0.5) * r * 0.55, (rnd() - 0.5) * h * 0.06, (rnd() - 0.5) * r * 0.55]);
  }
  for (let i = 0; i < p.count; i++) {
    const [jx, jy, jz] = jit.get(keyOf(i)), y = p.getY(i), t = y / h;
    p.setXYZ(i, p.getX(i) + jx + lean[0] * y, y + jy + SEA - 0.05, p.getZ(i) + jz + lean[1] * y);
    const wet = 1 - THREE.MathUtils.smoothstep(y, 0.03, 0.12);
    const c = new THREE.Color(0.13, 0.135, 0.14).lerp(new THREE.Color(0.035, 0.045, 0.04), wet * 0.9)
      .lerp(new THREE.Color(0.2, 0.2, 0.19), THREE.MathUtils.smoothstep(t, 0.8, 1.0) * 0.5);
    col.push(c.r, c.g, c.b);
  }
  g.setAttribute('color', new THREE.Float32BufferAttribute(col, 3));
  const geo = g.toNonIndexed();
  geo.computeVertexNormals();
  return geo;
}

// the ship: a small fishing ketch far off, seen as a dark shape
function shipGroup() {
  const ship = new THREE.Group();
  const dark = new THREE.MeshStandardMaterial({ color: 0x15181c, roughness: 0.9, flatShading: true });
  const sail = new THREE.MeshStandardMaterial({ color: 0x55504a, roughness: 1, flatShading: true, side: THREE.DoubleSide });
  // hull: a boat-shaped prism
  const shape = new THREE.Shape();
  shape.moveTo(-0.26, 0.05); shape.lineTo(0.2, 0.05); shape.quadraticCurveTo(0.3, 0.05, 0.33, 0.08);
  shape.lineTo(0.24, -0.02); shape.lineTo(-0.22, -0.02); shape.lineTo(-0.27, 0.07); shape.closePath();
  const hull = new THREE.Mesh(new THREE.ExtrudeGeometry(shape, { depth: 0.1, bevelEnabled: false }).translate(0, 0, -0.05), dark);
  hull.scale.set(1, 1, 1);
  // narrow the hull towards bow and stern
  const hp = hull.geometry.attributes.position;
  for (let i = 0; i < hp.count; i++) { const x = hp.getX(i); hp.setZ(i, hp.getZ(i) * (1 - Math.pow(Math.abs(x) / 0.34, 2.5) * 0.8)); }
  hull.geometry.computeVertexNormals();
  ship.add(hull);
  const mast = new THREE.Mesh(new THREE.CylinderGeometry(0.004, 0.006, 0.42, 5).translate(0.04, 0.26, 0), dark);
  ship.add(mast);
  // a reefed mainsail and a small jib, storm-trimmed
  const main = new THREE.BufferGeometry().setFromPoints([new THREE.Vector3(0.035, 0.1, 0), new THREE.Vector3(0.035, 0.36, 0), new THREE.Vector3(-0.2, 0.1, 0.01)]);
  main.computeVertexNormals();
  ship.add(new THREE.Mesh(main, sail));
  const jib = new THREE.BufferGeometry().setFromPoints([new THREE.Vector3(0.045, 0.3, 0), new THREE.Vector3(0.3, 0.08, 0), new THREE.Vector3(0.05, 0.08, 0.005)]);
  jib.computeVertexNormals();
  ship.add(new THREE.Mesh(jib, sail));
  const cabin = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.04, 0.06).translate(-0.14, 0.07, 0), dark);
  ship.add(cabin);
  return ship;
}

function glowTexture() {
  const S = 64, data = new Uint8Array(S * S * 4);
  for (let y = 0; y < S; y++) for (let x = 0; x < S; x++) {
    const r = Math.hypot(x + 0.5 - S / 2, y + 0.5 - S / 2) / (S / 2), i = (y * S + x) * 4;
    const a = Math.max(0, Math.exp(-r * r * 5) * 0.8 + Math.exp(-r * r * 40) * 0.6) * (1 - Math.min(1, r));
    data[i] = data[i + 1] = data[i + 2] = 255; data[i + 3] = 255 * Math.min(1, a);
  }
  const t = new THREE.DataTexture(data, S, S);
  t.magFilter = t.minFilter = THREE.LinearFilter; t.needsUpdate = true;
  return t;
}

export function makeHorizon(scene, { seed = 7 } = {}) {
  const rnd = rndOf(seed * 7919 + 13);
  const group = new THREE.Group();
  group.name = 'horizon';
  scene.add(group);

  // far islands, spread round the compass, never two in the same quarter of the sky
  const hillMat = new THREE.MeshStandardMaterial({ color: 0x23282e, roughness: 1, flatShading: true });
  const start = rnd() * Math.PI * 2;
  for (let i = 0; i < 6; i++) {
    const a = start + i * (Math.PI * 2 / 6) + (rnd() - 0.5) * 0.6, dist = 17 + rnd() * 9;
    const w = 2.5 + rnd() * 4.5, h = w * (0.12 + rnd() * 0.12);
    const m = new THREE.Mesh(hillGeometry(rnd, w, w * (0.3 + rnd() * 0.2), h), hillMat);
    m.geometry.computeVertexNormals();
    m.position.set(Math.cos(a) * dist, SEA, Math.sin(a) * dist);
    m.rotation.y = -a + Math.PI / 2 + (rnd() - 0.5) * 0.5;      // lying along the horizon, mostly
    m.name = 'far_island';
    group.add(m);
  }

  // sea stacks off the coast: a few groups of one to three pillars
  const stackMat = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.85, flatShading: true });
  const stacks = [];
  const s0 = rnd() * Math.PI * 2;
  for (let i = 0; i < 4; i++) {
    const a = s0 + i * (Math.PI / 2) + (rnd() - 0.5) * 0.9, dist = 6.2 + rnd() * 2.0;
    const cx = Math.cos(a) * dist, cz = Math.sin(a) * dist, n = 1 + Math.floor(rnd() * 3);
    for (let k = 0; k < n; k++) {
      const r = (k ? 0.07 : 0.12) + rnd() * 0.08, h = (k ? 0.3 : 0.6) + rnd() * 0.6;
      const x = cx + (k ? (rnd() - 0.5) * 0.9 : 0), z = cz + (k ? (rnd() - 0.5) * 0.9 : 0);
      const m = new THREE.Mesh(stackGeometry(rnd, r, h), stackMat);
      m.position.set(x, 0, z);
      m.rotation.y = rnd() * 6.28;
      m.receiveShadow = true;
      m.name = 'sea_stack';
      group.add(m);
      stacks.push({ x, z, r: r * 1.1 });
    }
  }

  // the ship, out past the stacks, going round slowly with the wind on her beam
  const ship = shipGroup();
  ship.name = 'far_ship';
  group.add(ship);
  const glowTex = glowTexture();
  const lamp = new THREE.Sprite(new THREE.SpriteMaterial({ map: glowTex, color: 0xffb060, blending: THREE.AdditiveBlending, depthWrite: false, fog: false, transparent: true }));
  lamp.scale.setScalar(0.35);
  lamp.renderOrder = 6;
  group.add(lamp);
  const lampCore = new THREE.Sprite(new THREE.SpriteMaterial({ map: glowTex, color: 0xfff0d0, blending: THREE.AdditiveBlending, depthWrite: false, fog: false, transparent: true }));
  lampCore.scale.setScalar(0.08);
  lampCore.renderOrder = 6;
  group.add(lampCore);
  // its light on the water: a long streak lying on the sea, pointing at the viewer
  const glintMat = new THREE.MeshBasicMaterial({ map: glowTex, color: 0xff9a40, blending: THREE.AdditiveBlending, depthWrite: false, fog: false, transparent: true });
  const glint = new THREE.Mesh(new THREE.PlaneGeometry(1, 1).rotateX(-Math.PI / 2), glintMat);
  glint.renderOrder = 3;
  group.add(glint);
  const RING = 11.5 + rnd() * 2, PERIOD = 420, phase0 = rnd() * Math.PI * 2;
  const stern = new THREE.Vector3(), v = new THREE.Vector3();

  const fogAt = (d) => {
    const f = scene.fog;
    if (!f) return 0;
    if (f.isFogExp2) return 1 - Math.exp(-(f.density * d) * (f.density * d));
    return THREE.MathUtils.smoothstep(d, f.near, f.far);
  };

  return {
    group,
    stacks,
    update(t, camera, { flash = 0 } = {}) {
      const a = phase0 + (t / PERIOD) * Math.PI * 2;
      ship.position.set(Math.cos(a) * RING, SEA, Math.sin(a) * RING);
      ship.rotation.set(0, 0, 0);
      ship.rotation.y = -a;                                        // sailing round, bow ahead
      const g = gustCPU(ship.position.x, ship.position.z, t);
      ship.rotation.x = 0.07 + 0.12 * g + 0.04 * Math.sin(t * 0.9);   // heeling to the gusts
      ship.rotation.z = 0.05 * Math.sin(t * 0.7 + 1);                 // pitching in the swell
      ship.position.y = SEA + 0.008 * Math.sin(t * 1.1);
      ship.updateMatrixWorld(true);
      stern.set(-0.24, 0.13, 0).applyMatrix4(ship.matrixWorld);
      const d = camera.position.distanceTo(stern), fog = fogAt(d);
      const flick = 1 + 0.12 * Math.sin(t * 7.3) * Math.sin(t * 3.1 + 1);
      const k = (1 - 0.85 * fog) * flick;
      lamp.position.copy(stern); lampCore.position.copy(stern);
      // the halo keeps a few pixels' size however far it is (a far light still reads as a point)
      const px = Math.max(1, d / 14);
      lamp.scale.setScalar(0.3 * px); lampCore.scale.setScalar(0.07 * px);
      lamp.material.opacity = 0.9 * k; lampCore.material.opacity = 1.0 * k;
      // the glint: from below the lamp towards the camera, along the water
      v.set(camera.position.x - stern.x, 0, camera.position.z - stern.z).normalize();
      glint.position.set(stern.x + v.x * 0.55 * px, SEA + 0.003, stern.z + v.z * 0.55 * px);
      glint.rotation.y = Math.atan2(v.x, v.z);
      glint.scale.set(0.12 * px, 1, 1.1 * px);
      glintMat.opacity = 0.5 * k * (0.75 + 0.25 * Math.sin(t * 2.3));
      // the far hills: the moonlight is all they get; lightning shows their shapes for a moment
      hillMat.emissive.setRGB(0.012, 0.015, 0.022).multiplyScalar(1 + 6 * flash);
    },
  };
}
