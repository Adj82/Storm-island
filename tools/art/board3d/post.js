// The finishing pass that makes the board read as a real place rather than a render: ambient
// occlusion (N8AO), soft shade where things meet — the foot of every wall, rock and tree, between
// the wheat, in pits and under eaves — so nothing looks pasted on the ground. (The glow round
// lights is halos.js: a screen-wide bloom also lit up the ground under every lantern.)
//
// The scene is drawn exactly as it was on the screen — tone mapped and in display colours, with
// 4x hardware antialiasing — only into an 8-bit picture first (flagged as an "XR" target, the one
// kind three.js tone maps into). So the colour schemes, the lantern pools and every tuned material
// look as before, the antialiasing stays, and it costs about what the plain screen did. A high-
// precision float picture would also work but doubles the memory traffic of the antialiasing
// (measured: ~6 ms a frame more on the laptop's Radeon 780M).
import * as THREE from 'three';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { ShaderPass } from 'three/addons/postprocessing/ShaderPass.js';
import { N8AOPass } from 'n8ao';

// The cinematic finish, after the AO (in display colours):
//  - distance blur: when the camera tilts low, what lies well beyond the point it looks at goes
//    soft, as through a real lens (by true distance, from the scene's depth: a blur by screen
//    height would make the island look like a toy model). Only far samples are taken, so a sharp
//    near edge does not smear into the blur.
//  - a gentle vignette, and a slight cool grade (cooler in the shadows than in the lit parts).
const FINISH = {
  uniforms: {
    tDiffuse: { value: null }, tDepth: { value: null }, uRes: { value: new THREE.Vector2(1, 1) },
    uNear: { value: 0.05 }, uFar: { value: 200 }, uFocus: { value: 10 }, uBlur: { value: 0 },
    uPx: { value: 7 }, uVig: { value: 0.3 }, uGrade: { value: 1 },
  },
  vertexShader: 'varying vec2 vUv; void main() { vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }',
  fragmentShader: /* glsl */`
    uniform sampler2D tDiffuse, tDepth;
    uniform vec2 uRes;
    uniform float uNear, uFar, uFocus, uBlur, uPx, uVig, uGrade;
    varying vec2 vUv;
    float dist(vec2 uv) {
      float d = texture2D(tDepth, uv).r;
      return -(uNear * uFar) / ((uFar - uNear) * d - uFar);
    }
    const vec2 DISC[12] = vec2[](vec2(-0.326, -0.406), vec2(-0.840, -0.074), vec2(-0.696, 0.457), vec2(-0.203, 0.621),
      vec2(0.962, -0.195), vec2(0.473, -0.480), vec2(0.519, 0.767), vec2(0.185, -0.893), vec2(0.507, 0.064),
      vec2(0.896, 0.412), vec2(-0.322, -0.933), vec2(-0.792, -0.598));
    void main() {
      vec3 c = texture2D(tDiffuse, vUv).rgb;
      if (uBlur > 0.0) {
        float z = dist(vUv), from = uFocus * 1.3;
        float coc = clamp((z - from) / (uFocus * 1.8), 0.0, 1.0) * uBlur;
        if (coc > 0.03) {
          vec3 acc = c; float w = 1.0;
          for (int i = 0; i < 12; i++) {
            vec2 uv = vUv + DISC[i] * coc * uPx / uRes;
            float k = smoothstep(from * 0.9, from * 1.1, dist(uv));
            acc += texture2D(tDiffuse, uv).rgb * k; w += k;
          }
          c = acc / w;
        }
      }
      float l = dot(c, vec3(0.299, 0.587, 0.114));
      c *= mix(vec3(1.0), mix(vec3(0.95, 0.99, 1.07), vec3(1.0, 0.995, 0.985), smoothstep(0.05, 0.5, l)), uGrade);
      vec2 q = (vUv - 0.5) * vec2(uRes.x / uRes.y, 1.0);
      c *= 1.0 - uVig * smoothstep(0.45, 1.15, length(q));
      gl_FragColor = vec4(c, 1.0);
    }`,
};

// How much AO each quality level can afford (the full island picks a level to hold 30 fps).
const LEVELS = {
  Full:     { ao: 'Medium', half: false },      // one tile on its own: full-resolution AO
  High:     { ao: 'Medium', half: true },
  Balanced: { ao: 'Low', half: true },
  Low:      { ao: 'Performance', half: true },
};

export function makePost(renderer, scene, camera, params) {
  const num = (k, d) => (params.has(k) ? +params.get(k) : d);
  const size = renderer.getSize(new THREE.Vector2());
  const composer = new EffectComposer(renderer);

  const ao = new N8AOPass(scene, camera, size.x, size.y);
  const beauty = ao.beautyRenderTarget;          // what the scene is drawn into
  beauty.texture.type = THREE.UnsignedByteType;
  beauty.texture.colorSpace = THREE.SRGBColorSpace;
  beauty.texture.internalFormat = 'RGBA8';       // plain bytes for both the antialiased buffer and the
                                                 // texture it resolves into (sRGB8 would not match: no picture)
  beauty.isXRRenderTarget = true;                // => tone mapped + display colours, like the screen
  beauty.samples = num('msaa', 4);               // the antialiasing the board had
  ao.autoDetectTransparency = false;             // else it finds the rain and draws the whole scene twice
  Object.assign(ao.configuration, {
    gammaCorrection: false,                      // the picture is already in display colours
    transparencyAware: false,                    // rain, leaves and glow pools need no second draw
    aoRadius: num('aoRadius', 0.06),             // world units: a tile is 2 across, a cottage ~0.2
    distanceFalloff: num('aoFall', 1.0),
    intensity: num('aoInt', 1.25),               // gentle: it darkens display colours, not light
    color: new THREE.Color(num('aoCol', 0x05070b)),   // the shade takes the night's blue, not grey
  });
  const aoOn = params.get('ao') !== '0';
  composer.addPass(ao);
  // ?finish=0: no cinematic finish (the AO then draws straight to the screen)
  const finish = params.get('finish') === '0' ? null : new ShaderPass(FINISH);
  if (finish) {
    finish.uniforms.tDepth.value = beauty.depthTexture;
    finish.uniforms.uVig.value = num('vig', 0.3);
    finish.uniforms.uGrade.value = num('cgrade', 1);
    composer.addPass(finish);
  }

  function setLevel(name) {
    const L = LEVELS[name] || LEVELS.High;
    ao.configuration.halfRes = L.half;
    ao.setQualityMode(params.get('aoQ') || L.ao);
    ao.setDisplayMode(aoOn ? (params.get('aoShow') || 'Combined') : 'No AO');   // ?ao=0: compare without
  }

  return {
    composer, ao,
    target: () => beauty,                        // shaders are readied for this (warm-up)
    setLevel,
    // the camera's state for the finish: blur 0..1 (how low the tilt is), focus = the distance to the
    // point it looks at
    setFinish(camera, blur, focus) {
      if (!finish) return;
      const u = finish.uniforms;
      u.uNear.value = camera.near; u.uFar.value = camera.far;
      u.uBlur.value = blur; u.uFocus.value = focus;
    },
    setSize(w, h) {
      composer.setPixelRatio(renderer.getPixelRatio());
      composer.setSize(w, h);
      if (finish) {
        const pr = renderer.getPixelRatio();
        finish.uniforms.uRes.value.set(w * pr, h * pr);
        finish.uniforms.uPx.value = 5.5 * pr;
      }
    },
    render(dt) { composer.render(dt); },
  };
}
