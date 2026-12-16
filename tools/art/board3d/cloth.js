// Cloth in the wind: the washing on the lines, the banner by the ruins and the fishing net hang
// from their top edge and swing with the same gusts that bend the trees and the wheat.
// markHanging() runs on a freshly loaded tile (before its still parts are merged): each hanging
// part gets its own material (name + '_hang') and an aHang attribute, 0 at the edge it hangs
// from, 1 at its free bottom. clothAll() then patches those materials for every layout.
import * as THREE from 'three';
import { wind, WIND_GLSL } from './anim.js';

// object name -> which of its materials hang (null: all), how far down the cloth swings fully
const HANGING = [
  { test: /^washing(?!_)/, mats: null, len: 0.04, amp: 0.016, flutter: 0.0035, rate: 9.0 },
  { test: /^banner(?!_)/, mats: null, len: 0.05, amp: 0.014, flutter: 0.003, rate: 7.5 },
  { test: /^net/, mats: ['rope'], len: 0.05, amp: 0.006, flutter: 0.0015, rate: 5.0 },
];

function spec(o) {
  for (let p = o; p; p = p.parent) {
    const s = HANGING.find((h) => h.test.test(p.name));
    if (s) return s;
  }
  return null;
}

// aHang: how far each vertex hangs below the top of its own column of cloth (the highest vertex
// within a small distance across), over the length that swings fully
function hangWeights(o, len) {
  const geo = o.geometry, p = geo.attributes.position, n = p.count, w = new Float32Array(n);
  const xs = new Float32Array(n), ys = new Float32Array(n), zs = new Float32Array(n), v = new THREE.Vector3();
  for (let i = 0; i < n; i++) { v.fromBufferAttribute(p, i).applyMatrix4(o.matrixWorld); xs[i] = v.x; ys[i] = v.y; zs[i] = v.z; }
  const R2 = 0.012 * 0.012;
  for (let i = 0; i < n; i++) {
    let top = ys[i];
    for (let j = 0; j < n; j++) {
      const dx = xs[i] - xs[j], dz = zs[i] - zs[j];
      if (dx * dx + dz * dz < R2 && ys[j] > top) top = ys[j];
    }
    w[i] = Math.min(1, (top - ys[i]) / len);
  }
  geo.setAttribute('aHang', new THREE.BufferAttribute(w, 1));
}

export function markHanging(source) {
  const own = new Map();
  source.updateMatrixWorld(true);
  source.traverse((o) => {
    if (!o.isMesh || !o.material) return;
    const s = spec(o);
    if (!s || (s.mats && !s.mats.includes(o.material.name))) return;
    if (!own.has(o.material)) {
      const m = o.material.clone();
      m.name = o.material.name + '_hang';
      m.userData.hang = s;
      own.set(o.material, m);
    }
    o.material = own.get(o.material);
    hangWeights(o, s.len);
    o.castShadow = true;
  });
}

const patched = new WeakSet();
function hang(material) {
  const s = material.userData.hang, f = (v) => v.toFixed(4);
  const prev = material.onBeforeCompile, key = material.customProgramCacheKey();
  const patch = (shader) => {
    shader.uniforms.uWindTime = wind.time;
    shader.uniforms.uWindDir = wind.dir;
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', `#include <common>\n${WIND_GLSL}\nattribute float aHang;`)
      .replace('#include <begin_vertex>', `#include <begin_vertex>
      {
        mat4 hangM = modelMatrix;
        #ifdef USE_INSTANCING
        hangM = modelMatrix * instanceMatrix;
        #endif
        vec3 wp = (hangM * vec4(transformed, 1.0)).xyz;
        float w = aHang * aHang;
        float g = gustAt(wp.xz);
        float t = uWindTime * ${f(s.rate)} + wp.x * 37.0 + wp.z * 29.0;
        // the cloth billows downwind in a gust and flaps: a ripple running down it
        float flap = sin(t - aHang * 4.0) * ${f(s.flutter)} * (0.4 + g);
        vec3 push = vec3(uWindDir.x, 0.0, uWindDir.y) * (${f(s.amp * 0.15)} + ${f(s.amp)} * g + flap) * w;
        push += vec3(-uWindDir.y, 0.0, uWindDir.x) * flap * 0.7 * w;
        push.y += (${f(s.amp * 0.4)} * g) * w * w;                    // lifted a little as it streams out
        transformed += inverse(mat3(hangM)) * push;
      }`);
  };
  material.onBeforeCompile = function (shader, renderer) { prev.call(this, shader, renderer); patch(shader); };
  material.customProgramCacheKey = () => key + '+hang';
  material.needsUpdate = true;
  const depth = new THREE.MeshDepthMaterial({ depthPacking: THREE.RGBADepthPacking });
  depth.onBeforeCompile = patch;
  depth.customProgramCacheKey = () => 'hangdepth' + material.name;
  material.userData.hangDepth = depth;
}

// every hanging part of a laid-out tile type: the copies under root and the merged still parts
export function clothAll(root) {
  const visit = (o) => {
    if (!o.isMesh || !o.material?.userData?.hang) return;
    if (!patched.has(o.material)) { patched.add(o.material); hang(o.material); }
    o.customDepthMaterial = o.material.userData.hangDepth;
  };
  root.traverse(visit);
  root.userData.statics?.traverse(visit);
}
