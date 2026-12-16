// Lit windows flicker: the fire inside each house is never quite steady. The windows are merged
// still parts (one draw for every copy), so the flicker is worked out in the shader, its phase
// from where the window stands; the halos (halos.js) use the same FLICKER_GLSL and phase, so a
// window and its halo brighten and dim together.
import { wind } from './anim.js';

// flk(t, phase) -> about -1..1: a few sines at unrelated rates, like the lantern flicker on the CPU
export const FLICKER_GLSL = /* glsl */`
float flk(float t, float p) {
  return 0.5 * sin(t * 11.3 + p) + 0.3 * sin(t * 17.9 + p * 1.7) + 0.2 * sin(t * 5.1 + p * 2.3)
       + 0.25 * sin(t * 2.3 + p * 0.7) * sin(t * 29.0 + p);
}
float flkPhase(vec3 wp) { return wp.x * 13.0 + wp.z * 7.0; }
// a hearth seen through a window: slower and gentler than a lantern flame
float hearth(float t, vec3 wp) { return 1.0 + 0.14 * flk(t * 0.55, flkPhase(wp)); }
`;

const done = new WeakSet();
export function flickerWindows(material) {
  if (done.has(material)) return;
  done.add(material);
  const prev = material.onBeforeCompile, key = material.customProgramCacheKey();
  material.onBeforeCompile = function (shader, renderer) {
    prev.call(this, shader, renderer);
    shader.uniforms.uFlkTime = wind.time;
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', '#include <common>\nvarying vec3 vFlkPos;')
      .replace('#include <begin_vertex>', `#include <begin_vertex>
        {
          mat4 fm = modelMatrix;
          #ifdef USE_INSTANCING
          fm = modelMatrix * instanceMatrix;
          #endif
          vFlkPos = (fm * vec4(transformed, 1.0)).xyz;
        }`);
    shader.fragmentShader = shader.fragmentShader
      .replace('#include <common>', `#include <common>\nvarying vec3 vFlkPos;\nuniform float uFlkTime;\n${FLICKER_GLSL}`)
      .replace('#include <emissivemap_fragment>', `#include <emissivemap_fragment>
        totalEmissiveRadiance *= hearth(uFlkTime, vFlkPos);`);
  };
  material.customProgramCacheKey = () => key + '+flk';
  material.needsUpdate = true;
}
