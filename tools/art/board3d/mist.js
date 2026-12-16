// Low mist: thin, slow ground mist lying in the hollows (the ponds, the clay pits, the seams between
// tiles) and over the water at the foot of the walls, drifting downwind. The moon lights it
// silver; when the moon breaks through it thins, and lightning lights it up.
// It is a few stacked see-through layers (slices of the mist at different heights), so it gathers
// round the feet of trees and walls rather than lying on top like a sheet. Where the mist lies
// comes from the tiles (setTiles): a small picture made once per layout.
import * as THREE from 'three';
import { wind } from './anim.js';

const AREA = 18, MN = 128;                 // the mask picture covers -AREA/2..AREA/2 in x and z
const APOTHEM = 0.866;
// how much mist each terrain holds (its hollows): ponds most, then clay pits, fields and woods
const HOLDS = { fishing: 1.0, clay: 0.75, fields: 0.5, forest: 0.45, quarry: 0.2, desert: 0.15 };
// how much chimney smoke hangs over each terrain's houses (the kiln most, the camp least)
const SMOKES = { clay: 1.0, quarry: 0.75, fields: 0.6, forest: 0.55, fishing: 0.5, desert: 0.3 };
// the slices: [height, which mask (0 land, 1 water, 2 smoke), strength]
const LAYERS = [[0.018, 0, 1.0], [0.05, 0, 0.75], [0.09, 0, 0.45], [-0.285, 1, 1.0], [-0.22, 1, 0.6],
  [0.15, 2, 1.0], [0.21, 2, 0.6]];

function noiseTexture() {
  const N = 128, rnd = (() => { let s = 777; return () => ((s = (s * 16807) % 2147483647) / 2147483647); })();
  const waves = [];
  for (let i = 0; i < 26; i++) {
    const f = 1 + rnd() * 9, a = rnd() * Math.PI * 2;
    const kx = Math.round(Math.cos(a) * f), ky = Math.round(Math.sin(a) * f);
    if (kx || ky) waves.push({ kx, ky, a: 1 / Math.hypot(kx, ky), p: rnd() * 6.283 });
  }
  const v = new Float32Array(N * N);
  let lo = Infinity, hi = -Infinity;
  for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) {
    let n = 0;
    for (const w of waves) n += w.a * Math.sin(6.283 * (w.kx * x + w.ky * y) / N + w.p);
    v[y * N + x] = n; lo = Math.min(lo, n); hi = Math.max(hi, n);
  }
  const data = new Uint8Array(N * N);
  for (let j = 0; j < N * N; j++) data[j] = 255 * (v[j] - lo) / (hi - lo);
  const t = new THREE.DataTexture(data, N, N, THREE.RedFormat);
  t.wrapS = t.wrapT = THREE.RepeatWrapping;
  t.magFilter = THREE.LinearFilter; t.minFilter = THREE.LinearMipmapLinearFilter; t.generateMipmaps = true;
  t.needsUpdate = true;
  return t;
}

const hexDist = (px, pz) => {                 // to a tile's edge: negative inside
  let d = -Infinity;
  for (let i = 0; i < 6; i++) { const a = i * Math.PI / 3; d = Math.max(d, px * Math.cos(a) + pz * Math.sin(a)); }
  return d - APOTHEM;
};

export function makeMist(scene, opts = {}) {
  const maskData = new Uint8Array(MN * MN * 4);
  const mask = new THREE.DataTexture(maskData, MN, MN, THREE.RGBAFormat);
  mask.magFilter = mask.minFilter = THREE.LinearFilter;
  // (the textures go in after the merge: it would copy them, and a copy misses later updates)
  const uniforms = Object.assign(THREE.UniformsUtils.merge([THREE.UniformsLib.fog]), {
    uNoise: { value: noiseTexture() }, uMask: { value: mask },
    uTime: { value: 0 }, uWind: wind.dir,
    uColour: { value: new THREE.Color() }, uSmoke: { value: new THREE.Color() }, uThin: { value: 1 }, uSmokeAmt: { value: 1 },
  });
  const group = new THREE.Group();
  // each slice only as big as where its mist can lie: the land ones over the island, the water ones
  // out to where the mist by the walls ends (setTiles sizes them)
  const planes = [new THREE.PlaneGeometry(1, 1).rotateX(-Math.PI / 2), new THREE.PlaneGeometry(1, 1).rotateX(-Math.PI / 2)];
  LAYERS.forEach(([y, which, strength], i) => {
    const mat = new THREE.ShaderMaterial({
      uniforms: { ...uniforms, uLayer: { value: new THREE.Vector3(i * 3.7, which, strength) } },
      transparent: true, depthWrite: false, fog: true,
      vertexShader: /* glsl */`
        varying vec3 vW;
        #include <fog_pars_vertex>
        void main() {
          vec4 w = modelMatrix * vec4(position, 1.0);
          vW = w.xyz;
          vec4 mvPosition = viewMatrix * w;
          gl_Position = projectionMatrix * mvPosition;
          #include <fog_vertex>
        }`,
      fragmentShader: /* glsl */`
        uniform sampler2D uNoise, uMask;
        uniform float uTime, uThin, uSmokeAmt;
        uniform vec2 uWind;
        uniform vec3 uColour, uSmoke, uLayer;
        varying vec3 vW;
        #include <common>
        #include <fog_pars_fragment>
        void main() {
          vec3 m = texture2D(uMask, vW.xz / ${AREA.toFixed(1)} + 0.5).rgb;
          bool smoke = uLayer.y > 1.5;
          float hold = uLayer.y < 0.5 ? m.r : smoke ? m.b * uSmokeAmt : m.g;
          if (hold < 0.01) discard;
          vec2 p = vW.xz + uLayer.x;
          float a = texture2D(uNoise, p * 0.11 - uWind * uTime * 0.018).r;
          float b = texture2D(uNoise, p * 0.29 - uWind * uTime * 0.035 + 0.37).r;
          float n = a * 0.65 + b * 0.35;
          float d = smoke ? hold * smoothstep(0.35, 0.8, n) * uLayer.z * 1.5
                          : hold * smoothstep(0.4, 0.8, n) * uLayer.z * uThin;
          gl_FragColor = vec4(smoke ? uSmoke : uColour, d * 0.42);
          #include <tonemapping_fragment>
          #include <colorspace_fragment>
          #include <fog_fragment>
        }`,
    });
    const mesh = new THREE.Mesh(planes[which === 1 ? 1 : 0], mat);
    mesh.position.y = y;
    mesh.renderOrder = 2;
    mesh.frustumCulled = false;
    group.add(mesh);
  });
  scene.add(group);
  const smokeCol = new THREE.Color(0.52, 0.46, 0.42);
  const base = new THREE.Color(0.5, 0.56, 0.68), flashCol = new THREE.Color(0.75, 0.82, 1.0);

  return {
    group,
    // tiles: [{ x, z, type }] in world space
    setTiles(tiles) {
      for (let j = 0; j < MN; j++) for (let i = 0; i < MN; i++) {
        const x = ((i + 0.5) / MN - 0.5) * AREA, z = ((j + 0.5) / MN - 0.5) * AREA;
        let land = 0, coast = Infinity, smoke = 0;
        const wd = wind.dir.value;
        for (const t of tiles) {
          // the smoke settles round the houses and drifts a little downwind of them
          const sx = x - t.x - wd.x * 0.3, sz = z - t.z - wd.y * 0.3;
          const sd = Math.hypot(sx, sz);
          smoke = Math.max(smoke, (SMOKES[t.type] ?? 0) * Math.pow(1 - THREE.MathUtils.smoothstep(sd, 0.15, 0.8), 1.5));
          const d = hexDist(x - t.x, z - t.z);
          coast = Math.min(coast, d);
          if (d > 0.05) continue;
          // the hollow in the middle of the tile, and a little in the seams at its edge
          const inner = THREE.MathUtils.smoothstep(-d, 0.1, 0.55) * (HOLDS[t.type] ?? 0.3);
          const seam = 0.35 * THREE.MathUtils.smoothstep(d, -0.14, 0.0);
          land = Math.max(land, inner, seam);
        }
        // over the water: thickest against the walls, gone some way out
        const water = coast > 0 ? Math.pow(1 - THREE.MathUtils.clamp(coast / 1.7, 0, 1), 1.5) : 0;
        maskData[(j * MN + i) * 4] = 255 * Math.min(1, land);
        maskData[(j * MN + i) * 4 + 1] = 255 * water;
        maskData[(j * MN + i) * 4 + 2] = 255 * smoke;
      }
      mask.needsUpdate = true;
      let reach = 0;
      for (const t of tiles) reach = Math.max(reach, Math.abs(t.x), Math.abs(t.z));
      group.children.forEach((m, i) => {
        const size = 2 * (reach + (LAYERS[i][1] === 1 ? 2.8 : 1.05));
        m.scale.set(size, 1, size);
      });
    },
    // t: seconds; light: the moonlight's strength now / its usual strength; spell: the moon's
    // clear spell 0..1; flash: lightning
    update(t, { light = 1, spell = 0, flash = 0 } = {}) {
      uniforms.uTime.value = t;
      uniforms.uThin.value = (opts.amount ?? 1) * (1 - 0.45 * spell);
      uniforms.uColour.value.copy(base).multiplyScalar(0.55 * light).lerp(flashCol, Math.min(1, flash * 0.6));
      // wood smoke: a warm brown-grey, lit from below by the windows as much as by the moon
      uniforms.uSmoke.value.copy(smokeCol).multiplyScalar(0.3 + 0.25 * light).lerp(flashCol, Math.min(1, flash * 0.5));
      uniforms.uSmokeAmt.value = opts.smoke ?? 1;
    },
  };
}
