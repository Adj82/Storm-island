// Warm light pools on the ground in front of every lit window: the firelight inside spills out
// through the glass onto the earth below. Like the lantern pools (island.js lightBudget) they are
// additive discs on the ground, all in one instanced draw, flickering with the window's own fire
// (the same hearth() curve as flicker.js, worked out here on the CPU).
import * as THREE from 'three';
import { poolTexture } from './island.js';

const JOIN = 0.025;
const flk = (t, p) => 0.5 * Math.sin(t * 11.3 + p) + 0.3 * Math.sin(t * 17.9 + p * 1.7) + 0.2 * Math.sin(t * 5.1 + p * 2.3)
  + 0.25 * Math.sin(t * 2.3 + p * 0.7) * Math.sin(t * 29.0 + p);
export const hearthCPU = (t, x, z) => 1 + 0.14 * flk(t * 0.55, x * 13 + z * 7);

// A tile's lit windows, in the tile's space: where each window's pool lies on the ground, how
// big, and which way the window faces.
export function windowSpots(source) {
  source.updateMatrixWorld(true);
  const ground = [];
  source.traverse((o) => {
    if (o.isMesh && !/glow/.test(o.material?.name || '') && !/lantern|light|halo/.test(o.name)) ground.push(o);
  });
  const ray = new THREE.Raycaster(), down = new THREE.Vector3(0, -1, 0), out = [];
  const p = new THREE.Vector3(), n = new THREE.Vector3(), nm = new THREE.Matrix3();
  source.traverse((o) => {
    if (!o.isMesh || o.material?.name !== 'window_glow') return;
    nm.getNormalMatrix(o.matrixWorld);
    const pos = o.geometry.attributes.position, nor = o.geometry.attributes.normal, cl = [];
    for (let i = 0; i < pos.count; i++) {
      p.fromBufferAttribute(pos, i).applyMatrix4(o.matrixWorld);
      let c = cl.find((k) => k.box.distanceToPoint(p) < JOIN);
      if (!c) cl.push(c = { box: new THREE.Box3(), n: new THREE.Vector3() });
      c.box.expandByPoint(p);
      if (nor) c.n.add(n.fromBufferAttribute(nor, i).applyMatrix3(nm));
    }
    for (const c of cl) {
      const centre = c.box.getCenter(new THREE.Vector3()), size = c.box.getSize(new THREE.Vector3());
      c.n.y = 0;
      // no clear facing (a pane seen from both sides): the thinner side of its box faces out
      if (c.n.lengthSq() < 1e-6) c.n.set(size.x < size.z ? 1 : 0, 0, size.x < size.z ? 0 : 1);
      c.n.normalize();
      const at = centre.clone().addScaledVector(c.n, 0.05);
      ray.set(at.clone().setY(centre.y + 0.01), down);
      ray.far = 0.4;
      const hit = ray.intersectObjects(ground, false)[0];
      if (!hit || centre.y - hit.point.y > 0.3 || centre.y - hit.point.y < 0.02) continue;   // over a drop, or blocked
      const w = Math.max(size.x, size.z);
      // the upper and lower panes of one window: one pool
      const twin = out.find((q) => Math.hypot(q.at.x - at.x, q.at.z - at.z) < 0.03);
      if (twin) { twin.h = Math.min(twin.h, centre.y - hit.point.y); twin.w = Math.max(twin.w, w); continue; }
      out.push({ at: new THREE.Vector3(at.x, hit.point.y, at.z), c: centre, n: c.n.clone(), w, h: centre.y - hit.point.y });
    }
  });
  return out;
}

export function makeWindowPools(scene) {
  const mat = new THREE.MeshBasicMaterial({ map: poolTexture(), transparent: true, depthWrite: false,
    blending: THREE.AdditiveBlending, polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -2 });
  const geo = new THREE.PlaneGeometry(1, 1).rotateX(-Math.PI / 2);
  const col = new THREE.Color(1.0, 0.5, 0.2);
  let mesh = null, items = [];
  const M = new THREE.Matrix4(), Q = new THREE.Quaternion(), P = new THREE.Vector3(), S = new THREE.Vector3(), C = new THREE.Color();
  const Y = new THREE.Vector3(0, 1, 0);
  return {
    gain: 1.0,
    // copies: [{ obj, type }], spots: type -> windowSpots(...)
    build(copies, spots) {
      if (mesh) { mesh.removeFromParent(); mesh.dispose(); mesh = null; }
      items = [];
      for (const c of copies) {
        c.obj.updateMatrixWorld(true);
        const rot = new THREE.Quaternion(); c.obj.getWorldQuaternion(rot);
        for (const s of spots[c.type] || []) {
          const at = s.at.clone().applyMatrix4(c.obj.matrixWorld);
          const n = s.n.clone().applyQuaternion(rot);
          items.push({ at, n, w: s.w, h: s.h, c: s.c.clone().applyMatrix4(c.obj.matrixWorld) });
        }
      }
      if (!items.length) return;
      mesh = new THREE.InstancedMesh(geo, mat, items.length);
      mesh.instanceColor = new THREE.InstancedBufferAttribute(new Float32Array(items.length * 3), 3);
      mesh.frustumCulled = false;
      mesh.renderOrder = 1;
      mesh.name = 'window_pools';
      items.forEach((it, i) => {
        // a soft oval reaching out from under the window: wider than the window, longer the higher it is
        const across = 0.17 + it.w * 2.2, out = 0.2 + it.h * 1.2;
        P.copy(it.at).addScaledVector(it.n, out * 0.3).setY(it.at.y + 0.004);
        Q.setFromAxisAngle(Y, Math.atan2(it.n.x, it.n.z));
        M.compose(P, Q, S.set(across, 1, out));
        mesh.setMatrixAt(i, M);
      });
      scene.add(mesh);
    },
    update(t) {
      if (!mesh) return;
      items.forEach((it, i) => {
        C.copy(col).multiplyScalar(this.gain * hearthCPU(t, it.c.x, it.c.z));
        mesh.setColorAt(i, C);
      });
      mesh.instanceColor.needsUpdate = true;
    },
  };
}
