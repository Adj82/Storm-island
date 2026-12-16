// The players' pieces on the board: Passages along the tile edges, Inns, Home Inns and Guildhalls
// on the corners, a shaft head where Passages meet at an empty corner, and the Totem.
// Modelled in Blender (pieces.py, exported by export_pieces.py to ../out/board3d/pieces.glb).
//
// Every piece type is drawn as one InstancedMesh per material, the owner's colour per instance
// on the 'player' material (roof ridges and edges, banners, rim stones). Life, all cheap:
// chimney smoke bent by the shared wind, windows and lanterns flickering (each building on its
// own beat), now and then a lamp carried through a Passage (its glow moves from one doorway, past
// the vents, to the other), the Guildhall's weathervane turning into the gusts and its banners
// swaying, the Totem's torn sailcloth flapping and its carvings pulsing a cold teal.
import * as THREE from 'three';
import { wind, WIND_GLSL, gustCPU, sprites, rnd } from './anim.js';
import { haloSources } from './halos.js';

export const KINDS = ['passage', 'junction', 'inn', 'home_inn', 'guildhall', 'totem'];
const MOVES = { guildhall_vane: 'vane', guildhall_banners: 'hang', totem_cloth: 'hang' };
const BUILDINGS = new Set(['inn', 'home_inn', 'guildhall']);
// The owner's colour sits in the night a little dimmer than the villagers' bright clothes,
// like the concept's deep crimson.
const OWNER_DIM = 0.72;
// How much bigger than modelled each piece is drawn ([x along, y up, z across] for the Passage,
// whose length is fixed by the edge). Modelled at true size beside the tiles' cottages, the
// buildings read as dolls' houses next to the workers (drawn at twice true size) and the tiles' sheds.
export const PIECE_SCALE = { passage: [1, 1.25, 1.25], junction: 1.3, inn: 1.5, home_inn: 1.5, guildhall: 1.5, totem: 1.5 };
// Piece windows are small: their halos are smaller and softer than the tiles' cottage windows.
const HALO = { size: 0.6, gain: 0.8 };

const baseName = (n) => n.replace(/_\d+$/, '');
// Only the big parts throw shadows (the small iron, rope, gilt and bone bits would cost a draw each for a pixel).
const CASTS = new Set(['piece_stone', 'piece_blocks', 'shingles', 'piece_timber', 'planks', 'piece_turf', 'player', 'driftwood', 'wet_rock', 'sailcloth']);
const uT = { value: 0 };

// ---- shader patches ------------------------------------------------------------------------------
// A per-instance beat: the instance's own position, hashed.
const PHASE = /* glsl */`
  float ph = 0.0;
  #ifdef USE_INSTANCING
    ph = dot(instanceMatrix[3].xz, vec2(12.9898, 78.233));
  #endif`;
const GLOWS = {
  // a flame in a small iron lantern
  lantern_glow: `vGlow = 1.0 + 0.10 * sin(uT * 9.3 + ph) + 0.06 * sin(uT * 23.1 + ph * 1.7);`,
  // candles and a hearth behind the glass: a slow, shallow waver
  window_glow: `vGlow = 0.95 + 0.06 * sin(uT * 2.1 + ph) * sin(uT * 5.3 + ph * 0.7);`,
  // the Passage's dim inside, and a lamp carried through it every so often (one way, then back)
  passage_glow: `{
    float c = uT / 15.0 + fract(ph * 0.1);
    float u = fract(c);
    float dir = mod(floor(c), 2.0) < 1.0 ? 1.0 : -1.0;
    float lx = dir * mix(-0.34, 0.34, clamp(u / 0.5, 0.0, 1.0));
    float on = smoothstep(0.0, 0.04, u) * smoothstep(0.5, 0.46, u);
    float d = (position.x - lx) / 0.06;
    vGlow = 1.0 + 45.0 * on * exp(-d * d);
  }`,
};
function glowPatch(mat, name) {
  mat.onBeforeCompile = (sh) => {
    sh.uniforms.uT = uT;
    sh.vertexShader = sh.vertexShader
      .replace('#include <common>', '#include <common>\nuniform float uT;\nvarying float vGlow;')
      .replace('#include <begin_vertex>', `#include <begin_vertex>\n${PHASE}\n${GLOWS[name]}`);
    sh.fragmentShader = sh.fragmentShader
      .replace('#include <common>', '#include <common>\nvarying float vGlow;')
      .replace('#include <emissivemap_fragment>', '#include <emissivemap_fragment>\ntotalEmissiveRadiance *= vGlow;');
  };
  mat.customProgramCacheKey = () => 'piece-glow-' + name;
}
// Cloth hanging from its top edge (banners, the Totem's sailcloth): blown downwind with the
// gusts, more the further down, with a quick flap across the wind.
// box: the whole hanging object's extent (all its materials), in its own space.
function hangPatch(mat, box, amp) {
  const top = box.max.y, len = Math.max(1e-3, box.max.y - box.min.y);
  mat.onBeforeCompile = (sh) => {
    Object.assign(sh.uniforms, { uWindTime: wind.time, uWindDir: wind.dir,
      uHang: { value: new THREE.Vector3(top, len, amp) } });
    sh.vertexShader = sh.vertexShader
      .replace('#include <common>', `#include <common>\n${WIND_GLSL}\nuniform vec3 uHang;`)
      .replace('#include <begin_vertex>', `#include <begin_vertex>
      {
        vec3 wl = vec3(uWindDir.x, 0.0, uWindDir.y), org = vec3(0.0);
        #ifdef USE_INSTANCING
          wl = normalize(transpose(mat3(instanceMatrix)) * wl);   // the wind in the piece's own frame
          org = instanceMatrix[3].xyz;
        #endif
        float g = gustAt(org.xz);
        float h = clamp((uHang.x - position.y) / uHang.y, 0.0, 1.0);
        float ph = dot(org.xz, vec2(12.9898, 78.233));
        float flap = sin(uWindTime * 8.0 + h * 5.0 + ph) * (0.25 + 0.75 * g);
        vec3 side = vec3(-wl.z, 0.0, wl.x);
        transformed += wl * (0.25 + 0.75 * g) * uHang.z * pow(h, 1.4) + side * flap * uHang.z * 0.3 * h;
        transformed.y += uHang.z * 0.3 * g * h * h;
      }`);
  };
  mat.customProgramCacheKey = () => 'piece-hang';
}

// ---- the kit: every piece type's parts, from pieces.glb -----------------------------------------
export async function loadPieceKit(loader, url) {
  const gltf = await loader.loadAsync(url);
  const kit = { kinds: {}, halos: {}, totemMats: [] };
  gltf.scene.updateMatrixWorld(true);
  for (const root of gltf.scene.children) {
    const kind = baseName(root.name);
    if (!KINDS.includes(kind)) continue;
    const inv = root.matrixWorld.clone().invert();
    const parts = [], smoke = [];
    const hangBox = new Map();
    root.traverse((o) => {
      let move = null, mover = null;
      for (let p = o; p && p !== root; p = p.parent) if (!move && MOVES[baseName(p.name)]) { move = MOVES[baseName(p.name)]; mover = p; }
      if (baseName(o.name).endsWith('_smoke')) smoke.push(new THREE.Vector3().setFromMatrixPosition(o.matrixWorld).applyMatrix4(inv));
      if (!o.isMesh) return;
      const name = o.material.name;
      const mat = o.material.clone();
      const cast = CASTS.has(name);
      if (name === 'player') mat.color.set(0xffffff);              // the owner's colour comes per instance
      if (name === 'lantern_glow') mat.emissiveIntensity = 3.0;
      if (name === 'window_glow') mat.emissiveIntensity = 2.0;
      if (name === 'totem_glow') { mat.emissiveIntensity = 2.2; kit.totemMats.push(mat); }
      if (name === 'puddle') mat.envMapIntensity = 2.5;
      if (move === 'hang') {
        if (!hangBox.has(mover)) {
          const b = new THREE.Box3();
          mover.traverse((c) => { if (c.isMesh) { c.geometry.computeBoundingBox(); b.union(c.geometry.boundingBox); } });
          hangBox.set(mover, b);
        }
        hangPatch(mat, hangBox.get(mover), kind === 'totem' ? 0.012 : 0.008);
      }
      else if (GLOWS[name]) glowPatch(mat, name);
      parts.push({ geo: o.geometry, mat, rel: inv.clone().multiply(o.matrixWorld), move, owner: name === 'player', cast });
    });
    kit.kinds[kind] = { parts, smoke };
    kit.halos['piece:' + kind] = haloSources(root);
  }
  return kit;
}

// ---- the pieces on the board ---------------------------------------------------------------------
// list: [{ kind, player, at: Vector3 (world, on the ground), rot (about y) }]
export function makePieces(scene, kit, playerHexes) {
  const group = new THREE.Group();
  group.name = 'pieces';
  scene.add(group);
  let meshes = [], vanes = [], smoke = null, chimneys = [], list = [], anchors = [], flashAt = -10;
  const owner = playerHexes.map((h) => new THREE.Color(h).multiplyScalar(OWNER_DIM));
  const m4 = new THREE.Matrix4(), q = new THREE.Quaternion(), one = new THREE.Vector3(1, 1, 1), Y = new THREE.Vector3(0, 1, 0);
  const rotY = new THREE.Matrix4();
  const SMOKE_N = 26, SMOKE_LIFE = 7.0;

  function clear() {
    for (const m of meshes) { group.remove(m); m.dispose(); }
    if (smoke) { group.remove(smoke.pts); smoke.pts.geometry.dispose(); smoke.pts.material.dispose(); smoke = null; }
    meshes = []; vanes = []; chimneys = []; anchors = [];
  }

  const api = {
    group,
    set(next) {
      clear();
      list = next;
      const byKind = new Map();
      list.forEach((it, i) => {
        const sc = PIECE_SCALE[it.kind] ?? 1;
        it.matrix = new THREE.Matrix4().compose(it.at, q.setFromAxisAngle(Y, it.rot || 0), Array.isArray(sc) ? new THREE.Vector3(...sc) : one.clone().setScalar(sc));
        if (!byKind.has(it.kind)) byKind.set(it.kind, []);
        byKind.get(it.kind).push(i);
        const a = new THREE.Object3D();                       // where the piece's halos are
        a.matrixWorld.copy(it.matrix);
        a.matrixAutoUpdate = false;
        anchors.push({ obj: a, type: 'piece:' + it.kind,
          halo: it.kind === 'totem' ? { ...HALO, size: 0.7, glow: () => api.totemGlow / 2.2 } : HALO });
      });
      for (const [kind, idx] of byKind) {
        const k = kit.kinds[kind];
        if (!k) continue;
        for (const part of k.parts) {
          const im = new THREE.InstancedMesh(part.geo, part.mat, idx.length);
          idx.forEach((li, i) => {
            im.setMatrixAt(i, m4.multiplyMatrices(list[li].matrix, part.rel));
            if (part.owner) im.setColorAt(i, owner[list[li].player] || owner[0]);
          });
          im.castShadow = part.cast;
          im.receiveShadow = true;
          im.userData.items = idx;
          if (part.move === 'vane') { vanes.push({ im, idx, part }); im.frustumCulled = false; }
          else im.computeBoundingSphere();
          group.add(im);
          meshes.push(im);
        }
        for (const s of k.smoke) for (const li of idx) chimneys.push({ top: s.clone().applyMatrix4(list[li].matrix), p: rnd(li, 3) * 40 });
      }
      if (chimneys.length) {                                    // all the chimneys' smoke in one draw
        smoke = sprites(SMOKE_N * chimneys.length, { color: [0.075, 0.08, 0.095], soft: 1.0 });
        group.add(smoke.pts);
      }
      api.update(uT.value);
    },
    // the halos' view of the pieces: build them with halos.build(tileCopies.concat(api.haloCopies()), ...)
    haloCopies: () => anchors,
    haloSources: kit.halos,
    totemGlow: 2.2,
    flashTotem() { flashAt = uT.value; },
    // which piece a ray hits: its index in the list, or -1
    pick(raycaster) {
      const hit = raycaster.intersectObjects(meshes, false)[0];
      return hit ? hit.object.userData.items[hit.instanceId] : -1;
    },
    update(t) {
      uT.value = t;
      // the Totem's cold pulse, and a flash when it has just moved
      const flash = Math.max(0, 1 - (t - flashAt) / 0.9);
      api.totemGlow = 2.2 * (0.72 + 0.28 * Math.sin(t * 1.15)) + 9 * flash * flash;
      for (const m of kit.totemMats) m.emissiveIntensity = api.totemGlow;
      // the weathervanes point into the wind, swinging about as the gusts come and go
      const d = wind.dir.value;
      for (const { im, idx, part } of vanes) {
        idx.forEach((li, i) => {
          const it = list[li];
          const g = gustCPU(it.at.x, it.at.z, t);
          const a = Math.atan2(d.y, -d.x) - (it.rot || 0)
            + 0.45 * Math.sin(t * 0.37 + li) * Math.sin(t * 0.61 + li * 2.3) * (1 - g) + 0.07 * Math.sin(t * 9 + li) * g;
          im.setMatrixAt(i, m4.multiplyMatrices(it.matrix, part.rel).multiply(rotY.makeRotationY(a)));
        });
        im.instanceMatrix.needsUpdate = true;
      }
      // smoke from the chimneys, bent over by the wind
      chimneys.forEach(({ top, p }, c) => {
        const g = gustCPU(top.x, top.z, t), sp = smoke, o = c * SMOKE_N;
        for (let j = 0; j < SMOKE_N; j++) {
          const i = o + j;
          const age = (((t + p) / SMOKE_LIFE + j / SMOKE_N) % 1 + 1) % 1;
          const born = t - age * SMOKE_LIFE;
          const push = (0.05 + 0.14 * g) * Math.pow(age, 1.3);
          const curl = 0.01 * age * Math.sin(born * 3.1 + age * 5);
          sp.pos[i * 3] = top.x + d.x * push - d.y * curl + (rnd(i, 1) - 0.5) * 0.004;
          sp.pos[i * 3 + 1] = top.y + 0.22 * Math.pow(age, 0.8);
          sp.pos[i * 3 + 2] = top.z + d.y * push + d.x * curl + (rnd(i, 2) - 0.5) * 0.004;
          sp.size[i] = 0.016 + 0.11 * Math.sqrt(age);
          sp.alpha[i] = 0.26 * Math.min(1, age * 6) * Math.pow(1 - age, 1.6);
        }
      });
      if (smoke) smoke.done();
    },
    count: () => list.length,
    isBuilding: (kind) => BUILDINGS.has(kind),
  };
  return api;
}
