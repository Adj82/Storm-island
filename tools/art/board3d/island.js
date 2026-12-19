// Keeping the full island smooth. The board looks the same; it is just drawn in fewer, bigger
// pieces:
//
//  - prepareType: each tile's still parts are merged, one piece per material (where there were
//    hundreds of small objects), and drawn for every copy of that tile at once (instancing).
//    Parts that move or flicker on their own stay separate in each copy.
//  - Statics: the merged pieces of one tile type, drawn only for copies near the view; parts
//    smaller than a pixel or so are left out, and on the full island tiny parts cast no shadow.
//  - lightBudget: a few real lantern lights, given to the lanterns nearest the middle of the
//    view; every other lantern shows a soft pool of light on the ground instead. They hand over
//    with a short fade, and the number of lights never changes (no shader rebuilds).
//  - makeIsland: a mixed island laid out by the game's own rules.
//  - QUALITY / autoQuality: High, Balanced, Low, picked automatically to hold 30 fps, or by hand.
import * as THREE from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';
import { addSwayY } from './anim.js';

// Things anim.js moves, swaps or flickers copy by copy: they stay as they are in every copy.
const KEEP = new Set(['windmill_sails', 'rowboat', 'lantern', 'lantern_cap', 'lantern_light', 'ripples', 'leaping_fish', 'shoal']);
const GLOWS = new Set(['lantern_glow', 'mine_glow', 'furnace_glow', 'ember_glow']);
const SMALL = 0.02;                      // parts smaller than this (radius, tile units) count as tiny

function keepsOwn(o) {
  if (Array.isArray(o.material) || GLOWS.has(o.material?.name)) return true;
  for (let p = o; p; p = p.parent) if (KEEP.has(p.name) || p.name.startsWith('cargo_') || p.visible === false) return true;
  return false;
}

function signature(g) {
  return Object.keys(g.attributes).sort().map((k) => {
    const a = g.attributes[k];
    return `${k}${a.itemSize}${a.normalized ? 'n' : ''}${a.array.constructor.name}`;
  }).join(',') + (g.index ? '|i' : '|n');
}

// The tile's still parts merged per material (in the tile's frame), and a template copy holding
// only what has to stay separate. [source] itself is left untouched (it is used for raycasts).
export function prepareType(source) {
  const template = source.clone(true);
  template.updateMatrixWorld(true);
  const parts = [];
  template.traverse((o) => { if (o.isMesh && !o.isInstancedMesh && !keepsOwn(o)) parts.push(o); });
  const groups = new Map();
  for (const m of parts) {
    const g = m.geometry.clone();
    addSwayY(g);                                                   // the height in its own object, for the wind
    g.applyMatrix4(m.matrixWorld);
    if (m.matrixWorld.determinant() < 0 && g.index) {              // mirrored: keep the faces facing out
      const ix = g.index.array;
      for (let i = 0; i < ix.length; i += 3) { const t = ix[i + 1]; ix[i + 1] = ix[i + 2]; ix[i + 2] = t; }
    }
    g.computeBoundingSphere();
    const small = g.boundingSphere.radius < SMALL;
    const key = `${m.material.uuid}|${signature(g)}|${m.castShadow}${m.receiveShadow}|${small}`;
    if (!groups.has(key)) groups.set(key, { mat: m.material, cast: m.castShadow, recv: m.receiveShadow, small, geos: [] });
    groups.get(key).geos.push(g);
  }
  // take the merged parts out of the template, and the groups they leave empty
  for (const m of parts) {
    let p = m.parent;
    m.removeFromParent();
    while (p && p !== template && p.isGroup && p.children.length === 0) { const up = p.parent; p.removeFromParent(); p = up; }
  }
  const buckets = [];
  for (const b of groups.values()) {
    const geo = b.geos.length === 1 ? b.geos[0] : mergeGeometries(b.geos, false);
    if (!geo) { console.warn('could not merge', b.mat.name); continue; }
    geo.computeBoundingSphere();
    buckets.push({ geo, mat: b.mat, cast: b.cast, recv: b.recv, small: b.small });
  }
  return { template, buckets, merged: parts.length };
}

// The merged parts of one tile type, instanced over its copies.
export class Statics {
  constructor(prep, copies) {
    this.copies = copies;
    this.group = new THREE.Group();
    this.meshes = prep.buckets.map((b) => {
      const im = new THREE.InstancedMesh(b.geo, b.mat, Math.max(1, copies.length));
      im.castShadow = b.cast; im.receiveShadow = b.recv;
      im.userData.small = b.small; im.userData.cast = b.cast;
      im.count = 0;
      this.group.add(im);
      return im;
    });
    this.sig = '';
  }
  // which copies to draw: near enough to the view to show or to throw a shadow into it; tiny
  // parts only where they would cover more than a pixel or so. fullIsland: tiny parts cast no shadow.
  update(frustum, camPos, pxPerUnit, fullIsland) {
    const near = [], detail = [];
    for (let i = 0; i < this.copies.length; i++) {
      const c = this.copies[i];
      if (!frustum.intersectsSphere(_s.set(c.position, 1.7))) continue;
      near.push(i);
      if (SMALL * pxPerUnit / Math.max(0.01, camPos.distanceTo(c.position)) > 1.2) detail.push(i);
    }
    const sig = near.join(',') + '/' + detail.join(',') + (fullIsland ? 'F' : '');
    if (sig === this.sig) return;
    this.sig = sig;
    for (const im of this.meshes) {
      const list = im.userData.small ? detail : near;
      list.forEach((ci, k) => { this.copies[ci].updateMatrix(); im.setMatrixAt(k, this.copies[ci].matrix); });
      im.count = list.length;
      im.instanceMatrix.needsUpdate = true;
      im.boundingSphere = null;                                    // re-measured over the copies drawn
      im.castShadow = im.userData.cast && !(fullIsland && im.userData.small);
    }
  }
}
const _s = new THREE.Sphere();

// ---- lantern lights ---------------------------------------------------------------------------
// A round pool of light: the way a lamp hanging a little above the ground lights it (bright
// under it, then a long soft tail), faded to nothing at the edge of the light's reach.
export function poolTexture() {
  const S = 256, data = new Uint16Array(S * S * 4), H = 0.22;
  for (let y = 0; y < S; y++) for (let x = 0; x < S; x++) {
    const r = Math.min(1, Math.hypot(x + 0.5 - S / 2, y + 0.5 - S / 2) / (S / 2));
    const a = (H * H / (r * r + H * H)) * Math.pow(1 - Math.pow(r, 4), 2);
    const i = (y * S + x) * 4;
    data[i] = data[i + 1] = data[i + 2] = THREE.DataUtils.toHalfFloat(1);
    data[i + 3] = THREE.DataUtils.toHalfFloat(a);
  }
  const t = new THREE.DataTexture(data, S, S, THREE.RGBAFormat, THREE.HalfFloatType);
  t.magFilter = t.minFilter = THREE.LinearFilter;
  t.needsUpdate = true;
  return t;
}

// lanterns: [{ light (the tile's own point light, kept hidden), drop (its height over the ground) }]
export function lightBudget(scene) {
  const slots = [];
  let lanterns = [], pools = null, on = false, want = 0;
  const poolMat = new THREE.MeshBasicMaterial({ map: poolTexture(), transparent: true, depthWrite: false,
    blending: THREE.AdditiveBlending, polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -2 });
  const poolGeo = new THREE.PlaneGeometry(1, 1).rotateX(-Math.PI / 2);
  const P = new THREE.Vector3(), M = new THREE.Matrix4(), Q = new THREE.Quaternion(), S = new THREE.Vector3(), C = new THREE.Color();
  const api = {
    POOL_R: 0.5, POOL_GAIN: 2,
    // on: the full island (the budget applies); n: how many real lights
    setup(list, fullIsland, n) {
      for (const L of lanterns) L.light.visible = true;
      lanterns = list.map((l) => ({ ...l, w: 0, slot: -1 }));
      on = fullIsland;
      if (pools) { pools.removeFromParent(); pools.dispose(); pools = null; }
      for (const s of slots) s.removeFromParent();
      slots.length = 0;
      if (!on) return;
      want = n;
      for (const L of lanterns) L.light.visible = false;
      for (let i = 0; i < n; i++) {
        const s = new THREE.PointLight(0xffffff, 0, 0.7, 2);
        s.userData.holder = null;
        scene.add(s);
        slots.push(s);
      }
      pools = new THREE.InstancedMesh(poolGeo, poolMat, Math.max(1, lanterns.length));
      pools.count = lanterns.length;
      pools.frustumCulled = false;
      pools.renderOrder = 1;
      pools.instanceColor = new THREE.InstancedBufferAttribute(new Float32Array(Math.max(1, lanterns.length) * 3), 3);
      scene.add(pools);
    },
    count: () => slots.length,
    list: () => lanterns,
    update(focus, dt) {
      if (!on) return;
      // rank by how near the middle of the view, holders a little favoured so they don't flicker over
      for (const L of lanterns) {
        // the world matrix the last frame drew with (no walk up the parents for every lantern)
        (L.pos ??= new THREE.Vector3()).setFromMatrixPosition(L.light.matrixWorld);
        L.score = L.pos.distanceToSquared(focus) * (L.slot >= 0 ? 0.8 : 1);
      }
      const ranked = lanterns.slice().sort((a, b) => a.score - b.score);
      const desired = new Set(ranked.slice(0, want));
      const step = dt / 0.35;
      for (let i = 0; i < slots.length; i++) {
        const s = slots[i];
        let L = s.userData.holder;
        if (L && !desired.has(L)) { L.w -= step; if (L.w <= 0) { L.w = 0; L.slot = -1; s.userData.holder = L = null; } }
        else if (L) L.w = Math.min(1, L.w + step);
        if (!L) {
          L = ranked.find((x) => desired.has(x) && x.slot < 0);
          if (L) { L.slot = i; L.w = 0; s.userData.holder = L; }
        }
        if (L) {
          s.position.copy(L.pos); s.color.copy(L.light.color);
          s.intensity = L.light.intensity * L.w; s.distance = L.light.distance; s.decay = L.light.decay;
        } else s.intensity = 0;
      }
      lanterns.forEach((L, i) => {
        // a little over the ground, so its bumps don't hide the pool (and still under any roof)
        P.set(L.pos.x, L.pos.y - L.drop + Math.max(0.012, Math.min(L.drop - 0.012, 0.07)), L.pos.z);
        M.compose(P, Q, S.setScalar(2 * api.POOL_R));
        pools.setMatrixAt(i, M);
        // warmer than the lamp itself: lamplight reads orange where it falls on earth and timber
        C.copy(L.light.color).multiply(L.light.color).multiplyScalar(L.light.intensity * api.POOL_GAIN * (1 - L.w));
        pools.setColorAt(i, C);
      });
      pools.instanceMatrix.needsUpdate = true;
      pools.instanceColor.needsUpdate = true;
    },
  };
  return api;
}

// How high each of a tile's lights hangs over the ground below it (measured on the unplaced tile).
export function lightDrops(source) {
  source.updateMatrixWorld(true);
  const ground = [];
  source.traverse((o) => { if (o.isMesh && !GLOWS.has(o.material?.name) && !/lantern|light/.test(o.name)) ground.push(o); });
  const ray = new THREE.Raycaster(), p = new THREE.Vector3(), down = new THREE.Vector3(0, -1, 0);
  const out = new Map();
  source.traverse((o) => {
    if (!o.isPointLight) return;
    o.getWorldPosition(p);
    ray.set(p, down);
    const hit = ray.intersectObjects(ground, false)[0];
    out.set(o.name, hit ? Math.min(0.3, p.y - hit.point.y) : 0.06);
  });
  return out;
}

// ---- a mixed island by the game's rules (lib/isles/rules.dart, game.dart _makeIsland) ----------
export const TERRAINS = { forest: 4, fields: 4, fishing: 4, clay: 3, quarry: 3, desert: 1 };
const NUMBERS = [2, 3, 3, 4, 4, 5, 5, 6, 6, 8, 8, 9, 9, 10, 10, 11, 11, 12];
const NEIGH = [[1, 0], [-1, 0], [0, 1], [0, -1], [1, -1], [-1, 1]];

export function makeIsland(seed) {
  let s = seed >>> 0 || 1;
  const rnd = () => { s = (s + 0x6D2B79F5) >>> 0; let t = s; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
  const shuffle = (a) => { for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(rnd() * (i + 1)); [a[i], a[j]] = [a[j], a[i]]; } return a; };
  const spots = [];
  for (let q = -2; q <= 2; q++) for (let r = -2; r <= 2; r++) if (Math.abs(q + r) <= 2) spots.push([q, r]);
  const types = shuffle(Object.entries(TERRAINS).flatMap(([t, n]) => Array(n).fill(t)));
  const tiles = spots.map(([q, r], i) => ({ q, r, type: types[i], rot: Math.floor(rnd() * 6), num: null }));
  const land = tiles.filter((t) => t.type !== 'desert');
  const at = new Map(tiles.map((t) => [t.q + ',' + t.r, t]));
  const hot = (n) => n === 6 || n === 8;
  for (let tries = 0; tries < 500; tries++) {
    const nums = shuffle(NUMBERS.slice());
    land.forEach((t, i) => { t.num = nums[i]; });
    const clash = land.some((t) => hot(t.num) && NEIGH.some(([dq, dr]) => { const n = at.get((t.q + dq) + ',' + (t.r + dr)); return n && hot(n.num); }));
    if (!clash) break;
  }
  return tiles;
}

// ---- quality --------------------------------------------------------------------------------
// Only the full island uses these; one tile on its own always gets everything.
// The picture's sharpness: the screen's own pixel ratio, up to dpr, and within a budget of px
// pixels in all (the graphics chip's work grows with every pixel: a laptop's screen at 150%
// was drawn at 2.3 million pixels, now 1.6), never below one pixel per page pixel. The
// antialiasing that goes with each level is in post.js (LEVELS).
export const QUALITY = {
  high: { name: 'High', lights: 8, shadowEvery: 2, shadowSize: 2048, dpr: 2, px: 1.6e6 },
  balanced: { name: 'Balanced', lights: 5, shadowEvery: 3, shadowSize: 2048, dpr: 2, px: 1.2e6 },
  low: { name: 'Low', lights: 3, shadowEvery: 4, shadowSize: 1024, dpr: 1.25, px: 1e6 },
};
const ORDER = ['high', 'balanced', 'low'];

// Watches whether the full island keeps up with the rate it is drawn at (30 a second, 20 when
// idle: viewer.html's pacing) and steps down a level when it can't: a chip that can't keep up is
// working flat out, the hottest it gets. It never steps back up by itself: at a capped rate a
// chip with time to spare looks just like one only just keeping up.
export function autoQuality(onChange) {
  let level = 'high', samples = [], hold = 0;
  return {
    get level() { return level; },
    reset(to = 'high') { level = to; samples = []; hold = 3; },
    // once a second, with how much of that second's wanted frames were drawn (1 = all)
    sample(kept) {
      if (hold > 0) { hold--; return; }                   // settling after a change or a new layout
      samples.push(kept);
      if (samples.length > 3) samples.shift();
      const i = ORDER.indexOf(level);
      if (samples.length === 3 && samples.reduce((a, b) => a + b) / 3 < 0.9 && i < ORDER.length - 1) {
        level = ORDER[i + 1]; samples = []; hold = 3; onChange(level);
      }
    },
  };
}
