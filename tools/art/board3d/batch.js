// The workers in few draws. Each worker is a jointed figure of some 25 small parts (villager.js),
// and on the full island there are dozens of workers: hundreds of tiny draws, each with a shadow
// draw too. Here every part that is the same shape and material across the workers is drawn as
// one InstancedMesh; the workers' own parts stay in the scene, still posed by their animation,
// but on a layer no camera draws (nor any shadow camera), and each frame their poses (and whether
// they are shown) are copied into the instances.
import * as THREE from 'three';

const HIDDEN = 31;                                   // the layer the originals move to
const ZERO = new THREE.Matrix4().makeScale(0, 0, 0);

// the same shape: same kind of geometry, same number of points, same points (sampled)
function shapeKey(g) {
  const p = g.attributes.position, a = p.array, step = Math.max(1, Math.floor(a.length / 48));
  let h = 0;
  for (let i = 0; i < a.length; i += step) h = (h * 31 + Math.round(a[i] * 1e4)) | 0;
  return `${g.type}|${p.count}|${g.index ? g.index.count : 0}|${g.groups.length}|${h}`;
}

function shown(o, stop) {
  for (let p = o; p && p !== stop; p = p.parent) if (!p.visible) return false;
  return true;
}

export function makeBatcher(scene) {
  let groups = [], roots = [];
  const group = new THREE.Group();
  group.name = 'worker_batches';
  scene.add(group);
  const restore = () => {
    for (const g of groups) for (const m of g.parts) m.layers.set(0);
    for (const g of groups) { g.im.removeFromParent(); g.im.dispose(); }
    groups = []; roots = [];
  };
  return {
    // roots: the workers' root objects (already in the scene). Rebuild after the workers change.
    build(rootList) {
      restore();
      roots = rootList;
      const byKey = new Map();
      for (const r of roots) r.traverse((o) => {
        if (!o.isMesh || o.isInstancedMesh || !o.geometry?.attributes?.position) return;
        if (o.material?.transparent || (Array.isArray(o.material) && o.material.some((m) => m.transparent))) return;  // (rings, lines: few, left alone)
        const mats = [].concat(o.material);
        const key = shapeKey(o.geometry) + '|' + mats.map((m) => m.uuid).join(',') + '|' + o.castShadow;
        if (!byKey.has(key)) byKey.set(key, []);
        byKey.get(key).push(o);
      });
      for (const parts of byKey.values()) {
        if (parts.length < 2) continue;                              // one of a kind: leave it be
        const first = parts[0];
        const im = new THREE.InstancedMesh(first.geometry, first.material, parts.length);
        im.castShadow = first.castShadow; im.receiveShadow = first.receiveShadow;
        im.frustumCulled = false;                                    // spread over the island; they're light
        im.name = 'workers:' + (first.name || [].concat(first.material)[0].name || 'part');
        for (const m of parts) m.layers.set(HIDDEN);
        group.add(im);
        groups.push({ im, parts });
      }
    },
    // after the workers have moved this frame
    update() {
      if (!groups.length) return;
      for (const r of roots) r.updateMatrixWorld(true);
      for (const { im, parts } of groups) {
        for (let i = 0; i < parts.length; i++) {
          const p = parts[i];
          im.setMatrixAt(i, shown(p, null) ? p.matrixWorld : ZERO);
        }
        im.instanceMatrix.needsUpdate = true;
      }
    },
    draws: () => groups.length,
    parts: () => groups.reduce((n, g) => n + g.parts.length, 0),
    clear: restore,
  };
}
