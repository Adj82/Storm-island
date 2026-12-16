// The worn cart tracks: along every edge of every tile, with a worn crossroads round every corner
// (where the Inns stand and the Passages run). A track straddles the seam between two tiles, so
// each tile carries one half of it, with one wheel rut; the neighbour carries the other.
// Painted on the ground materials in the shader, from the tile's own coordinates (the edges and
// corners) and the world's (the noise, so the two halves of a track match across the seam).
// The tiles keep their grass, pebbles and puddles off the tracks (common.py: on_track, the same
// sizes as here).
import { NOISE } from './weather.js';

const INR = Math.sqrt(3) / 2;
const TRACK_W = 0.085, CROSS_R = 0.17;          // as in common.py

const GLSL = /* glsl */`
float tHexEdge(vec2 q) {                        // the distance to the hex's true edge (circumradius 1)
  float hd = max(max(abs(q.x), abs(q.x * 0.5 + q.y * ${INR.toFixed(5)})), abs(-q.x * 0.5 + q.y * ${INR.toFixed(5)}));
  return ${INR.toFixed(5)} - hd;
}
float tCorner(vec2 q) {                         // the distance to the nearest corner
  float d = 9.0;
  for (int i = 0; i < 6; i++) {
    float a = radians(30.0 + 60.0 * float(i));
    d = min(d, length(q - vec2(cos(a), sin(a))));
  }
  return d;
}
`;

const patched = new WeakSet();
export function trackGround(mat) {
  if (patched.has(mat)) return;
  patched.add(mat);
  const prev = mat.onBeforeCompile, key = mat.customProgramCacheKey();
  mat.onBeforeCompile = function (shader, renderer) {
    prev.call(this, shader, renderer);
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', '#include <common>\nvarying vec3 vTrackLocal, vTrackWorld;')
      .replace('#include <begin_vertex>', /* glsl */`#include <begin_vertex>
      {
        vTrackLocal = position;
        vec4 wT = vec4(transformed, 1.0);
        #ifdef USE_INSTANCING
        wT = instanceMatrix * wT;
        #endif
        vTrackWorld = (modelMatrix * wT).xyz;
      }`);
    shader.fragmentShader = shader.fragmentShader
      .replace('#include <common>', '#include <common>\nvarying vec3 vTrackLocal, vTrackWorld;\nfloat tRut, tShade;\n' + NOISE + GLSL)
      .replace('#include <color_fragment>', /* glsl */`#include <color_fragment>
      {
        // the tile's own frame (Blender's x, y): three's z is Blender's -y, the hex is symmetric
        vec2 q = vec2(vTrackLocal.x, -vTrackLocal.z);
        vec3 w = vTrackWorld;
        float e = tHexEdge(q), cd = tCorner(q);
        float n = wFbm(w * 9.0), fine = wNoise(w * 55.0);
        float edgeW = ${(TRACK_W - 0.026).toFixed(3)} + 0.03 * n;
        float track = 1.0 - smoothstep(edgeW - 0.018, edgeW + 0.008, e);
        float cross = 1.0 - smoothstep(${(CROSS_R - 0.06).toFixed(3)} + 0.05 * n, ${(CROSS_R + 0.01).toFixed(3)}, cd);
        float m = max(track, cross);
        m *= smoothstep(0.3, 0.55, n * 0.55 + fine * 0.45 + m * 0.35);    // grass breaking through, patchy
        // the wheel rut on this tile's side of the seam (the crossroads is churned all over instead)
        float rutAt = 0.05 + 0.006 * (wNoise(w * 6.0) - 0.5);
        tRut = (1.0 - smoothstep(0.002, 0.008, abs(e - rutAt))) * track * (1.0 - cross) * smoothstep(0.45, 0.65, wNoise(w * 14.0) * 0.7 + fine * 0.3);
        vec3 dirt = vec3(0.35, 0.29, 0.22) * (0.7 + 0.5 * fine) * (0.85 + 0.3 * n);   // packed earth: paler than the grass
        diffuseColor.rgb = mix(diffuseColor.rgb, dirt, m * 0.8);
        diffuseColor.rgb = mix(diffuseColor.rgb, dirt * 0.45, tRut * 0.7);
        tShade = 1.0 - 0.2 * tRut;
      }`)
      .replace('#include <roughnessmap_fragment>', '#include <roughnessmap_fragment>\nroughnessFactor = mix(roughnessFactor, 0.4, tRut * 0.8);')
      .replace('#include <opaque_fragment>', 'outgoingLight *= tShade;\n#include <opaque_fragment>');
  };
  mat.customProgramCacheKey = () => key + '+track';
}
