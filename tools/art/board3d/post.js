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
import { N8AOPass } from 'n8ao';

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
  composer.addPass(ao);                          // the only pass: it draws straight to the screen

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
    setSize(w, h) {
      composer.setPixelRatio(renderer.getPixelRatio());
      composer.setSize(w, h);
    },
    render(dt) { composer.render(dt); },
  };
}
