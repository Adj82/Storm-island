// The living storm sky: clouds drifting over the island with the wind, their shadows sliding
// across the moonlight; now and then the clouds part and the moon breaks through; rarely, far
// off, lightning flickers in the haze.
//
// Cloud shadows: every lit material's moonlight (the first directional light, the one casting
// shadows) is multiplied by a drifting cloud pattern in world space. Done once for all of them
// in three's light chunk; each material is handed the shared sky uniform by wrapSky(). Lanterns,
// windows, fires and the sky glow (the fill and hemisphere lights) are untouched, so a lit
// window stays as bright under a cloud. Everything is a pure function of the time, so a frozen
// ?time= gives the same sky every run.
import * as THREE from 'three';
import { wind } from './anim.js';

// x, y: the cloud pattern's drift; z: how much a cloud takes from the moonlight (0: no clouds);
// w: cloud cover (the pattern's threshold: higher, more cloud)
export const skyUniform = { value: new THREE.Vector4(0, 0, 0, 0.55) };
// every uniform handed to the lit materials by wrapSky: the cloud shadows', and the disasters'
// lasting looks (disasters.js installScars adds its own)
export const skyUniforms = { uSky: skyUniform };

const GLSL = /* glsl */`
uniform vec4 uSky;
float skyHash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float skyNoise(vec2 p) {
  vec2 i = floor(p), f = fract(p), u = f * f * (3.0 - 2.0 * f);
  return mix(mix(skyHash(i), skyHash(i + vec2(1.0, 0.0)), u.x), mix(skyHash(i + vec2(0.0, 1.0)), skyHash(i + vec2(1.0, 1.0)), u.x), u.y);
}
// 1 in the clear, down to 1 - uSky.z under the thickest cloud
float cloudShade(vec3 wp) {
  if (uSky.z <= 0.0) return 1.0;
  vec2 p = wp.xz * 0.3 + uSky.xy;
  float n = skyNoise(p) * 0.55 + skyNoise(p * 2.07 + vec2(7.1, 2.3)) * 0.3 + skyNoise(p * 4.3 + vec2(3.3, 9.1)) * 0.15;
  float clear = smoothstep(uSky.w - 0.11, uSky.w + 0.11, n);
  return 1.0 - uSky.z * (1.0 - clear);
}
`;

let installed = false;
export function installSky() {
  if (installed) return;
  installed = true;
  const hook = 'getDirectionalLightInfo( directionalLight, directLight );';
  if (!THREE.ShaderChunk.lights_fragment_begin.includes(hook)) { console.warn('sky: light chunk changed, no cloud shadows'); return; }
  THREE.ShaderChunk.lights_pars_begin += GLSL;
  // the view-space position back to the world: the view matrix's rotation is orthonormal
  THREE.ShaderChunk.lights_fragment_begin = THREE.ShaderChunk.lights_fragment_begin.replace(hook, `${hook}
		#if UNROLLED_LOOP_INDEX == 0
		directLight.color *= cloudShade( cameraPosition + transpose( mat3( viewMatrix ) ) * geometryPosition );
		#endif`);
}

// Hand the sky uniform to every lit material under [root] (once each, keeping any patch it has
// and the program it would have had).
const wrapped = new WeakSet();
export function wrapSky(root) {
  root.traverse((o) => {
    for (const m of [].concat(o.material || [])) {
      if (!m || wrapped.has(m) || m.isShaderMaterial || !(m.isMeshStandardMaterial || m.isMeshLambertMaterial || m.isMeshPhongMaterial)) continue;
      wrapped.add(m);
      const key = m.customProgramCacheKey(), prev = m.onBeforeCompile;
      m.onBeforeCompile = function (shader, renderer) { prev.call(this, shader, renderer); Object.assign(shader.uniforms, skyUniforms); };
      m.customProgramCacheKey = () => key;
    }
  });
}

const hash = (n, k = 0) => { const s = Math.sin(n * 127.1 + k * 311.7) * 43758.5453; return s - Math.floor(s); };

// The moon's clear spells: in every 50 s, one spell of ~12 s at a random moment. 0..1
function clearSpell(t) {
  const L = 50, slot = Math.floor(t / L), u = t - slot * L - hash(slot, 1) * 32;
  return THREE.MathUtils.smoothstep(u, 0, 3.5) * (1 - THREE.MathUtils.smoothstep(u, 8.5, 12));
}
// Lightning: in about one 14 s stretch in three, a strike far off: two or three quick flickers.
function lightning(t) {
  const L = 14;
  let f = 0;
  for (const slot of [Math.floor(t / L), Math.floor(t / L) - 1]) {
    if (hash(slot, 2) > 0.34) continue;
    const u = t - (slot * L + hash(slot, 3) * 10);
    if (u < 0 || u > 1.2) continue;
    for (const [at, a] of [[0, 1], [0.11, 0.55], [0.27 + hash(slot, 4) * 0.2, 0.85 * hash(slot, 5)]]) {
      if (u >= at) f += a * Math.exp(-(u - at) * 16);
    }
  }
  return Math.min(f, 1.4);
}

// opts: { clouds, lightning } (both on unless false). base(): the colour scheme's light strengths
// { moon, fill, hemi }, which the sky scales from moment to moment.
export function makeSky(scene, { moon, fill, hemi }, base, opts = {}) {
  installSky();
  const hemiSky = new THREE.Color(), flashCol = new THREE.Color(0xaab6e6), fogCol = new THREE.Color(0x070b12), fogFlash = new THREE.Color(0x1a2233);
  const moonCol = moon.color.clone(), strikeCol = new THREE.Color(0xc8d4ff), tinted = new THREE.Color();
  const api = {
    flash: 0, spell: 0,
    // set by the disasters (disasters.js): tint 0..1 darkens the sky toward tintColor, boost adds
    // a flash of their own lightning
    tint: 0, tintColor: new THREE.Color(0x6a3fa0), boost: 0,
    update(t) {
      const b = base();
      const clouds = opts.clouds !== false;
      api.spell = clouds ? clearSpell(t) : 0;
      api.flash = (opts.lightning === false ? 0 : (opts.forceFlash ?? lightning(t))) + api.boost;
      // the clouds drift downwind; in a clear spell they thin out and the moon breaks through
      // (on average the moonlight stays as the colour scheme set it: brighter in the gaps, about half
      // under a cloud)
      const d = wind.dir.value, drift = t * 0.05;
      // lightning lights the whole island for a moment, cold and pale: the walls, the roofs and
      // hard moon-side shadows (the cloud shadows vanish in the glare), the sky glow and the haze
      const f = api.flash, fk = Math.min(1, f);
      skyUniform.value.set(-d.x * drift, -d.y * drift, (clouds ? 0.55 - 0.1 * api.spell : 0) * (1 - fk), 0.5 - 0.2 * api.spell);
      moon.intensity = b.moon * (clouds ? 1.25 + 0.25 * api.spell : 1) * (1 + 3.2 * f);
      moon.color.copy(moonCol).lerp(strikeCol, fk * 0.8);
      hemi.intensity = b.hemi * (1 + 2.6 * f);
      fill.intensity = b.fill * (1 + 0.9 * f);
      hemiSky.copy(b.hemiColor).lerp(flashCol, Math.min(1, f * 0.7));
      hemi.color.copy(hemiSky);
      const k = api.tint;
      if (k > 0) {
        moon.intensity *= 1 - 0.55 * k;
        hemi.intensity *= 1 - 0.3 * k;
        fill.intensity *= 1 - 0.25 * k;
        hemi.color.lerp(api.tintColor, 0.45 * k);
      }
      const fc = fogCol.clone().lerp(fogFlash, Math.min(1, f));
      if (k > 0) fc.lerp(tinted.copy(api.tintColor).multiplyScalar(0.12), k);
      if (scene.fog) scene.fog.color.copy(fc);
      if (scene.background?.isColor) scene.background.copy(fc);
    },
  };
  return api;
}
