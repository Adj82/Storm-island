// Villagers: one worker in the owner's colour on every resource tile a Bunker (or Stronghold)
// touches, standing on the side nearest that Bunker and working the tile: chopping (Forest),
// scything (Fields), picking at the rock (Quarry), digging (Clay), fishing (Pond). Desert: nobody.
//
// The figure is a small jointed low-poly body (no skinning): pelvis, spine, head and wide hat,
// two-bone arms and legs. Each work loop animates the TOOL along keyframes, and both hands follow
// it by two-bone IK, so the grip always holds; the legs stand on planted feet the same way.
// Everything is a pure function of time, like the tile animations.
import * as THREE from 'three';

export const PLAYERS = [
  { name: 'Red', hex: 0xD8372B }, { name: 'Blue', hex: 0x2F7FE0 },
  { name: 'Gold', hex: 0xE3A21A }, { name: 'Cream', hex: 0xE9E1CF },
];
export const JOBS = { forest: 'chop', fields: 'scythe', quarry: 'pick', clay: 'dig', fishing: 'fish' };

const BODY_H = 1.9;                       // modelled in "body units" (a person ~1.8 tall)...
export const SCALE = 0.058 / BODY_H;      // ...and shrunk to the board: ~1.3x a true-scale worker
export const SIZE = 2;                    // drawn twice that, so a worker reads from the top view (user's choice)

// ---- materials -----------------------------------------------------------------------------
const M = {
  skin: new THREE.MeshStandardMaterial({ color: 0x9a6f55, roughness: 0.8, flatShading: true }),
  trousers: new THREE.MeshStandardMaterial({ color: 0x3a332d, roughness: 0.9, flatShading: true }),
  boots: new THREE.MeshStandardMaterial({ color: 0x1c1713, roughness: 0.7, flatShading: true }),
  leather: new THREE.MeshStandardMaterial({ color: 0x2a1c12, roughness: 0.7, flatShading: true }),
  wood: new THREE.MeshStandardMaterial({ color: 0x7a5534, roughness: 0.75, flatShading: true }),
  iron: new THREE.MeshStandardMaterial({ color: 0x6d7074, roughness: 0.35, metalness: 0.7, flatShading: true }),
  glow: new THREE.MeshStandardMaterial({ color: 0x000000, emissive: 0xffa646, emissiveIntensity: 2.6 }),
  float: new THREE.MeshStandardMaterial({ color: 0xc8402a, roughness: 0.5, emissive: 0x501008, emissiveIntensity: 0.5 }),
  clod: new THREE.MeshStandardMaterial({ color: 0x6a2c12, roughness: 0.9, flatShading: true }),
};
const playerMats = new Map();
function cloth(hex) {
  if (!playerMats.has(hex)) {
    const c = new THREE.Color(hex);
    playerMats.set(hex, {
      tunic: new THREE.MeshStandardMaterial({ color: c, roughness: 0.8, flatShading: true, emissive: c, emissiveIntensity: 0.10 }),
      hat: new THREE.MeshStandardMaterial({ color: c.clone().multiplyScalar(0.92), roughness: 0.7, flatShading: true,
                                            emissive: c, emissiveIntensity: 0.14 }),
    });
  }
  return playerMats.get(hex);
}

// ---- geometry helpers ----------------------------------------------------------------------
function mesh(geo, mat, x = 0, y = 0, z = 0) {
  const m = new THREE.Mesh(geo, mat);
  m.position.set(x, y, z);
  m.castShadow = true;
  return m;
}
// a limb segment hanging from its joint: from y=0 down to y=-len
function limb(len, r0, r1, mat) {
  return mesh(new THREE.CylinderGeometry(r0, r1, len, 6).translate(0, -len / 2, 0), mat);
}
function group(parent, x = 0, y = 0, z = 0) {
  const g = new THREE.Group();
  g.position.set(x, y, z);
  parent.add(g);
  return g;
}

// ---- tools: handle along +z from the butt (z = 0); local +y is the "head up" side ----------
function tool(kind) {
  const g = new THREE.Group();
  const handle = (len, r = 0.024) => g.add(mesh(new THREE.CylinderGeometry(r, r, len, 6).rotateX(Math.PI / 2).translate(0, 0, len / 2), M.wood));
  if (kind === 'chop') {
    handle(0.78);
    const head = new THREE.BoxGeometry(0.035, 0.16, 0.11);
    const pa = head.attributes.position;
    for (let i = 0; i < pa.count; i++) if (pa.getY(i) < 0) pa.setZ(i, pa.getZ(i) * 1.6);   // flared bit
    head.computeVertexNormals();
    g.add(mesh(head, M.iron, 0, -0.05, 0.72));
    g.userData.grips = [0.06, 0.42];
  } else if (kind === 'scythe') {
    handle(1.3, 0.022);
    g.add(mesh(new THREE.CylinderGeometry(0.016, 0.016, 0.16, 5).rotateZ(Math.PI / 2).translate(0.06, 0, 0.62), M.wood)); // the nib
    // the blade: a flat crescent off the end of the snath, lying near level, its edge leading
    const sh = new THREE.Shape();
    sh.moveTo(0, 0);
    sh.quadraticCurveTo(0.34, 0.06, 0.66, -0.12);          // the back of the blade
    sh.quadraticCurveTo(0.36, -0.02, 0.0, -0.11);           // the cutting edge, curving in to the heel
    sh.lineTo(0, 0);
    const blade = new THREE.ShapeGeometry(sh, 8).rotateX(-Math.PI / 2).translate(0, 0, 1.26);
    const bm = M.iron.clone();
    bm.side = THREE.DoubleSide;
    g.add(mesh(blade, bm));
    g.userData.grips = [0.08, 0.62];
  } else if (kind === 'pick') {
    handle(0.8);
    const tip = (s) => g.add(mesh(new THREE.ConeGeometry(0.03, 0.26, 5).rotateX(s * Math.PI / 2 * -1).translate(0, s * 0.13, 0.78), M.iron));
    tip(1); tip(-1);
    g.userData.grips = [0.06, 0.45];
  } else if (kind === 'dig') {
    handle(1.0);
    g.add(mesh(new THREE.BoxGeometry(0.2, 0.018, 0.26).translate(0, 0, 1.12), M.iron));
    const clod = mesh(new THREE.IcosahedronGeometry(0.09, 0), M.clod, 0, 0.06, 1.12);
    clod.name = 'clod';
    g.add(clod);
    g.userData.grips = [0.06, 0.55];
  } else if (kind === 'fish') {
    g.add(mesh(new THREE.CylinderGeometry(0.008, 0.026, 2.0, 5).rotateX(Math.PI / 2).translate(0, 0, 1.0), M.wood));
    g.add(mesh(new THREE.CylinderGeometry(0.04, 0.04, 0.05, 8).rotateZ(Math.PI / 2).translate(0, -0.04, 0.22), M.iron)); // reel
    g.userData.grips = [0.08, 0.36];
    g.userData.tip = new THREE.Vector3(0, 0, 2.0);
  }
  return g;
}

// ---- the work loops: keyframes of the tool and the body ------------------------------------
// p: tool butt in the waist frame (x = the worker's left, y up, z forward); dir: handle direction;
// up: the tool's head-up side; spine: lean forward, twist (+ to the left), side bend, in degrees.
const K = (t, crouch, spine, p, dir, up, ease = 'smooth') => ({ t, crouch, spine, p, dir, up, ease });
const LOOPS = {
  chop: [
    K(0.0, 0.04, [10, 0, 0], [-0.04, 0.10, 0.28], [0.15, -0.05, 1], [0, 1, 0.1]),
    K(0.6, 0.02, [-6, -32, 4], [-0.16, 0.64, 0.06], [0.25, 0.85, -0.45], [0, 0.45, 0.9]),
    K(0.82, 0.10, [24, 14, -4], [0.0, 0.14, 0.34], [0.22, -0.32, 1], [0, 1, 0.3], 'fast'),
    K(1.05, 0.10, [22, 12, -4], [0.0, 0.16, 0.33], [0.22, -0.28, 1], [0, 1, 0.3]),
    K(1.6, 0.04, [10, 0, 0], [-0.04, 0.10, 0.28], [0.15, -0.05, 1], [0, 1, 0.1]),
  ],
  scythe: [
    K(0.0, 0.08, [16, -38, 0], [-0.18, 0.04, 0.18], [-0.42, -0.72, 0.55], [0, 1, 0]),
    K(1.05, 0.08, [16, 34, 0], [0.16, 0.04, 0.18], [0.48, -0.72, 0.5], [0, 1, 0]),
    K(1.55, 0.06, [12, 0, 0], [0.0, 0.16, 0.22], [0.0, -0.62, 0.8], [0, 1, 0]),
    K(2.1, 0.08, [16, -38, 0], [-0.18, 0.04, 0.18], [-0.42, -0.72, 0.55], [0, 1, 0]),
  ],
  pick: [
    K(0.0, 0.06, [16, 0, 0], [0.0, 0.08, 0.26], [0, -0.45, 1], [0, 1, 0.45]),
    K(0.62, 0.02, [-10, -8, 0], [-0.04, 0.66, 0.04], [0.05, 0.86, -0.5], [0, 0.5, 0.86]),
    K(0.82, 0.14, [34, 0, 0], [0.0, 0.04, 0.36], [0, -0.6, 1], [0, 1, 0.6], 'fast'),
    K(1.08, 0.14, [32, 0, 0], [0.0, 0.06, 0.35], [0, -0.55, 1], [0, 1, 0.55]),
    K(1.5, 0.06, [16, 0, 0], [0.0, 0.08, 0.26], [0, -0.45, 1], [0, 1, 0.45]),
  ],
  dig: [
    K(0.0, 0.10, [26, 0, 0], [0.0, 0.16, 0.24], [0, -0.78, 0.62], [0, 0.62, 0.78]),
    K(0.55, 0.16, [36, 0, 0], [0.0, 0.02, 0.30], [0, -0.62, 0.78], [0, 0.78, 0.62]),
    K(1.1, 0.06, [20, -12, 0], [-0.04, 0.26, 0.30], [-0.05, -0.12, 1], [0, 1, 0.12]),
    K(1.6, 0.04, [6, -52, 0], [-0.10, 0.40, 0.28], [-0.45, 0.25, 0.85], [-0.9, 0.4, 0.15], 'fast'),
    K(2.0, 0.06, [14, -12, 0], [0.0, 0.26, 0.30], [0, -0.45, 0.9], [0, 0.9, 0.45]),
    K(2.6, 0.10, [26, 0, 0], [0.0, 0.16, 0.24], [0, -0.78, 0.62], [0, 0.62, 0.78]),
  ],
  fish: [
    K(0.0, 0.02, [6, 0, 0], [-0.06, 0.18, 0.24], [0, 0.72, 0.7], [0, 0.7, -0.72]),
    K(0.7, 0.02, [-4, -10, 0], [-0.10, 0.48, 0.06], [0.05, 0.88, -0.45], [0, 0.45, 0.88]),
    K(0.95, 0.04, [12, 4, 0], [-0.04, 0.20, 0.30], [0, 0.22, 0.97], [0, 0.97, -0.22], 'fast'),
    K(1.6, 0.02, [6, 0, 0], [-0.06, 0.18, 0.24], [0, 0.66, 0.75], [0, 0.75, -0.66]),
    K(7.0, 0.02, [6, 0, 0], [-0.06, 0.18, 0.24], [0, 0.64, 0.77], [0, 0.77, -0.64]),
    K(7.25, 0.03, [9, 0, 0], [-0.06, 0.14, 0.26], [0, 0.52, 0.85], [0, 0.85, -0.52], 'fast'),   // a bite: the tip dips
    K(7.6, 0.02, [4, 0, 0], [-0.06, 0.24, 0.22], [0, 0.82, 0.57], [0, 0.57, -0.82]),            // strike
    K(10.4, 0.02, [4, 0, 0], [-0.06, 0.22, 0.22], [0, 0.8, 0.6], [0, 0.6, -0.8]),               // reeling in
    K(11.2, 0.02, [6, 0, 0], [-0.06, 0.18, 0.24], [0, 0.72, 0.7], [0, 0.7, -0.72]),
    K(12.0, 0.02, [6, 0, 0], [-0.06, 0.18, 0.24], [0, 0.72, 0.7], [0, 0.7, -0.72]),
  ],
};
for (const keys of Object.values(LOOPS)) {
  for (const k of keys) {
    const z = new THREE.Vector3(...k.dir).normalize();
    const x = new THREE.Vector3(...k.up).cross(z).normalize();
    const y = z.clone().cross(x);
    k.q = new THREE.Quaternion().setFromRotationMatrix(new THREE.Matrix4().makeBasis(x, y, z));
    k.pv = new THREE.Vector3(...k.p);
  }
}

function sampleLoop(keys, t, out) {
  const T = keys[keys.length - 1].t;
  const tc = ((t % T) + T) % T;
  let i = 0;
  while (i < keys.length - 2 && keys[i + 1].t <= tc) i++;
  const a = keys[i], b = keys[i + 1];
  let u = (tc - a.t) / (b.t - a.t);
  u = b.ease === 'fast' ? u * u * (2 - u) * 0.5 + u * 0.5 * u : u * u * (3 - 2 * u);   // strikes accelerate
  out.crouch = a.crouch + (b.crouch - a.crouch) * u;
  for (let k = 0; k < 3; k++) out.spine[k] = a.spine[k] + (b.spine[k] - a.spine[k]) * u;
  out.p.lerpVectors(a.pv, b.pv, u);
  out.q.slerpQuaternions(a.q, b.q, u);
  out.tc = tc;
  out.T = T;
  return out;
}

// ---- two-bone IK ---------------------------------------------------------------------------
const DOWN = new THREE.Vector3(0, -1, 0);
const _d = new THREE.Vector3(), _u = new THREE.Vector3(), _perp = new THREE.Vector3(), _e = new THREE.Vector3(),
  _f = new THREE.Vector3(), _qi = new THREE.Quaternion();
// root/mid: joint groups (mid a child of root); target and pole in root's parent frame
function ik(root, mid, a, b, target, pole) {
  _d.copy(target).sub(root.position);
  const len = THREE.MathUtils.clamp(_d.length(), Math.abs(a - b) + 1e-3, a + b - 1e-4);
  _d.normalize();
  const A = Math.acos(THREE.MathUtils.clamp((a * a + len * len - b * b) / (2 * a * len), -1, 1));
  _perp.copy(pole).addScaledVector(_d, -pole.dot(_d)).normalize();
  _u.copy(_d).multiplyScalar(Math.cos(A)).addScaledVector(_perp, Math.sin(A));
  root.quaternion.setFromUnitVectors(DOWN, _u);
  _e.copy(root.position).addScaledVector(_u, a);
  _f.copy(root.position).addScaledVector(_d, len).sub(_e).normalize();
  _f.applyQuaternion(_qi.copy(root.quaternion).invert());
  mid.quaternion.setFromUnitVectors(DOWN, _f);
}

// ---- the figure ----------------------------------------------------------------------------
const UPPER = 0.3, FORE = 0.32, THIGH = 0.45, SHIN = 0.43, HIP_Y = 0.95;

// ---- the day around the work: rests, glances, trips to the pile, a few steps along the row ----
// Each worker runs a fixed timetable built from its seed (work bouts of 8-12 s, then something
// else), so like everything here it is a pure function of time.
const WALK_V = 0.9, STRIDE = 0.42;                  // body units per second; one step
// How a tool is carried in the right hand (waist frame): the hand, the handle's direction and
// "up" side, and where along the handle the hand holds it.
const HOLD = {
  chop:   { hand: [-0.27, -0.12, 0.06], dir: [0.05, -0.95, 0.3], up: [0, 0.3, 0.95], grip: 0.08 },
  pick:   { hand: [-0.27, -0.12, 0.06], dir: [0.05, -0.95, 0.3], up: [0, 0.3, 0.95], grip: 0.08 },
  dig:    { hand: [-0.27, -0.10, 0.08], dir: [0, -0.62, 0.78], up: [0, 0.78, 0.62], grip: 0.55 },
  scythe: { hand: [-0.24, 0.40, 0.10], dir: [0.06, 0.5, -0.86], up: [0, 0.86, 0.5], grip: 0.62 },
  fish:   { hand: [-0.27, -0.06, 0.14], dir: [0, 0.8, -0.6], up: [0, 0.6, 0.8], grip: 0.3 },
};
for (const h of Object.values(HOLD)) {
  const z = new THREE.Vector3(...h.dir).normalize();
  const x = new THREE.Vector3(...h.up).cross(z).normalize();
  h.q = new THREE.Quaternion().setFromRotationMatrix(new THREE.Matrix4().makeBasis(x, z.clone().cross(x), z));
  h.handV = new THREE.Vector3(...h.hand);
  h.p = h.handV.clone().addScaledVector(z, -h.grip);
}
const V = (x, y, z) => new THREE.Vector3(x, y, z);
const LSIDE = V(0.25, -0.12, 0.04), RSIDE = V(-0.25, -0.12, 0.04), LBACK = V(0.17, 0.02, -0.16),
  BROW = V(0.04, 0.72, 0.17), MOUTH = V(0.03, 0.62, 0.19), WAVE = V(0.34, 1.0, 0.14), BASKET = V(0.34, -0.42, 0.2),
  LLOW = V(0.16, -0.42, 0.42), RLOW = V(-0.16, -0.42, 0.42), LCARRY = V(0.17, 0.13, 0.27), RCARRY = V(-0.17, 0.13, 0.27);

function rng(seed) {                                 // mulberry32
  let a = (seed * 2654435761) >>> 0;
  return () => {
    a = (a + 0x6D2B79F5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
const smooth = (u) => { u = Math.min(1, Math.max(0, u)); return u * u * (3 - 2 * u); };
const ramp = (s, d, r) => smooth(Math.min(s / r, (d - s) / r, 1));
const wrapA = (a) => Math.atan2(Math.sin(a), Math.cos(a));
const lerpA = (a, b, u) => a + wrapA(b - a) * u;

// a pose: body, the tool in the waist frame, and each hand either on the tool (rOn/lOn = 1, at
// distance rd/ld along the handle) or free at R/L
function newPose() {
  return { crouch: 0, spine: [0, 0, 0], neck: [0, 0], tp: new THREE.Vector3(), tq: new THREE.Quaternion(),
           rOn: 0, lOn: 0, rd: 0, ld: 0, R: new THREE.Vector3(), L: new THREE.Vector3() };
}
function mixPose(a, b, u, o) {
  o.crouch = a.crouch + (b.crouch - a.crouch) * u;
  for (let i = 0; i < 3; i++) o.spine[i] = a.spine[i] + (b.spine[i] - a.spine[i]) * u;
  for (let i = 0; i < 2; i++) o.neck[i] = a.neck[i] + (b.neck[i] - a.neck[i]) * u;
  o.tp.lerpVectors(a.tp, b.tp, u);
  o.tq.slerpQuaternions(a.tq, b.tq, u);
  for (const k of ['rOn', 'lOn', 'rd', 'ld']) o[k] = a[k] + (b[k] - a[k]) * u;
  o.R.lerpVectors(a.R, b.R, u);
  o.L.lerpVectors(a.L, b.L, u);
  return o;
}

export function makeVillager(hex, job, seed = 0, opts = {}) {
  const C = cloth(hex);
  const size = opts.size ?? SIZE;                    // board-readability multiplier on top of SCALE
  const k = 1 / (SCALE * size);                      // tile units -> body units
  const root = new THREE.Group();                    // sits at the tile's origin; inside it all is body units
  root.scale.setScalar(SCALE * size);
  const fig = group(root);                           // the worker, who moves about
  const props = group(root);                         // things that stay put: the log, the pile, a dropped tool
  if (opts.ring) {                                   // a soft ring in the owner's colour round the feet
    const ring = new THREE.Mesh(new THREE.RingGeometry(0.62, 0.86, 32).rotateX(-Math.PI / 2),
      new THREE.MeshBasicMaterial({ color: hex, transparent: true, opacity: 0.6, depthWrite: false }));
    ring.position.y = 0.04;
    ring.renderOrder = 2;
    fig.add(ring);
  }
  const body = group(fig, 0, HIP_Y, 0);
  body.add(mesh(new THREE.BoxGeometry(0.34, 0.16, 0.2), M.trousers, 0, -0.03, 0));
  const waist = group(body, 0, 0.03, 0);
  const torso = new THREE.CylinderGeometry(0.17, 0.2, 0.52, 7);
  torso.scale(1, 1, 0.68);
  waist.add(mesh(torso.translate(0, 0.28, 0), C.tunic));
  waist.add(mesh(new THREE.CylinderGeometry(0.2, 0.24, 0.2, 7).scale(1, 1, 0.72).translate(0, -0.06, 0), C.tunic));   // the skirt
  waist.add(mesh(new THREE.CylinderGeometry(0.205, 0.205, 0.045, 7).scale(1, 1, 0.72).translate(0, 0.04, 0), M.leather));
  waist.add(mesh(new THREE.BoxGeometry(0.07, 0.09, 0.07), M.glow, 0.19, -0.04, 0.1));                                 // belt lantern
  waist.add(mesh(new THREE.BoxGeometry(0.08, 0.02, 0.08), M.iron, 0.19, 0.015, 0.1));
  const neck = group(waist, 0, 0.55, 0.01);
  neck.add(mesh(new THREE.IcosahedronGeometry(0.115, 1), M.skin, 0, 0.14, 0));
  neck.add(mesh(new THREE.CylinderGeometry(0.31, 0.31, 0.028, 12), C.hat, 0, 0.225, 0));                              // the brim
  neck.add(mesh(new THREE.CylinderGeometry(0.115, 0.14, 0.13, 9), C.hat, 0, 0.3, 0));
  neck.add(mesh(new THREE.CylinderGeometry(0.142, 0.142, 0.03, 9), M.leather, 0, 0.255, 0));                          // hat band

  const arm = (side) => {                       // side +1: the worker's left (+x), -1: right
    const sh = group(waist, side * 0.215, 0.5, 0);
    sh.add(limb(UPPER, 0.065, 0.055, C.tunic));
    const el = group(sh, 0, -UPPER, 0);
    el.add(limb(FORE - 0.04, 0.05, 0.04, M.skin));
    el.add(mesh(new THREE.IcosahedronGeometry(0.052, 0), M.skin, 0, -FORE + 0.01, 0));
    return { sh, el, pole: new THREE.Vector3(side * 0.9, -0.7, -0.5) };
  };
  const leg = (side) => {
    const hp = group(body, side * 0.1, -0.02, 0);
    hp.add(limb(THIGH, 0.085, 0.07, M.trousers));
    const kn = group(hp, 0, -THIGH, 0);
    kn.add(limb(SHIN, 0.065, 0.055, M.trousers));
    kn.add(mesh(new THREE.BoxGeometry(0.11, 0.08, 0.21), M.boots, 0, -SHIN - 0.03, 0.04));
    return { hp, kn, foot: new THREE.Vector3(side * 0.12, 0.075, side * 0.04) };
  };
  const L = arm(1), R = arm(-1), LL = leg(1), LR = leg(-1);

  // where the worker works: home, and for the reaper and the fisher a second spot along the row/bank
  const toBody = (s) => s && ({ x: s.x * k, y: s.y * k, z: s.z * k, yaw: s.yaw ?? 0,
    waterY: (s.waterY ?? -0.5) / size + 0.06, castTo: (s.castTo ?? 3.0) / size,
    path: s.path ? s.path.map(([x, y, z]) => new THREE.Vector3(x * k, y * k, z * k)) : null });
  const home = opts.x !== undefined ? toBody(opts) : { x: 0, y: 0, z: 0, yaw: 0, waterY: (opts.waterY ?? -0.5) / size + 0.06,
                                                       castTo: (opts.castTo ?? 3.0) / size };
  const alt = toBody(opts.alt);
  const pile = toBody(opts.pile);
  const spots = [home, alt || home];
  const homeG = group(props, home.x, home.y, home.z);
  homeG.rotation.y = home.yaw;

  if (job === 'chop') {                         // the felled log he's bucking, and the chips
    const lg = new THREE.Group();
    const bark = new THREE.MeshStandardMaterial({ color: 0x4a3626, roughness: 0.85, flatShading: true });
    const end = new THREE.MeshStandardMaterial({ color: 0xb08a5a, roughness: 0.8, flatShading: true });
    lg.add(mesh(new THREE.CylinderGeometry(0.15, 0.17, 1.5, 7).rotateZ(Math.PI / 2), [bark, end, end]));
    lg.add(mesh(new THREE.BoxGeometry(0.06, 0.06, 0.12).rotateY(0.6), M.wood, 0.25, -0.12, -0.25));
    for (let i = 0; i < 7; i++) {
      const chip = mesh(new THREE.BoxGeometry(0.05, 0.012, 0.03), end, Math.sin(i * 7.1 + seed) * 0.35, -0.15, -0.18 - Math.abs(Math.cos(i * 3.3)) * 0.2);
      chip.rotation.y = i * 1.3;
      lg.add(chip);
    }
    lg.position.set(0.05, 0.16, 0.92);
    lg.rotation.y = 0.12;
    homeG.add(lg);
  }
  if (job === 'fish') {                          // the creel at his side
    const wicker = new THREE.MeshStandardMaterial({ color: 0x6b4f2a, roughness: 0.9, flatShading: true });
    homeG.add(mesh(new THREE.CylinderGeometry(0.15, 0.12, 0.2, 8), wicker, 0.5, 0.1, 0.12));
    homeG.add(mesh(new THREE.CylinderGeometry(0.155, 0.155, 0.03, 8), M.leather, 0.5, 0.2, 0.12));
  }

  // what he carries to his pile, and the pile it goes on
  const LOADS = {
    chop: { color: 0x5a4030, make: (m) => new THREE.Mesh(new THREE.CylinderGeometry(0.09, 0.1, 0.55, 7).rotateZ(Math.PI / 2), m) },
    scythe: { color: 0xb08a40, make: (m) => new THREE.Mesh(new THREE.CylinderGeometry(0.1, 0.07, 0.6, 7).rotateZ(Math.PI / 2), m) },
    pick: { color: 0x5d5a58, make: (m) => new THREE.Mesh(new THREE.IcosahedronGeometry(0.14, 0), m) },
    dig: { color: 0x7a3a1c, make: (m) => new THREE.Mesh(new THREE.IcosahedronGeometry(0.15, 0), m) },
  };
  let load = null;
  if (pile && LOADS[job]) {
    const lm = new THREE.MeshStandardMaterial({ color: LOADS[job].color, roughness: 0.85, flatShading: true });
    load = LOADS[job].make(lm);
    load.castShadow = true;
    load.position.set(0, 0.13, 0.34);
    load.visible = false;
    waist.add(load);
    const pg = group(props, pile.x, pile.y, pile.z);
    pg.rotation.y = pile.yaw;
    pg.scale.setScalar(1.6);                     // big enough to read from above
    const r = rng(seed * 31 + 5);
    if (job === 'chop') {                        // a small stack of split logs
      for (const [x, y] of [[-0.11, 0.09], [0.11, 0.09], [0, 0.26]]) {
        const l = mesh(new THREE.CylinderGeometry(0.09, 0.1, 0.62, 7).rotateZ(Math.PI / 2), lm, 0, y, x);
        l.rotation.y = (r() - 0.5) * 0.2;
        pg.add(l);
      }
    } else if (job === 'scythe') {               // a stook: sheaves leaning together
      for (let i = 0; i < 4; i++) {
        const a = i * Math.PI / 2 + 0.4;
        const s = mesh(new THREE.ConeGeometry(0.13, 0.62, 7), lm, Math.cos(a) * 0.08, 0.29, Math.sin(a) * 0.08);
        s.rotation.set(Math.sin(a) * 0.25, 0, -Math.cos(a) * 0.25);
        pg.add(s);
      }
    } else {                                     // rubble, or a heap of clay
      for (let i = 0; i < 6; i++) {
        const s = 0.09 + r() * 0.08;
        const b = mesh(new THREE.IcosahedronGeometry(s, 0), lm, (r() - 0.5) * 0.3, s * 0.6 + (i > 3 ? 0.1 : 0), (r() - 0.5) * 0.3);
        b.rotation.set(r() * 3, r() * 3, 0);
        pg.add(b);
      }
    }
  }
  // a flask to drink from, in the left hand
  const flask = mesh(new THREE.CylinderGeometry(0.035, 0.04, 0.13, 7), M.leather, 0, -FORE - 0.02, 0.04);
  flask.visible = false;
  L.el.add(flask);

  const keys = LOOPS[job] || LOOPS.chop;
  const T = keys[keys.length - 1].t;
  const tl = tool(job);
  waist.add(tl);
  const hold = HOLD[job] || HOLD.chop;
  let dropped = null;                            // the tool laid down while he carries
  if (pile && load) {
    dropped = tl.clone();
    dropped.position.set(-0.42, job === 'chop' || job === 'pick' ? 0.06 : 0.03, 0.1);
    dropped.rotation.set(0, -0.5, job === 'chop' || job === 'pick' ? Math.PI / 2 : 0);
    dropped.visible = false;
    homeG.add(dropped);
  }
  const clod = tl.getObjectByName('clod');
  const pose = { crouch: 0, spine: [0, 0, 0], p: new THREE.Vector3(), q: new THREE.Quaternion(), tc: 0, T: 1 };
  const grip = new THREE.Vector3(), foot = new THREE.Vector3(), legPole = new THREE.Vector3(0, 0, 1);
  const rate = 0.92 + 0.16 * ((Math.sin(seed * 91.7) + 1) / 2), off = seed * 13.7;
  const D2R = Math.PI / 180;

  // ---- the poses the day is made of
  const A = newPose(), B = newPose(), Cp = newPose(), out = newPose();
  function loopInto(o, tt) {
    sampleLoop(keys, tt, pose);
    o.crouch = pose.crouch; o.spine[0] = pose.spine[0]; o.spine[1] = pose.spine[1]; o.spine[2] = pose.spine[2];
    o.neck[0] = 0; o.neck[1] = 0;
    o.tp.copy(pose.p); o.tq.copy(pose.q);
    o.rOn = 1; o.lOn = 1; [o.rd, o.ld] = tl.userData.grips;
    o.R.copy(RSIDE); o.L.copy(LSIDE);
    return o;
  }
  function holdInto(o, lfree) {                  // standing easy, tool in the right hand
    o.crouch = 0.02; o.spine[0] = 4; o.spine[1] = 0; o.spine[2] = 0; o.neck[0] = 0; o.neck[1] = 0;
    o.tp.copy(hold.p); o.tq.copy(hold.q);
    o.rOn = 1; o.lOn = 0; o.rd = hold.grip; o.ld = 0;
    o.R.copy(hold.handV); o.L.copy(lfree);
    return o;
  }
  function freeInto(o, r, l, crouch = 0.02, lean = 4) {   // hands free (the tool is down)
    holdInto(o, l);
    o.rOn = 0; o.R.copy(r); o.crouch = crouch; o.spine[0] = lean;
    return o;
  }
  const bendInto = (o) => freeInto(o, RLOW, LLOW, 0.32, 40);
  const carryInto = (o) => freeInto(o, RCARRY, LCARRY, 0.03, -4);

  // ---- the timetable
  let segs = [], total = 1, neighbours = [];
  const pathLen = (p) => { let s = 0; for (let i = 1; i < p.length; i++) s += p[i].distanceTo(p[i - 1]); return s; };
  function build() {
    const r = rng(seed * 7919 + 13);
    segs = []; total = 0;
    const add = (s) => { s.t0 = total; total += s.d; segs.push(s); };
    let at = 0, last = '';
    const tripLen = pile ? pathLen(pile.path) : 0, shiftLen = alt ? pathLen(alt.path) : 0;
    for (let i = 0; i < 10; i++) {
      const n = Math.max(1, Math.round((8 + 4 * r()) * rate / T));
      add({ kind: 'work', at, d: n * T / rate });
      const w = {
        trip: pile && load && at === 0 && last !== 'trip' ? 3 : 0,
        shift: alt && last !== 'shift' ? 2.5 : 0,
        rest: 3,
        glance: neighbours.length && last !== 'glance' ? 1.6 : 0,
      };
      let pick = r() * (w.trip + w.shift + w.rest + w.glance), kind = 'rest';
      for (const [kk, ww] of Object.entries(w)) { if (pick < ww) { kind = kk; break; } pick -= ww; }
      if (kind === 'trip') add({ kind, at, d: 0.8 + 0.8 + 0.5 + tripLen / WALK_V + 0.9 + 0.7 + tripLen / WALK_V + 0.5 + 0.8 });
      else if (kind === 'shift') { add({ kind, from: at, to: 1 - at, d: 0.5 + shiftLen / WALK_V + 0.5 }); at = 1 - at; }
      else if (kind === 'glance') add({ kind, at, nb: Math.floor(r() * 8), wave: r() < 0.5, d: 3.4 });
      else {
        const what = job === 'fish' ? ['stretch', 'look', 'drink', 'wipe'].concat(at === 0 ? ['basket'] : []) : ['stretch', 'wipe', 'drink', 'look'];   // the creel stays at home
        add({ kind: 'rest', at, what: what[Math.floor(r() * what.length)], d: 3 + r() * 1.2 });
      }
      last = kind;
    }
    if (at === 1) add({ kind: 'shift', from: 1, to: 0, d: 0.5 + shiftLen / WALK_V + 0.5 });
  }
  build();

  // along a path: position and heading at distance s
  const _pa = new THREE.Vector3(), _pb = new THREE.Vector3();
  function along(path, s, outV) {
    let i = 1;
    for (; i < path.length - 1; i++) { const l = path[i].distanceTo(path[i - 1]); if (s <= l) break; s -= l; }
    const l = path[i].distanceTo(path[i - 1]) || 1;
    outV.lerpVectors(path[i - 1], path[i], Math.min(1, s / l));
    return outV;
  }
  function heading(path, s, len) {
    along(path, Math.max(0, s - 0.15), _pa);
    along(path, Math.min(len, s + 0.15), _pb);
    return Math.atan2(_pb.x - _pa.x, _pb.z - _pa.z);
  }

  const S = { x: 0, y: 0, z: 0, yaw: 0, pose: out, walk: false, dist: 0, step: false, tool: true, load: false,
              flask: false, fishC: 0, at: 0, kind: 'work', swing: true };
  const _p = new THREE.Vector3();
  function place(sp) { S.x = sp.x; S.y = sp.y; S.z = sp.z; S.yaw = sp.yaw; }
  function walkTo(path, s, len, back) {
    along(path, s, _p);
    S.x = _p.x; S.y = _p.y; S.z = _p.z;
    S.yaw = heading(path, s, len) + (back ? Math.PI : 0);
    S.walk = true; S.dist = back ? len - s : s;
  }

  function evalAt(tc, t) {
    let i = 0;
    while (i < segs.length - 1 && segs[i + 1].t0 <= tc) i++;
    const g = segs[i], s = tc - g.t0, d = g.d;
    S.kind = g.kind; S.walk = false; S.step = false; S.tool = true; S.load = false; S.flask = false; S.fishC = 0;
    S.at = g.at ?? g.from ?? 0; S.swing = true;
    place(spots[S.at]);
    if (g.kind === 'work') {
      loopInto(A, s * rate);
      S.fishC = pose.tc;
      holdInto(B, LSIDE);
      mixPose(B, A, ramp(s, d, 0.5), out);
    } else if (g.kind === 'rest') {
      const u = ramp(s, d, 0.6);
      holdInto(B, LSIDE);
      if (g.what === 'stretch') { holdInto(A, LBACK); A.spine[0] = -13; A.neck[0] = -0.3; }
      else if (g.what === 'wipe') { holdInto(A, _p.copy(BROW).setX(BROW.x + 0.07 * Math.cos(s * 4.5))); A.neck[0] = -0.12; A.spine[0] = 8; }
      else if (g.what === 'drink') { holdInto(A, MOUTH); A.neck[0] = -0.42; S.flask = u > 0.2; }
      else if (g.what === 'basket') { holdInto(A, BASKET); A.crouch = 0.24; A.spine[0] = 30; A.spine[1] = 14; }
      else { holdInto(A, LSIDE); A.neck[1] = 0.85 * Math.sin(s / d * Math.PI * 2); A.neck[0] = -0.05; }
      mixPose(B, A, u, out);
    } else if (g.kind === 'glance') {
      const u = ramp(s, d, 0.7);
      const nb = neighbours[g.nb % neighbours.length];
      const rel = wrapA(Math.atan2(nb.x - S.x, nb.z - S.z) - S.yaw);
      const turn = THREE.MathUtils.clamp(rel * 0.65, -1.1, 1.1), head = THREE.MathUtils.clamp(rel - turn, -1, 1);
      S.yaw += turn * u;
      S.step = Math.abs(turn) > 0.25 && (s < 0.7 || s > d - 0.7);
      holdInto(B, LSIDE);
      if (g.wave) {
        const w = ramp(s - 0.6, d - 1.2, 0.4);
        holdInto(A, _p.copy(WAVE).add(V(0.06 * Math.sin(s * 9), 0.03 * Math.sin(s * 18), 0)));
        mixPose(B, A, w, out);
      } else mixPose(B, B, 0, out);
      out.neck[1] += head * u;
      out.neck[0] -= 0.08 * u;
    } else if (g.kind === 'trip') {
      const len = pathLen(pile.path), wt = len / WALK_V, path = pile.path;
      const h0 = heading(path, 0, len), h1 = heading(path, len, len);
      let ss = s;
      const ph = [0.8, 0.8, 0.5, wt, 0.9, 0.7, wt, 0.5, 0.8];
      let p = 0;
      while (p < ph.length - 1 && ss > ph[p]) { ss -= ph[p]; p++; }
      const u = Math.min(1, ss / ph[p]);
      S.swing = false;
      if (p === 0) {                                // lay the tool down
        holdInto(B, LSIDE); bendInto(A); mixPose(B, A, smooth(u / 0.6), out); S.tool = u < 0.6;
      } else if (p === 1) {                         // lift the load
        S.tool = false; S.load = true; bendInto(B); carryInto(A); mixPose(B, A, smooth(u), out);
      } else if (p === 2) {                         // turn towards the pile
        S.tool = false; S.load = true; carryInto(out); S.yaw = lerpA(home.yaw, h0, smooth(u)); S.step = true;
      } else if (p === 3) {                         // walk there
        S.tool = false; S.load = true; carryInto(out); walkTo(path, u * len, len, false);
      } else if (p === 4) {                         // set it down
        S.tool = false; S.load = u < 0.5; walkTo(path, len, len, false); S.walk = false;
        if (u < 0.5) { carryInto(B); bendInto(A); mixPose(B, A, smooth(u / 0.5), out); }
        else { bendInto(B); freeInto(A, RSIDE, LSIDE); mixPose(B, A, smooth((u - 0.5) / 0.5), out); }
      } else if (p === 5) {                         // turn round
        S.tool = false; freeInto(out, RSIDE, LSIDE); walkTo(path, len, len, false); S.walk = false;
        S.yaw = lerpA(h1, h1 + Math.PI, smooth(u)); S.step = true;
      } else if (p === 6) {                         // walk back
        S.tool = false; freeInto(out, RSIDE, LSIDE); walkTo(path, len - u * len, len, true); S.swing = true;
      } else if (p === 7) {                         // face the work again
        S.tool = false; freeInto(out, RSIDE, LSIDE); S.yaw = lerpA(h0 + Math.PI, home.yaw, smooth(u)); S.step = true;
      } else {                                      // pick the tool up
        freeInto(B, RSIDE, LSIDE); bendInto(A); holdInto(Cp, LSIDE);
        if (u < 0.5) { mixPose(B, A, smooth(u / 0.5), out); S.tool = false; }
        else { mixPose(A, Cp, smooth((u - 0.5) / 0.5), out); }
      }
    } else if (g.kind === 'shift') {                // a few steps along the row / the bank
      const fwd = g.from === 0, path = alt.path, len = pathLen(path), wt = len / WALK_V;
      const a0 = spots[g.from].yaw, a1 = spots[g.to].yaw;
      const hs = heading(path, fwd ? 0 : len, len) + (fwd ? 0 : Math.PI), he = heading(path, fwd ? len : 0, len) + (fwd ? 0 : Math.PI);
      holdInto(out, LSIDE);
      if (s < 0.5) { S.yaw = lerpA(a0, hs, smooth(s / 0.5)); S.step = true; }
      else if (s < 0.5 + wt) { const v = (s - 0.5) / wt * len; walkTo(path, fwd ? v : len - v, len, !fwd); S.dist = v; }
      else { place(spots[g.to]); S.yaw = lerpA(he, a1, smooth((s - 0.5 - wt) / 0.5)); S.step = true; }
    }
  }

  // fishing: a line from the rod tip to a float on the water
  let line = null, bob = null;
  if (job === 'fish') {
    line = new THREE.Line(new THREE.BufferGeometry().setFromPoints(Array.from({ length: 12 }, () => new THREE.Vector3())),
                          new THREE.LineBasicMaterial({ color: 0xb8c0c8, transparent: true, opacity: 0.55 }));
    line.frustumCulled = false;
    fig.add(line);
    bob = mesh(new THREE.SphereGeometry(0.075, 10, 8), M.float);
    fig.add(bob);
  }
  const tip = new THREE.Vector3(), fpos = new THREE.Vector3(), mid = new THREE.Vector3(), zdir = new THREE.Vector3();
  const Rt = new THREE.Vector3(), Lt = new THREE.Vector3();

  function update(t) {
    const tc = (((t + off) % total) + total) % total;
    evalAt(tc, t);
    const P = out;
    fig.position.set(S.x, S.y, S.z);
    fig.rotation.y = S.yaw;
    // the gait: planted feet slide back under a walking body, the swinging foot lifts and reaches
    const c = S.walk ? S.dist / (2 * STRIDE) : t * 1.6;
    let bobY = 0;
    for (const [lg, ph] of [[LL, 0], [LR, 0.5]]) {
      foot.copy(lg.foot);
      if (S.walk || S.step) {
        const cc = (((c + ph) % 1) + 1) % 1;
        const sl = S.walk ? STRIDE : 0;
        if (cc < 0.5) foot.z += sl / 2 - sl * (cc / 0.5);
        else {
          const w = (cc - 0.5) / 0.5;
          foot.z += -sl / 2 + sl * smooth(w);
          foot.y += (S.walk ? 0.11 : 0.06) * Math.sin(w * Math.PI);
        }
        foot.x = lg.foot.x * 0.9;
      }
      foot.sub(body.position);
      ik(lg.hp, lg.kn, THIGH, SHIN, foot, legPole);
    }
    if (S.walk) bobY = -0.025 * (1 - Math.cos(c * Math.PI * 4)) / 2;
    body.position.y = HIP_Y - P.crouch + 0.006 * Math.sin(t * 2.1 + off) + bobY;   // breathing
    waist.rotation.set(P.spine[0] * D2R, (P.spine[1] + (S.walk ? 4 * Math.sin(c * Math.PI * 2) : 0)) * D2R, P.spine[2] * D2R, 'YXZ');
    neck.rotation.set(-P.spine[0] * 0.45 * D2R + 0.12 + P.neck[0], -P.spine[1] * 0.3 * D2R + P.neck[1], 0);
    // the hands: on the tool's grips, or free (swinging as he walks)
    tl.quaternion.copy(P.tq);
    zdir.set(0, 0, 1).applyQuaternion(P.tq);
    tl.position.copy(P.tp);
    const swing = S.walk && S.swing ? 0.13 * Math.sin(c * Math.PI * 2) : 0;
    Lt.copy(P.L); Lt.z += swing;
    Rt.copy(P.R); Rt.z -= swing * (P.lOn > 0.5 ? 0 : 0.6);
    if (P.lOn < 0.5 && P.rOn > 0.5) {             // one-handed: the tool hangs from the right hand
      tl.position.copy(Rt).addScaledVector(zdir, -P.rd);
    }
    grip.copy(tl.position).addScaledVector(zdir, P.rd);
    Rt.lerp(grip, P.rOn);
    grip.copy(tl.position).addScaledVector(zdir, P.ld);
    Lt.lerp(grip, P.lOn);
    ik(R.sh, R.el, UPPER, FORE, Rt, R.pole);
    ik(L.sh, L.el, UPPER, FORE, Lt, L.pole);
    tl.visible = S.tool;
    if (dropped) dropped.visible = !S.tool;
    if (load) load.visible = S.load;
    flask.visible = S.flask;
    if (clod) clod.visible = S.kind === 'work' && pose.tc > 0.55 && pose.tc < 1.62;   // a spadeful, tossed off
    if (line) {
      // the float: flies out on the cast, bobs, dips on the bite, comes in on the reel
      const sp = spots[S.at];
      fig.updateMatrixWorld(true);
      tip.copy(tl.userData.tip);
      tl.localToWorld(tip);
      fig.worldToLocal(tip);
      const c = S.fishC;
      const rest = new THREE.Vector3(0.15 * Math.sin(off), sp.waterY, sp.castTo);
      if (c < 0.95) fpos.copy(tip).setY(tip.y - 0.4);                          // dangling from the tip
      else if (c < 1.5) {                                                          // in flight
        const u = (c - 0.95) / 0.55;
        fpos.lerpVectors(tip, rest, u);
        fpos.y += Math.sin(u * Math.PI) * 0.5;
      } else if (c < 7.6) {
        fpos.copy(rest);
        fpos.y += 0.02 * Math.sin(t * 2.7 + off) - (c > 7.0 && c < 7.4 ? 0.06 : 0);
      } else if (c < 11.2) {                                                       // reeled in
        const u = (c - 7.6) / 3.6;
        fpos.lerpVectors(rest, new THREE.Vector3(0, sp.waterY, sp.castTo * 0.35), u);
        fpos.y += 0.015 * Math.sin(t * 5);
      } else {
        const u = (c - 11.2) / 0.8;
        fpos.lerpVectors(new THREE.Vector3(0, sp.waterY, sp.castTo * 0.35), tip.clone().setY(tip.y - 0.4), u);
      }
      bob.position.copy(fpos);
      const pa = line.geometry.attributes.position;
      const slack = fpos.y <= sp.waterY + 0.03 ? 0.25 : 0.05;
      for (let i = 0; i < pa.count; i++) {
        const u = i / (pa.count - 1);
        mid.lerpVectors(tip, fpos, u);
        mid.y -= Math.sin(u * Math.PI) * slack * (0.5 + 0.5 * u);
        pa.setXYZ(i, mid.x, mid.y, mid.z);
      }
      pa.needsUpdate = true;
    }
  }
  // the other workers on this tile (tile units), to glance at now and then
  function setNeighbours(list) {
    neighbours = list.map((n) => ({ x: n.x * k, z: n.z * k }));
    build();
  }
  update(0);
  const timetable = () => segs.map((g) => `${g.kind}${g.what ? ':' + g.what : ''}@${((g.t0 - off) % total + total) % total | 0}+${g.d.toFixed(1)}`).join(' ');
  return { root, update, setNeighbours, timetable };
}

// ---- where a worker stands -----------------------------------------------------------------
// For the corner a Bunker sits on, find a spot inside the tile near that corner where the job
// makes sense: beside a tree, at a field's edge facing the grain, at the foot of the rock, at a
// pit's lip, on the pond bank facing the water. Spots are in the tile's own frame.
const SKIP = /^(ripples|leaping_fish|shoal)$/;
const NOT_SOLID = new Set(['plants', 'puddle', 'mud_puddle', 'rut_water']);   // you can stand in grass or a puddle

export function tileCorners(r = 1) {                // tile frame (x, z): the hex's six corners
  return Array.from({ length: 6 }, (_, i) => {
    const a = THREE.MathUtils.degToRad(30 + 60 * i);
    return new THREE.Vector3(r * Math.cos(a), 0, -r * Math.sin(a));
  });
}

// Ground height under (x, z) in a tile's own frame, measured on the unplaced tile (null off it).
export function groundAt(tile, source, x, z) { return probeFor(tile, source).groundY(x, z); }
// Whether (x, z) in a tile's own frame is open dry ground: nothing taller than a tuft within r of
// it, and no water (a lake bed lies below the shore).
export function clearAt(tile, source, x, z, r = 0.05) {
  const P = probeFor(tile, source);
  for (let k = 0; k < 9; k++) {
    const a = k / 8 * 6.283, rr = k ? r : 0;
    const px = x + Math.cos(a) * rr, pz = z + Math.sin(a) * rr;
    const g = P.groundY(px, pz), f = P.first(px, pz);
    if (g === null || g < -0.008 || !f || f.point.y > g + 0.025) return false;
  }
  return true;
}

const probes = new Map();
function probeFor(tile, source) {
  if (probes.has(tile)) return probes.get(tile);
  source.updateMatrixWorld(true);
  const ground = [], all = [];
  const groundName = `${tile}_ground`;
  source.traverse((o) => {
    if (o.name === groundName) o.traverse((c) => { if (c.isMesh) ground.push(c); });
    if (o.isMesh && !SKIP.test(o.name) && !SKIP.test(o.parent?.name || '')) all.push(o);
  });
  for (const m of all) if (m.geometry.computeBoundsTree && !m.geometry.boundsTree) m.geometry.computeBoundsTree();
  const ray = new THREE.Raycaster(), from = new THREE.Vector3(), down = new THREE.Vector3(0, -1, 0);
  ray.firstHitOnly = true;
  const top = (list, x, z) => { ray.set(from.set(x, 3, z), down); return ray.intersectObjects(list, false)[0] || null; };
  const P = {
    groundY: (x, z) => { const h = top(ground, x, z); return h ? h.point.y : null; },
    first(x, z) {                                       // the first solid thing from above
      ray.set(from.set(x, 3, z), down);
      ray.firstHitOnly = false;
      const hits = ray.intersectObjects(all, false);
      ray.firstHitOnly = true;
      return hits.find((h) => !NOT_SOLID.has(h.object.material?.name)) || null;
    },
  };
  probes.set(tile, P);
  return P;
}

const spotCache = new Map();
export function workSpot(tile, source, corner, size = SIZE) {
  const key = tile + corner + '@' + size;
  const reach = size;                                // reach distances grow with the worker
  if (spotCache.has(key)) return spotCache.get(key);
  const job = JOBS[tile];
  if (!job) return null;
  const P = probeFor(tile, source);
  const name = (h) => (h ? (h.object.material?.name || '') : '');
  const objName = (h) => { let o = h?.object; while (o && o.parent && o.parent !== source) o = o.parent; return o?.name || ''; };
  const slope = job === 'fish' ? 0.02 : 0.012;      // a bank may lean a little more than a field
  const standable = (x, z) => {
    const g = P.groundY(x, z);
    if (g === null) return null;
    for (let k = 0; k < 7; k++) {
      const a = k / 6 * 6.283, r = k ? 0.016 * size : 0;
      const px = x + Math.cos(a) * r, pz = z + Math.sin(a) * r;
      const gy = P.groundY(px, pz), f = P.first(px, pz);
      if (gy === null || !f || Math.abs(gy - g) > slope || f.point.y > gy + 0.004) return null;
      if (job === 'scythe' && name(f) === 'wheat') return null;
    }
    return g;
  };
  // what lies in direction a at distance r from (x, z)
  const look = (x, z, a, r) => P.first(x + Math.cos(a) * r, z + Math.sin(a) * r);
  const cast = 0.09 + 0.04 * reach;                      // the float lands beyond the bank lip and the rod tip
  const tests = {
    // a woodcutter works in the open (under the crowns he'd be hidden from above), close to the
    // trees, bucking a felled log he lays in front of him; he faces the nearest trunk
    chop: (x, z, g) => {
      let tx = 0, tz = 0, td = 0.2;
      for (const t of trees) { const d = Math.hypot(t.x - x, t.z - z); if (d < td) { td = d; tx = t.x; tz = t.z; } }
      if (td >= 0.2) return null;
      const want = Math.atan2(tz - z, tx - x);
      let bestA = null, bestD = 9;
      for (let k = 0; k < 16; k++) {
        const a = k / 16 * 6.283;
        const ok = [0.02 * reach, 0.035 * reach].every((r) => { const f = look(x, z, a, r); const gy = P.groundY(x + Math.cos(a) * r, z + Math.sin(a) * r);
          return f && gy !== null && f.point.y < gy + 0.006 && Math.abs(gy - g) < 0.012; });
        const d = Math.abs(Math.atan2(Math.sin(a - want), Math.cos(a - want)));
        if (ok && d < bestD) { bestD = d; bestA = a; }
      }
      return bestA;
    },
    scythe: (x, z, g) => best(x, z, (a) => { const f = look(x, z, a, 0.035 * reach); return name(f) === 'wheat' ? 1 : 0; }),
    pick: (x, z, g) => best(x, z, (a) => {
      const f = look(x, z, a, 0.04 * reach);
      return f && ['crag', 'cut_stone'].includes(name(f)) && f.point.y > g + 0.02 * reach ? 1 : 0;
    }),
    dig: (x, z, g) => best(x, z, (a) => {
      const gy = P.groundY(x + Math.cos(a) * 0.045 * reach, z + Math.sin(a) * 0.045 * reach);
      return gy !== null && gy < g - 0.018 ? 1 : 0;
    }),
    fish: (x, z, g) => best(x, z, (a) => {
      const n = look(x, z, a, 0.055 * reach), f = look(x, z, a, cast + 0.02);
      return name(n) === 'pond_water' && name(f) === 'pond_water' ? 1 : 0;
    }),
  };
  // the facing that works, averaged over the neighbouring directions that also work
  function best(x, z, ok) {
    let sx = 0, sz = 0, n = 0;
    for (let k = 0; k < 16; k++) {
      const a = k / 16 * 6.283;
      if (ok(a)) { sx += Math.cos(a); sz += Math.sin(a); n++; }
    }
    if (!n || (sx === 0 && sz === 0)) return null;
    return Math.atan2(sz, sx);
  }
  const trees = [];
  source.traverse((o) => { if (/^(oak_|pine_)/.test(o.name)) trees.push(o.position); });
  const c = tileCorners()[corner];
  const anchor = c.clone().multiplyScalar(0.66);
  const cands = [];
  for (let dx = -0.3; dx <= 0.3001; dx += 0.02) for (let dz = -0.3; dz <= 0.3001; dz += 0.02) {
    const x = anchor.x + dx, z = anchor.z + dz;
    if (Math.hypot(x, z) > 0.84) continue;
    cands.push([x, z, Math.hypot(dx, dz)]);
  }
  cands.sort((a, b) => a[2] - b[2]);
  const fishInfo = (o, x, z, g, a) => {
    const w = P.first(x + Math.cos(a) * cast, z + Math.sin(a) * cast);
    o.waterY = ((w ? w.point.y : g - 0.03) - g) / SCALE;
    o.castTo = cast / SCALE;
  };
  let spot = null, faceA = 0;
  for (const [x, z] of cands) {
    const g = standable(x, z);
    if (g === null) continue;
    const a = tests[job](x, z, g);
    if (a === null) continue;
    spot = { x, y: g, z, yaw: Math.atan2(Math.cos(a), Math.sin(a)) };
    faceA = a;
    if (job === 'fish') fishInfo(spot, x, z, g, a);
    break;
  }
  if (!spot) {                                       // nowhere fitting: stand near the corner and work anyway
    for (const [x, z] of cands) {
      const g = standable(x, z);
      if (g !== null) { spot = { x, y: g, z, yaw: Math.atan2(-x, -z), fallback: true }; break; }
    }
  }
  if (spot && !spot.fallback) plan(spot);
  spotCache.set(key, spot);
  return spot;

  // ---- room to move: each worker keeps to the sixth of the tile round its own corner (so two
  // workers on a tile never cross), with a pile a few steps off and, for the reaper and the
  // fisher, a second spot along the row / bank; every route is walked by raycast first
  function plan(spot) {
    const inHex = (x, z, m) => {
      for (let i = 0; i < 6; i++) { const a = i * Math.PI / 3; if (x * Math.cos(a) + z * Math.sin(a) > 0.866 - m) return false; }
      return true;
    };
    const inSector = (x, z) => {
      const r = Math.hypot(x, z);
      return r > 0.25 && (x * c.x + z * c.z) / r > Math.cos(0.47) && inHex(x, z, 0.06);
    };
    const half = 0.006 * size;                         // half a worker's width
    function corridor(ax, az, bx, bz) {
      const L = Math.hypot(bx - ax, bz - az);
      if (L < 1e-6) return null;
      const n = Math.max(2, Math.ceil(L / 0.008)), px = -(bz - az) / L, pz = (bx - ax) / L;
      const pts = [];
      let prev = P.groundY(ax, az);
      if (prev === null) return null;
      for (let i = 0; i <= n; i++) {
        const u = i / n, x = ax + (bx - ax) * u, z = az + (bz - az) * u;
        const gy = P.groundY(x, z);
        if (gy === null || Math.abs(gy - prev) > 0.01) return null;
        if (i > 0) for (const o of [0, -half, half]) {
          const qx = x + px * o, qz = z + pz * o, g2 = P.groundY(qx, qz), f = P.first(qx, qz);
          if (g2 === null || !f || f.point.y > g2 + 0.004 || name(f) === 'wheat') return null;
        }
        prev = gy;
        pts.push([x, gy, z]);
      }
      return pts;
    }
    function route(ax, az, bx, bz) {
      const p = corridor(ax, az, bx, bz);
      if (p) return p;
      const L = Math.hypot(bx - ax, bz - az), px = -(bz - az) / L, pz = (bx - ax) / L;
      for (const o of [0.03, -0.03, 0.06, -0.06]) {
        const vx = (ax + bx) / 2 + px * o, vz = (az + bz) / 2 + pz * o;
        if (!inHex(vx, vz, 0.05)) continue;
        const p1 = corridor(ax, az, vx, vz), p2 = p1 && corridor(vx, vz, bx, bz);
        if (p1 && p2) return p1.concat(p2.slice(1));
      }
      return null;
    }
    const ring = (radii, minOff, want) => {
      const out = [];
      for (let i = 0; i < 24; i++) {
        const b = i / 24 * 2 * Math.PI, off = Math.abs(wrap(b - faceA));
        if (off < minOff) continue;
        for (const r of radii) out.push({ b, r, score: Math.abs(r - want) * 4 + (minOff ? Math.abs(off - 2.1) * 0.3 : 0) });
      }
      return out.sort((p, q) => p.score - q.score);
    };
    const wrap = (a) => Math.atan2(Math.sin(a), Math.cos(a));
    const { x, z } = spot;
    if (job !== 'fish') {                              // the pile: off to the side or behind, never in the work
      for (const cd of ring([0.1, 0.12, 0.14, 0.16, 0.18], 1.4, 0.13)) {
        const ux = Math.cos(cd.b), uz = Math.sin(cd.b);
        const sx = x + ux * cd.r, sz = z + uz * cd.r, px = x + ux * (cd.r + 0.014 * size), pz = z + uz * (cd.r + 0.014 * size);
        if (!inSector(sx, sz) || !inSector(px, pz)) continue;
        if (standable(sx, sz) === null) continue;
        const gp = standable(px, pz);
        if (gp === null) continue;
        const path = route(x, z, sx, sz);
        if (!path) continue;
        spot.pile = { x: px, y: gp, z: pz, yaw: Math.atan2(ux, uz), path };
        break;
      }
    }
    if (job === 'scythe' || job === 'fish') {         // a second place to work from
      for (const cd of ring([0.07, 0.09, 0.11, 0.13], 0, 0.1)) {
        const ax = x + Math.cos(cd.b) * cd.r, az = z + Math.sin(cd.b) * cd.r;
        if (!inSector(ax, az)) continue;
        const g = standable(ax, az);
        if (g === null) continue;
        const a = tests[job](ax, az, g);
        if (a === null) continue;
        const path = route(x, z, ax, az);
        if (!path) continue;
        spot.alt = { x: ax, y: g, z: az, yaw: Math.atan2(Math.cos(a), Math.sin(a)), path };
        if (job === 'fish') fishInfo(spot.alt, ax, az, g, a);
        break;
      }
    }
  }
}
