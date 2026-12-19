// Number plaques: each tile's roll number (2-12) on a slate plaque in a riveted bronze rim,
// hovering just above the tile. The plaques are rendered in Blender (plaque.py) to
// ../out/board3d/plaques/p_<num>_<state>.png; state = the tile's current output:
//   0 exhausted (x0: cracked, tarnished grey rim), 1 normal, 2 rich (x2: the rim glows; embers rise).
// 6 and 8 (the likeliest rolls) are larger and inlaid in bronze.
// The plaques face the camera and draw over the scenery: they are a reading layer, not part of
// the world, and the viewer fades them out when the board is left alone.
// roll(n): the plaques of the rolled number pop up over the board with a warm flash, whether the
// numbers are showing or not, hold for a couple of seconds and fade; the others dim meanwhile.
import * as THREE from 'three';

const loader = new THREE.TextureLoader();
const cache = new Map();
// where the plaque pictures are: ?plaques=<folder>/ moves them, and ?plaqueType=webp reads the
// WebP copies (the embedded board uses the app's own, assets/isles/plaques, made from these by
// board2d_from_3d.py: the 2D board has usually fetched them already)
const PLAQUES = new URLSearchParams(location.search).get('plaques') || '../out/board3d/plaques/';
const PLAQUE_TYPE = new URLSearchParams(location.search).get('plaqueType') || 'png';
function plaqueTex(num, state) {
  const key = num + ':' + state;
  if (!cache.has(key)) {
    const t = loader.load(`${PLAQUES}p_${num}_${state}.${PLAQUE_TYPE}`);
    t.colorSpace = THREE.SRGBColorSpace;
    t.anisotropy = 8;
    cache.set(key, t);
  }
  return cache.get(key);
}

// a soft round spot, for embers and the warm halo
function spotTex() {
  const c = document.createElement('canvas');
  c.width = c.height = 64;
  const g = c.getContext('2d');
  const r = g.createRadialGradient(32, 32, 0, 32, 32, 32);
  r.addColorStop(0, 'rgba(255,255,255,1)');
  r.addColorStop(0.35, 'rgba(255,255,255,0.45)');
  r.addColorStop(1, 'rgba(255,255,255,0)');
  g.fillStyle = r;
  g.fillRect(0, 0, 64, 64);
  const t = new THREE.CanvasTexture(c);
  return t;
}

const SIZE = 0.46;                 // world size of the plaque image (the plaque itself is ~72% of it)
const EMBERS = 14;
const ROLL_IN = 0.15, ROLL_HOLD = 2.2, ROLL_OUT = 0.6;   // seconds: pop in, hold, fade out

export function makeNumbers(parent) {
  const group = new THREE.Group();
  parent.add(group);
  const plane = new THREE.PlaneGeometry(SIZE, SIZE);
  const spot = spotTex();
  let items = [], rollNum = 0, rollAt = -1e9;
  const right = new THREE.Vector3(), up = new THREE.Vector3(), fwd = new THREE.Vector3();
  return {
    // list: [{ x, z, num, state }] in world space
    layout(list) {
      group.clear();
      items = list.map(({ x, z, num, state = 1 }, idx) => {
        const it = { pos: new THREE.Vector3(x, 0.15, z), num, state, seed: idx * 7.31, parts: [] };
        const mat = new THREE.MeshBasicMaterial({ map: plaqueTex(num, state), transparent: true, depthTest: false,
                                                  depthWrite: false, toneMapped: false });
        it.plaque = new THREE.Mesh(plane, mat);
        it.plaque.renderOrder = 11;
        group.add(it.plaque);
        it.flash = new THREE.Mesh(plane, new THREE.MeshBasicMaterial({ map: spot, color: 0xffc070, transparent: true,
          blending: THREE.AdditiveBlending, depthTest: false, depthWrite: false, toneMapped: false }));
        it.flash.renderOrder = 10;
        it.flash.visible = false;
        group.add(it.flash);
        if (state === 2) {                            // rich: a warm halo behind, embers rising off the rim
          it.halo = new THREE.Mesh(plane, new THREE.MeshBasicMaterial({ map: spot, color: 0xff7a1e, transparent: true,
            blending: THREE.AdditiveBlending, depthTest: false, depthWrite: false, toneMapped: false }));
          it.halo.renderOrder = 10;
          group.add(it.halo);
          for (let i = 0; i < EMBERS; i++) {
            const e = new THREE.Mesh(plane, new THREE.MeshBasicMaterial({ map: spot, color: 0xffb050, transparent: true,
              blending: THREE.AdditiveBlending, depthTest: false, depthWrite: false, toneMapped: false }));
            e.renderOrder = 12;
            group.add(e);
            it.parts.push(e);
          }
        }
        return it;
      });
    },
    // a roll of n (2-12): its plaques pop up for a moment
    roll(n) { rollNum = n; rollAt = performance.now() / 1000; },
    // opacity: the fade; scale: grow when the camera pulls back; t: seconds, for the embers
    update(camera, fade, scale = 1, t = 0) {
      const age = performance.now() / 1000 - rollAt;
      const env = age < ROLL_IN ? Math.max(0, age / ROLL_IN) : age < ROLL_IN + ROLL_HOLD ? 1
        : Math.max(0, 1 - (age - ROLL_IN - ROLL_HOLD) / ROLL_OUT);
      const rolling = env > 0;
      group.visible = fade > 0.001 || rolling;
      if (!group.visible) return;
      camera.matrixWorld.extractBasis(right, up, fwd);
      for (const it of items) {
        const hit = rolling && it.num === rollNum;
        const opacity = hit ? Math.max(fade, env) : fade * (1 - 0.5 * env);
        const s = hit ? scale * (1 + 0.35 * Math.exp(-age * 5) * Math.min(1, age / ROLL_IN)) : scale;
        it.plaque.visible = opacity > 0.001;
        it.plaque.position.copy(it.pos);
        it.plaque.quaternion.copy(camera.quaternion);
        it.plaque.scale.setScalar(s);
        it.plaque.material.opacity = opacity;
        it.flash.visible = hit;
        if (hit) {                                   // a warm burst behind the plaque, settling to a glow
          it.flash.position.copy(it.pos).addScaledVector(fwd, 0.01);
          it.flash.quaternion.copy(camera.quaternion);
          it.flash.scale.setScalar(s * (1.5 + 0.6 * Math.exp(-age * 3)));
          it.flash.material.opacity = env * (0.6 + 0.12 * Math.sin(age * 5) + 0.5 * Math.exp(-age * 3));
        }
        if (!it.halo) continue;
        const k = SIZE * scale;
        it.halo.position.copy(it.pos).addScaledVector(fwd, 0.01);
        it.halo.quaternion.copy(camera.quaternion);
        it.halo.scale.setScalar(scale * 1.15);
        it.halo.material.opacity = opacity * (0.38 + 0.1 * Math.sin(t * 2.3 + it.seed));
        it.parts.forEach((e, i) => {
          // each ember starts somewhere on the rim, rises and drifts, then fades
          const life = 1.8 + (i % 3) * 0.4, ph = ((t + i * 0.61 + it.seed) % life) / life;
          const a = (i * 2.399 + Math.floor((t + i * 0.61 + it.seed) / life) * 1.7) % (Math.PI * 2);
          const sx = Math.max(-1, Math.min(1, Math.cos(a) * 1.4)) * 0.31, sy = Math.max(-1, Math.min(1, Math.sin(a) * 1.4)) * 0.31;
          const dx = sx + 0.07 * Math.sin(ph * 6 + i), dy = sy + ph * 0.45;
          e.position.copy(it.pos).addScaledVector(right, dx * k).addScaledVector(up, dy * k);
          e.quaternion.copy(camera.quaternion);
          e.scale.setScalar(scale * (0.1 + 0.06 * ((i * 37) % 5) / 5) * (1 - ph * 0.5));
          e.material.opacity = opacity * Math.sin(ph * Math.PI) * (0.7 + 0.3 * Math.sin(t * 17 + i));
        });
      }
    },
  };
}
