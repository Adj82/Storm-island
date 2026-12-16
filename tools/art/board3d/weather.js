// Weathering on the tiles' stone walls (the 'cliff_rock' material every tile shares), painted per
// pixel in the shader by height and by noise, so it costs no new models and no export.
// From the top down:
//  - moss creeping over the lip of the ground, dripping down the wall in places;
//  - dark damp streaks running down from the top, where rain water runs off the ground;
//  - pale grey-green lichen patches on the dry middle of the wall;
//  - a faint pale tide mark where high water reaches;
//  - the wet band just above the sea: dark, glossy, green-black with algae, its top edge moving
//    with the waves.
// Heights are the world's: the ground is at 0, the lip at -0.035, the sea at -0.30.
import * as THREE from 'three';

export const weatherUniforms = { uWeatherTime: { value: 0 }, uWeather: { value: 1 } };

const SEA = -0.30;

export const NOISE = /* glsl */`
float wHash(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float wNoise(vec3 x) {
  vec3 i = floor(x), f = fract(x);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(mix(wHash(i), wHash(i + vec3(1, 0, 0)), f.x), mix(wHash(i + vec3(0, 1, 0)), wHash(i + vec3(1, 1, 0)), f.x), f.y),
             mix(mix(wHash(i + vec3(0, 0, 1)), wHash(i + vec3(1, 0, 1)), f.x), mix(wHash(i + vec3(0, 1, 1)), wHash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float wFbm(vec3 p) { return wNoise(p) * 0.55 + wNoise(p * 2.1 + 3.7) * 0.3 + wNoise(p * 4.7 + 9.1) * 0.15; }
`;

const patched = new WeakSet();
export function weatherCliff(mat) {
  if (patched.has(mat)) return;
  patched.add(mat);
  const prev = mat.onBeforeCompile, key = mat.customProgramCacheKey();
  mat.onBeforeCompile = function (shader, renderer) {
    prev.call(this, shader, renderer);
    Object.assign(shader.uniforms, weatherUniforms);
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', '#include <common>\nvarying vec3 vWeather;')
      .replace('#include <begin_vertex>', /* glsl */`#include <begin_vertex>
      {
        vec4 wW = vec4(transformed, 1.0);
        #ifdef USE_INSTANCING
        wW = instanceMatrix * wW;
        #endif
        vWeather = (modelMatrix * wW).xyz;
      }`);
    shader.fragmentShader = shader.fragmentShader
      .replace('#include <common>', '#include <common>\nvarying vec3 vWeather;\nuniform float uWeatherTime, uWeather;\nfloat wWet, wShade;\n' + NOISE)
      .replace('#include <color_fragment>', /* glsl */`#include <color_fragment>
      wWet = 0.0; wShade = 1.0;
      if (uWeather > 0.0) {
        vec3 p = vWeather;
        float y = p.y;
        vec3 c = diffuseColor.rgb;
        // moss over the lip, hanging down further in places
        float hang = 0.012 + 0.1 * pow(wFbm(vec3(p.x * 7.0, 0.0, p.z * 7.0)), 3.0) + 0.015 * wNoise(p * 40.0);
        float moss = smoothstep(-0.035 - hang, -0.03 - hang * 0.4, y) * smoothstep(0.5, 0.64, wFbm(p * 16.0) + 0.1);
        // damp streaks: long vertical runs (noise stretched downwards), fading towards the sea
        float run = wNoise(vec3(p.x * 34.0, y * 2.2, p.z * 34.0)) * 0.7 + wNoise(vec3(p.x * 90.0, y * 5.0, p.z * 90.0)) * 0.3;
        float streak = smoothstep(0.5, 0.8, run) * smoothstep(-0.28, -0.05, y) * (0.6 + 0.4 * wNoise(vec3(p.x * 12.0, 0.0, p.z * 12.0)));
        // lichen: small pale patches on the dry middle of the wall
        float lichen = smoothstep(0.72, 0.8, wFbm(p * 26.0 + 5.0)) * smoothstep(-0.24, -0.16, y) * (1.0 - smoothstep(-0.08, -0.02, y));
        // the wet band above the sea, its top edge lapping with the waves; a tide mark above it
        float wave = 0.012 * sin(uWeatherTime * 1.3 + p.x * 5.0 + p.z * 4.0) + 0.008 * sin(uWeatherTime * 2.1 - p.x * 9.0 + p.z * 7.0);
        float wetTop = ${SEA.toFixed(2)} + 0.05 + 0.025 * wNoise(p * 12.0) + wave;
        float wet = 1.0 - smoothstep(wetTop - 0.01, wetTop + 0.025, y);
        float algae = (1.0 - smoothstep(${SEA.toFixed(2)} + 0.005, ${SEA.toFixed(2)} + 0.035 + 0.02 * wNoise(p * 20.0), y)) * smoothstep(0.3, 0.6, wFbm(p * 30.0));
        float tide = (1.0 - smoothstep(0.0, 0.012, abs(y - (${SEA.toFixed(2)} + 0.105 + 0.01 * wNoise(p * 8.0))))) * 0.6 * smoothstep(0.3, 0.7, wNoise(p * 18.0));
        c = mix(c, c * vec3(0.38, 0.42, 0.44), streak * 0.85);
        c *= 1.0 + 0.18 * (1.0 - streak) * smoothstep(-0.25, -0.1, y);   // the dry stone between, a touch paler
        c = mix(c, vec3(0.42, 0.45, 0.38) * (0.8 + 0.4 * wNoise(p * 60.0)), lichen * 0.55);
        c = mix(c, c * 1.25 + vec3(0.03), tide);
        c = mix(c, c * 0.3, wet);
        c = mix(c, vec3(0.03, 0.055, 0.03), algae * 0.9);
        c = mix(c, vec3(0.06, 0.085, 0.035) * (0.7 + 0.6 * wNoise(p * 70.0)), moss * 0.9);
        diffuseColor.rgb = mix(diffuseColor.rgb, c, uWeather);
        if (uWeather > 1.5) diffuseColor.rgb = vec3(wet, moss, streak) + vec3(lichen, lichen, 0.0) * 0.5 + vec3(tide) * 0.5;
        wWet = max(wet, streak * 0.4) * uWeather * (1.0 - moss);
        // the sky's sheen on the stone at a low angle would wash these out: dim the light itself too
        wShade = mix(1.0, (1.0 - 0.45 * wet) * (1.0 - 0.3 * streak) * (1.0 - 0.35 * moss) * (1.0 - 0.3 * algae), min(uWeather, 1.0));
      }`)
      .replace('#include <opaque_fragment>', 'outgoingLight *= wShade;\n#include <opaque_fragment>')
      .replace('#include <roughnessmap_fragment>', '#include <roughnessmap_fragment>\nroughnessFactor = mix(roughnessFactor, 0.3, wWet);');
  };
  mat.customProgramCacheKey = () => key + '+weather';
}
