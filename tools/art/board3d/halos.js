// Halos: the soft glow wet night air puts round every flame and lit window.
// A small camera-facing disc of light at each glowing part (lantern, window, kiln and furnace
// mouths, the mine, embers), drawn additively in one instanced draw. Unlike a screen-wide bloom it
// never lights up the ground a lantern falls on, only the light itself, and it costs next to
// nothing. Each halo follows its lantern when that swings and breathes with its flicker.
import * as THREE from 'three';
import { FLICKER_GLSL } from './flicker.js';

// material -> how big (tile units) and how strong its halo is
const KINDS = {
  lantern_glow: { size: 0.065, gain: 0.95 },
  window_glow:  { size: 0.045, gain: 0.55 },
  furnace_glow: { size: 0.09,  gain: 0.75 },
  mine_glow:    { size: 0.075, gain: 0.6 },
  ember_glow:   { size: 0.06,  gain: 0.65 },
  totem_glow:   { size: 0.05,  gain: 0.9 },      // the Totem's carvings: the board's one cold light
};
const JOIN = 0.025;                       // glowing bits closer than this share one halo

// The separate glowing bits of a mesh (windows of one house, say), in the mesh's own space.
const clusterCache = new Map();
function clusters(geo) {
  if (clusterCache.has(geo)) return clusterCache.get(geo);
  const p = geo.attributes.position, out = [];
  const v = new THREE.Vector3();
  for (let i = 0; i < p.count; i++) {
    v.fromBufferAttribute(p, i);
    let c = out.find((k) => k.box.distanceToPoint(v) < JOIN);
    if (!c) out.push(c = { box: new THREE.Box3() });
    c.box.expandByPoint(v);
  }
  const res = out.map((c) => {
    const centre = c.box.getCenter(new THREE.Vector3()), size = c.box.getSize(new THREE.Vector3());
    return { centre, extent: Math.max(size.x, size.y, size.z) };
  });
  clusterCache.set(geo, res);
  return res;
}

// Every halo a tile type has, from its loaded scene: which object carries it (so a copy can find
// its own, still moving, if that object is kept per copy), the spot in that object's space and in
// the tile's space (for parts merged into the shared statics), size and colour.
export function haloSources(source) {
  source.updateMatrixWorld(true);
  const inv = new THREE.Matrix4().copy(source.matrixWorld).invert(), list = [];
  source.traverse((o) => {
    const kind = o.isMesh && KINDS[o.material?.name];
    if (!kind) return;
    const toTile = new THREE.Matrix4().multiplyMatrices(inv, o.matrixWorld);
    const col = o.material.emissive.clone().convertLinearToSRGB();
    for (const c of clusters(o.geometry)) {
      list.push({ name: o.name, local: c.centre.clone(), tile: c.centre.clone().applyMatrix4(toTile),
        size: Math.min(kind.size * (1 + c.extent * 6), kind.size * 2), gain: kind.gain, col, mat: o.material.name,
        base: o.material.emissiveIntensity || 1 });
    }
  });
  return list;
}

export function makeHalos(scene) {
  const mat = new THREE.ShaderMaterial({
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, fog: true,
    uniforms: THREE.UniformsUtils.merge([THREE.UniformsLib.fog, { uTime: { value: 0 } }]),
    vertexShader: `
      attribute vec4 aHalo;            // rgb: colour x strength, a: radius
      attribute float aPhase;          // < 0: a lit window, flickering with its window (flicker.js)
      uniform float uTime;
      ${FLICKER_GLSL}
      varying vec2 vUv; varying vec3 vCol;
      #include <fog_pars_vertex>
      void main() {
        vec4 mvPosition = modelViewMatrix * instanceMatrix * vec4(0.0, 0.0, 0.0, 1.0);
        // drawn a little in front of the light, so its own post, cap or eaves never cut it
        mvPosition.xyz += normalize(-mvPosition.xyz) * aHalo.a * 0.9;
        mvPosition.xy += position.xy * aHalo.a;
        float breathe = 0.92 + 0.08 * sin(uTime * 2.3 + aPhase) * sin(uTime * 3.7 + aPhase * 1.7);
        if (aPhase < 0.0) breathe = hearth(uTime, (modelMatrix * instanceMatrix * vec4(0.0, 0.0, 0.0, 1.0)).xyz);
        vUv = position.xy; vCol = aHalo.rgb * breathe;
        gl_Position = projectionMatrix * mvPosition;
        #include <fog_vertex>
      }`,
    fragmentShader: `
      varying vec2 vUv; varying vec3 vCol;
      #include <fog_pars_fragment>
      void main() {
        float r2 = dot(vUv, vUv);
        if (r2 > 1.0) discard;
        float a = exp(-r2 * 5.0) * 0.8 + exp(-r2 * 40.0) * 0.6;   // wide soft glow + a brighter core
        a *= 1.0 - r2;                                            // to nothing at the rim
        gl_FragColor = vec4(vCol * a, 1.0);
        #include <fog_fragment>
      }`,
  });
  mat.fog = true;
  const quad = new THREE.PlaneGeometry(2, 2);
  let mesh = null, items = [];
  const m4 = new THREE.Matrix4(), v = new THREE.Vector3();

  return {
    // copies: [{ obj, type, halo? }], sources: type -> haloSources(...). halo (the players' pieces):
    // { size, gain } to scale its halos, glow(t) -> a strength that changes (the Totem's pulse).
    build(copies, sources) {
      if (mesh) { scene.remove(mesh); mesh.geometry.dispose(); mesh.dispose(); }
      items = [];
      for (const c of copies) {
        for (const h of sources[c.type] || []) {
          const own = c.obj.getObjectByName(h.name);       // kept per copy (lanterns): follow it
          items.push({ h, own: own && own.isMesh ? own : null, root: c.obj, k: c.halo || {} });
        }
      }
      const n = Math.max(1, items.length);
      const geo = new THREE.InstancedBufferGeometry().copy(quad);
      const halo = new Float32Array(n * 4), phase = new Float32Array(n);
      items.forEach((it, i) => {
        const { col } = it.h, gain = it.h.gain * (it.k.gain ?? 1), size = it.h.size * (it.k.size ?? 1);
        halo.set([col.r * gain, col.g * gain, col.b * gain, size], i * 4);
        phase[i] = !it.own && it.h.mat === 'window_glow' ? -1 : Math.random() * 6.28;
      });
      geo.setAttribute('aHalo', new THREE.InstancedBufferAttribute(halo, 4));
      geo.setAttribute('aPhase', new THREE.InstancedBufferAttribute(phase, 1));
      mesh = new THREE.InstancedMesh(geo, mat, n);
      mesh.count = items.length;
      mesh.frustumCulled = false;
      mesh.renderOrder = 5;                               // after the rain and the pools
      mesh.name = 'halos';
      scene.add(mesh);
      this.update(0);
    },
    update(t) {
      if (!mesh) return;
      mat.uniforms.uTime.value = t;
      const halo = mesh.geometry.attributes.aHalo;
      items.forEach((it, i) => {
        if (it.own) {
          it.own.updateWorldMatrix(true, false);            // where it has swung to this frame
          v.copy(it.h.local).applyMatrix4(it.own.matrixWorld);
          // a flickering lantern dims its halo with it
          const k = (it.own.material.emissiveIntensity || 1) / it.h.base;
          const g = it.own.visible ? it.h.gain * Math.min(k, 1.5) : 0;
          halo.setXYZ(i, it.h.col.r * g, it.h.col.g * g, it.h.col.b * g);
        } else {
          v.copy(it.h.tile).applyMatrix4(it.root.matrixWorld);
          if (it.k.glow) { const g = it.h.gain * (it.k.gain ?? 1) * it.k.glow(t); halo.setXYZ(i, it.h.col.r * g, it.h.col.g * g, it.h.col.b * g); }
        }
        mesh.setMatrixAt(i, m4.makeTranslation(v.x, v.y, v.z));
      });
      halo.needsUpdate = true;
      mesh.instanceMatrix.needsUpdate = true;
    },
    count: () => items.length,
  };
}
