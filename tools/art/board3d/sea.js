// The living sea round the island.
//  - Waves: two layers of a small tiling wave pattern drift downwind over the water. They break the
//    moon's reflection into a glittering path of moonlight. The pattern's mipmaps smooth it out in
//    the distance, so the far sea stays calm instead of shimmering.
//  - Surf: a band of foam at the foot of the coastal walls that swells and ebbs, broken by noise.
//  - Foam lines: thin lines of foam that roll in toward the shore and fade before they reach it.
//  - Lightning: the waves catch the flash (the sky's light, scaled by update()).
// The coast comes from the tiles' centres (setCoast): a small picture of the distance to the
// nearest tile, made once per layout, so the shader needs one texture read to know how far the
// shore is.
import * as THREE from 'three';
import { wind } from './anim.js';

const N = 256;                       // the wave pattern's size (texels); it tiles
const AREA = 18;                     // the coast picture covers -AREA/2..AREA/2 in x and z
const CN = 256, CMAX = 2.0;          // its size, and the farthest distance it records
const APOTHEM = 0.866;               // a tile's centre to the middle of an edge

// The wave pattern: rgb = the wave's normal (tangent space), a = soft foam noise. Both are sums of
// waves with whole-number frequencies, so they tile seamlessly.
function waveTexture() {
  const rnd = (() => { let s = 12345; return () => ((s = (s * 16807) % 2147483647) / 2147483647); })();
  const waves = [];
  // many waves in many directions (few, regular ones make a visible grid), mostly downwind (+x);
  // shorter waves are lower
  for (let i = 0; i < 40; i++) {
    const f = 3 + rnd() * 22;
    const ang = (rnd() - 0.5) * (i % 3 ? 1.6 : 3.4);
    const kx = Math.round(Math.cos(ang) * f), ky = Math.round(Math.sin(ang) * f);
    if (!kx && !ky) continue;
    waves.push({ kx, ky, a: 1 / Math.pow(Math.hypot(kx, ky), 1.6), p: rnd() * Math.PI * 2 });
  }
  const noise = [];
  for (let i = 0; i < 14; i++) {
    const kx = Math.floor(rnd() * 9) - 4, ky = Math.floor(rnd() * 9) - 4;
    if (!kx && !ky) continue;
    noise.push({ kx, ky, a: 1 / Math.hypot(kx, ky), p: rnd() * Math.PI * 2 });
  }
  const data = new Uint8Array(N * N * 4);
  let nMin = Infinity, nMax = -Infinity;
  const nv = new Float32Array(N * N);
  for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) {
    let dx = 0, dy = 0, n = 0;
    for (const w of waves) {
      const ph = 2 * Math.PI * (w.kx * x + w.ky * y) / N + w.p;
      // sharpened crests: d/dx of a*(sin)^... kept simple: slope of a sine, with a little second harmonic
      const c = Math.cos(ph) + 0.35 * Math.cos(2 * ph + 1.0);
      dx += w.a * w.kx * c; dy += w.a * w.ky * c;
    }
    for (const w of noise) n += w.a * Math.sin(2 * Math.PI * (w.kx * x + w.ky * y) / N + w.p);
    const i = (y * N + x) * 4, s = 0.55;
    const len = Math.hypot(dx * s, dy * s, 1);
    data[i] = 128 + 127 * (-dx * s / len);
    data[i + 1] = 128 + 127 * (-dy * s / len);
    data[i + 2] = 128 + 127 * (1 / len);
    nv[y * N + x] = n; nMin = Math.min(nMin, n); nMax = Math.max(nMax, n);
  }
  for (let j = 0; j < N * N; j++) data[j * 4 + 3] = 255 * (nv[j] - nMin) / (nMax - nMin);
  const t = new THREE.DataTexture(data, N, N, THREE.RGBAFormat);
  t.wrapS = t.wrapT = THREE.RepeatWrapping;
  t.magFilter = THREE.LinearFilter;
  t.minFilter = THREE.LinearMipmapLinearFilter;
  t.generateMipmaps = true;
  t.anisotropy = 4;
  t.needsUpdate = true;
  return t;
}

// The distance from (x, z) to the nearest tile's edge (negative inside a tile).
function coastDistance(x, z, centres) {
  let best = Infinity;
  for (const c of centres) {
    const px = x - c.x, pz = z - c.z;
    let d = -Infinity;
    for (let i = 0; i < 6; i++) { const a = i * Math.PI / 3; d = Math.max(d, px * Math.cos(a) + pz * Math.sin(a)); }
    best = Math.min(best, d - APOTHEM);
  }
  return best;
}

const GLSL_PARS = /* glsl */`
uniform sampler2D uWaves, uCoast;
uniform float uSeaTime, uFlash, uUnrest;
uniform vec2 uWind;
varying vec3 vSeaWorld;
float seaFoam;
`;

export function makeSea(materials) {
  const uniforms = {
    uWaves: { value: waveTexture() },
    uCoast: { value: null },
    uSeaTime: { value: 0 },
    uFlash: { value: 0 },
    uUnrest: { value: 0 },           // a Flood coming: the surf runs higher and rougher (0..1)
    uWind: wind.dir,
  };
  const coastData = new Uint8Array(CN * CN);
  const coast = new THREE.DataTexture(coastData, CN, CN, THREE.RedFormat);
  coast.magFilter = coast.minFilter = THREE.LinearFilter;
  coast.needsUpdate = true;
  uniforms.uCoast.value = coast;

  for (const m of materials) {
    const prev = m.onBeforeCompile, key = m.customProgramCacheKey();
    m.onBeforeCompile = function (shader, renderer) {
      prev.call(this, shader, renderer);
      Object.assign(shader.uniforms, uniforms);
      shader.vertexShader = shader.vertexShader
        .replace('#include <common>', '#include <common>\nvarying vec3 vSeaWorld;')
        .replace('#include <worldpos_vertex>', '#include <worldpos_vertex>\nvSeaWorld = (modelMatrix * vec4(transformed, 1.0)).xyz;');
      shader.fragmentShader = shader.fragmentShader
        .replace('#include <common>', '#include <common>\n' + GLSL_PARS)
        // foam: the surf at the walls and the lines rolling in
        .replace('#include <color_fragment>', /* glsl */`#include <color_fragment>
        {
          vec2 w = vSeaWorld.xz;
          float d = texture2D(uCoast, w / ${AREA.toFixed(1)} + 0.5).r * ${CMAX.toFixed(1)};
          float nA = texture2D(uWaves, w * 0.23 + uWind * uSeaTime * 0.012).a;
          float nB = texture2D(uWaves, w * 0.61 - uWind.yx * uSeaTime * 0.02).a;
          float n = nA * 0.6 + nB * 0.4;
          // the surf: hugging the wall, swelling and ebbing (slow, out of step along the coast)
          float surge = 0.5 + 0.5 * sin(uSeaTime * (1.1 + 0.5 * uUnrest) + nA * 9.0);
          float surf = smoothstep(0.04 + 0.06 * surge + 0.08 * uUnrest, 0.0, d) * smoothstep(0.28 - 0.1 * uUnrest, 0.68, n + 0.3 * surge);
          // the lines rolling in: bands moving toward the shore, broken up, fading near it and far out
          float ph = d * 9.0 + uSeaTime * 0.8 - nB * 4.0;
          float band = smoothstep(0.86, 0.99, sin(ph)) * smoothstep(0.5, 0.78, n);
          float lines = band * smoothstep(0.08, 0.18, d) * smoothstep(0.7 + 0.4 * uUnrest, 0.25, d);
          seaFoam = clamp(surf + lines * (0.45 + 0.3 * uUnrest), 0.0, 1.0);
          diffuseColor.rgb = mix(diffuseColor.rgb, vec3(0.34, 0.38, 0.43), seaFoam);
        }`)
        .replace('#include <roughnessmap_fragment>', '#include <roughnessmap_fragment>\nroughnessFactor = mix(roughnessFactor, 0.85, seaFoam);')
        // the waves: two layers of the pattern drifting downwind, tipped into a world normal
        .replace('#include <normal_fragment_maps>', /* glsl */`#include <normal_fragment_maps>
        {
          vec2 w = vSeaWorld.xz;
          vec2 dw = uWind * uSeaTime;
          vec3 a = texture2D(uWaves, w * 0.18 + dw * 0.020).xyz * 2.0 - 1.0;
          vec3 b = texture2D(uWaves, vec2(w.y, -w.x) * 0.47 + dw.yx * 0.031).xyz * 2.0 - 1.0;
          vec2 slope = (a.xy * 0.6 + vec2(-b.y, b.x) * 0.4) * (0.16 + 0.1 * uUnrest);
          slope *= 1.0 - seaFoam * 0.7;               // foam lies flat-ish and matt
          vec3 nw = normalize(vec3(slope.x, 1.0, slope.y));
          normal = normalize((viewMatrix * vec4(nw, 0.0)).xyz);
        }`);
    };
    m.customProgramCacheKey = () => key + '+sea';
    m.roughness = 0.1;
  }

  return {
    // centres: [{ x, z }] of every tile on the board
    // rocks: [{ x, z, r }] standing in the sea (the stacks, the harbour piers): surf round them too
    setCoast(centres, rocks = []) {
      for (let j = 0; j < CN; j++) for (let i = 0; i < CN; i++) {
        const x = ((i + 0.5) / CN - 0.5) * AREA, z = ((j + 0.5) / CN - 0.5) * AREA;
        let d = coastDistance(x, z, centres);
        for (const r of rocks) d = Math.min(d, Math.hypot(x - r.x, z - r.z) - r.r);
        coastData[j * CN + i] = Math.round(255 * THREE.MathUtils.clamp(d / CMAX, 0, 1));
      }
      coast.needsUpdate = true;
    },
    // a Flood coming: 0 calm .. 1 running high and rough
    setUnrest(v) { uniforms.uUnrest.value = v; },
    // t: seconds; flash: the sky's lightning (0..1.4)
    update(t, flash = 0) {
      uniforms.uSeaTime.value = t;
      uniforms.uFlash.value = flash;
      for (const m of materials) m.envMapIntensity = 1 + 3.5 * flash;
    },
  };
}
