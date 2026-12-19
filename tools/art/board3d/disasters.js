// The disasters, played out on the island: the Flood's wave rolling in from the sea and over the
// coast, the Volcano blowing and throwing lava onto the tiles round it, the Reckoning's storm
// striking each building in turn. And what each leaves behind for as long as it lasts: standing
// water or ash (the tile makes nothing), fresh silt or rich black soil glinting with gold (it makes
// double). The coming disaster shows too: the sea running higher, smoke from the crater, a violet
// sky.
//
// Light by design (laptops first):
//  - The lasting looks cost no extra draws: one small picture of the island (what lies on each
//    tile) that every lit material reads, in the same place as the sky's cloud shadows (sky.js).
//  - Everything that moves is a handful of draws, shown only while it plays: all the particles in
//    one, the wave in one, the bolts in one, the storm's clouds in one, a few shields.
//  - No new lights, no new shadows; the lightning lights the island through the sky's own flash.
//  - Battery saver: half the particles and no spray. Reduced motion (Calm table): no camera move,
//    no shaking, and quicker.
//
// The game is the source of truth: the board already shows the outcome (state message); this
// only adds movement on top, and the new looks settle in while the animation hides the change.
import * as THREE from 'three';
import { wind } from './anim.js';

const AREA = 12, RES = 256;                 // the looks picture covers -AREA/2..AREA/2 in x and z
const APOTHEM = 0.866, WALL = 0.857;        // a tile's centre to the middle of a side, to its wall face
const SEA_Y = -0.30;
const smooth = THREE.MathUtils.smoothstep;
const clamp01 = (x) => Math.min(1, Math.max(0, x));
const lin = (hex) => new THREE.Color(hex);  // sRGB hex -> the renderer's linear colour
const rand = (() => { let s = 20240611; return () => ((s = (s * 16807) % 2147483647) / 2147483647); })();
const between = (a, b) => a + (b - a) * rand();

// ---- the lasting looks, in every lit material ---------------------------------------------------
// uScar: r standing water, g ash, b rich ground (0.5 silt, 1 black soil), a: struck by the event
// now playing. uScarOn: x on, y seconds. uScarEvt: x kind (1 Flood, 2 Volcano), y seconds into it,
// zw the crater. uScarWarn: x the coming eruption's glow, yz its crater.
export const scarUniforms = {
  uScar: { value: null },
  uScarOn: { value: new THREE.Vector4(0, 0, 0, 0) },
  uScarEvt: { value: new THREE.Vector4(0, 0, 0, 0) },
  uScarWarn: { value: new THREE.Vector4(0, 0, 0, 0) },
};

const SCAR_PARS = /* glsl */`
uniform sampler2D uScar;
uniform vec4 uScarOn, uScarEvt, uScarWarn;
float scarHash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float scarNoise(vec2 p) {
  vec2 i = floor(p), f = fract(p), u = f * f * (3.0 - 2.0 * f);
  return mix(mix(scarHash(i), scarHash(i + vec2(1.0, 0.0)), u.x), mix(scarHash(i + vec2(0.0, 1.0)), scarHash(i + vec2(1.0, 1.0)), u.x), u.y);
}
// glowing cracks in the ground: 1 on a crack
float scarCracks(vec2 p) {
  float n = scarNoise(p * 6.5) + 0.35 * scarNoise(p * 17.0 + 3.1);
  return 1.0 - smoothstep(0.012, 0.05, abs(n - 0.68));
}
`;

const SCAR_CODE = /* glsl */`
if (uScarOn.x > 0.5) {
  vec3 sw = cameraPosition + transpose(mat3(viewMatrix)) * (-vViewPosition);
  vec2 suv = sw.xz / ${AREA.toFixed(1)} + 0.5;
  vec4 sc = texture2D(uScar, clamp(suv, 0.0, 1.0));
  vec3 swn = normalize(transpose(mat3(viewMatrix)) * normal);
  float sUp = smoothstep(0.3, 0.85, swn.y);
  float st = uScarOn.y;
  float reveal = 1.0, evLevel = -9.0, evFlash = 0.0, evHeat = 0.0, glint = 0.0;
  vec3 sGlow = vec3(0.0);
  if (uScarEvt.x > 0.5) {
    float et = uScarEvt.y, m = smoothstep(0.2, 0.6, sc.a);
    if (uScarEvt.x < 1.5) {
      // the Flood: the water pours over the coast (later, and less, further inland), then drains
      float dly = max(0.0, 3.6 - length(sw.xz)) * 0.45;
      float u = et - 1.75 - dly;
      float rise = smoothstep(0.0, 0.35, u), drain = smoothstep(0.9, 2.0, u);
      if (m > 0.0 && rise > 0.0) evLevel = mix(-0.08, 0.09 * (1.0 - min(0.6, dly * 0.8)), rise * (1.0 - drain));
      evFlash = m * step(0.0, u) * exp(-max(u, 0.0) * 3.0);
      reveal = mix(1.0, smoothstep(0.3, 0.5, u), m);
      glint = m * exp(-pow((dot(sw.xz, vec2(0.6, 0.8)) - (et - 3.2) * 7.0 + 4.0) * 4.0, 2.0));
    } else {
      // the Volcano: the crater's cracks open, then each tile flares as the lava lands on it
      float d = length(sw.xz - uScarEvt.zw);
      float u = et - (1.5 + 0.4 * min(d, 3.5));
      evHeat = m * step(0.0, u) * (1.6 * exp(-u * 2.2) + 0.35 * (1.0 - smoothstep(0.4, 2.4, u)));
      float crater = (1.0 - smoothstep(0.7, 0.95, d)) * smoothstep(0.0, 0.5, et) * (1.0 - smoothstep(3.0, 4.6, et));
      sGlow += vec3(1.0, 0.3, 0.04) * crater * (0.08 + 0.7 * scarCracks(sw.xz)) * (0.8 + 0.2 * sin(st * 13.0));
      reveal = mix(1.0, smoothstep(0.0, 0.15, u), m);
      glint = m * exp(-pow((dot(sw.xz, vec2(0.6, 0.8)) - (et - 3.4) * 7.0 + 4.0) * 4.0, 2.0));
    }
  }
  if (uScarWarn.x > 0.0) {
    // the coming eruption: the crater's cracks glow faintly, breathing
    float d = length(sw.xz - uScarWarn.yz);
    sGlow += vec3(1.0, 0.28, 0.04) * uScarWarn.x * (1.0 - smoothstep(0.6, 0.9, d)) * scarCracks(sw.xz) * sUp * 0.5 * (0.55 + 0.45 * sin(st * 1.7));
  }
  float water = sc.r * reveal, ash = sc.g * reveal;
  float rich = clamp(sc.b * 2.0, 0.0, 1.0) * reveal, soil = smoothstep(0.7, 0.95, sc.b) * reveal;
  // water: the ground under the level shows the water's surface (flat, dark, glossy, rippling)
  float level = water > 0.01 ? 0.028 + (scarNoise(sw.xz * 3.0) - 0.5) * 0.018 : -9.0;
  float wl = max(level, evLevel);
  if (wl > -1.0) {
    float depth = wl - sw.y;
    float under = smoothstep(0.0, 0.004, depth) * max(smoothstep(0.1, 0.35, swn.y), 1.0 - smoothstep(0.01, 0.03, depth));
    under *= 1.0 - smoothstep(0.075, 0.1, depth);
    under *= max(water, evLevel > -1.0 ? 1.0 : 0.0);
    float wet = smoothstep(0.035, 0.0, -depth) * (1.0 - under) * max(water, evLevel > -1.0 ? 1.0 : 0.0);
    vec2 rp = sw.xz * 16.0 + vec2(st * 0.6, st * 0.35);
    vec3 rn = normalize(vec3((scarNoise(rp) - scarNoise(rp + vec2(0.3, 0.0))) * 0.12, 1.0, (scarNoise(rp) - scarNoise(rp + vec2(0.0, 0.3))) * 0.12));
    material.diffuseColor = mix(material.diffuseColor * (1.0 - 0.45 * wet), vec3(0.01, 0.019, 0.023), under * 0.94);
    float fn = scarNoise(sw.xz * vec2(16.0, 5.0) + vec2(st * 1.4, -st * 0.9)) * 0.6 + scarNoise(sw.zx * 11.0 - st) * 0.4;
    float foam = evLevel > -1.0 ? under * smoothstep(0.62, 0.86, fn) * (1.0 - 0.7 * smoothstep(0.01, 0.05, depth)) : 0.0;
    material.diffuseColor += vec3(0.12, 0.13, 0.15) * foam;
    normal = normalize(mix(normal, (viewMatrix * vec4(rn, 0.0)).xyz, under));
    #ifdef STANDARD
    material.roughness = mix(material.roughness, 0.1, under * (1.0 - foam));
    material.roughness = mix(material.roughness, material.roughness * 0.6, wet);
    material.specularColor = mix(material.specularColor, vec3(0.02), under);
    #endif
  }
  // ash on everything facing up; red cracks in the ground, slowly cooling
  if (ash > 0.01) {
    float a = ash * mix(0.3, 1.0, sUp) * (0.75 + 0.35 * scarNoise(sw.xz * 5.0));
    material.diffuseColor = mix(material.diffuseColor, vec3(0.075, 0.071, 0.068), clamp(a, 0.0, 0.9));
    #ifdef STANDARD
    material.roughness = mix(material.roughness, 0.97, a);
    #endif
    sGlow += vec3(1.0, 0.22, 0.03) * ash * sUp * step(sw.y, 0.05) * scarCracks(sw.xz) * (0.09 + 0.045 * sin(st * 1.1 + sw.x * 3.0));
  }
  // rich ground: fresh silt or black soil, flecked with gold
  if (rich > 0.01) {
    float g = sUp * step(sw.y, 0.08);
    material.diffuseColor = mix(material.diffuseColor, vec3(0.085, 0.062, 0.038), rich * (1.0 - soil) * 0.55 * g);
    material.diffuseColor = mix(material.diffuseColor, vec3(0.016, 0.011, 0.008), soil * 0.75 * g);
    sGlow += vec3(0.6, 0.18, 0.02) * soil * g * 0.006 * (0.7 + 0.3 * sin(st * 0.9 + sw.z * 2.0));
    vec2 cell = floor(sw.xz * 38.0);
    float h = scarHash(cell);
    float tw = step(0.86, h) * pow(0.5 + 0.5 * sin(st * 2.2 + h * 60.0), 18.0);
    sGlow += vec3(1.0, 0.72, 0.28) * tw * rich * sUp * 0.1;
    glint *= rich;
  } else glint = 0.0;
  sGlow += vec3(0.2, 0.45, 0.7) * evFlash * 0.025 + vec3(1.0, 0.36, 0.06) * evHeat * (0.05 + 0.95 * scarCracks(sw.xz)) * 0.45 + vec3(1.0, 0.78, 0.35) * glint * sUp * 0.07;
  totalEmissiveRadiance += sGlow;
}
`;

let scarsInstalled = false;
// Before any shader is built (like installSky): every lit material gets the looks. Their uniforms
// reach each material through the sky's wrap (sky.js wrapSky), with the cloud shadows'.
export function installScars(skyUniforms) {
  if (scarsInstalled) return;
  scarsInstalled = true;
  Object.assign(skyUniforms, scarUniforms);
  THREE.ShaderChunk.lights_pars_begin += SCAR_PARS;
  THREE.ShaderChunk.lights_fragment_begin = SCAR_CODE + THREE.ShaderChunk.lights_fragment_begin;
}

// ---- particles: all of them in one draw ---------------------------------------------------------
// Premultiplied blending lets glowing (added) and smoky (covering) particles share the draw.
function makeParticles(max) {
  const g = new THREE.BufferGeometry();
  const pos = new Float32Array(max * 3), col = new Float32Array(max * 4), misc = new Float32Array(max * 3);
  g.setAttribute('position', new THREE.BufferAttribute(pos, 3).setUsage(THREE.DynamicDrawUsage));
  g.setAttribute('aCol', new THREE.BufferAttribute(col, 4).setUsage(THREE.DynamicDrawUsage));
  g.setAttribute('aMisc', new THREE.BufferAttribute(misc, 3).setUsage(THREE.DynamicDrawUsage));
  const mat = new THREE.ShaderMaterial({
    uniforms: { uScale: { value: 1000 } },
    vertexShader: /* glsl */`
      attribute vec4 aCol; attribute vec3 aMisc; uniform float uScale;
      varying vec4 vCol; varying vec2 vMisc;
      void main() {
        vec4 mv = modelViewMatrix * vec4(position, 1.0);
        gl_Position = projectionMatrix * mv;
        gl_PointSize = aMisc.x * uScale / -mv.z;
        vCol = aCol; vMisc = aMisc.yz;
      }`,
    fragmentShader: /* glsl */`
      varying vec4 vCol; varying vec2 vMisc;
      void main() {
        float d = length(gl_PointCoord - 0.5) * 2.0;
        float a = vCol.a * (1.0 - smoothstep(1.0 - vMisc.y, 1.0, d));
        if (a < 0.003) discard;
        gl_FragColor = vec4(vCol.rgb * a, a * (1.0 - vMisc.x));
      }`,
    transparent: true, depthWrite: false,
    blending: THREE.CustomBlending, blendEquation: THREE.AddEquation,
    blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor,
  });
  const pts = new THREE.Points(g, mat);
  pts.frustumCulled = false;
  pts.renderOrder = 3;
  const list = [];
  return {
    pts, list, max,
    // p: { x, y, z, vx, vy, vz, life, size: [from, to], col: [r, g, b] (linear), col2, alpha, add, soft, grav, drag, fadeIn }
    emit(p) {
      if (list.length >= max) return null;
      p.age = 0;
      p.col2 ??= p.col;
      p.grav ??= 0; p.drag ??= 0; p.add ??= 0; p.soft ??= 0.6; p.fadeIn ??= 0.08;
      list.push(p);
      return p;
    },
    update(dt, scale) {
      let n = 0;
      for (let i = 0; i < list.length; i++) {
        const p = list[i];
        p.age += dt;
        if (p.age >= p.life) continue;
        if (p.path) p.path(p);
        else {
          p.vy += p.grav * dt;
          const k = Math.exp(-p.drag * dt);
          p.vx *= k; p.vy *= k; p.vz *= k;
          p.x += p.vx * dt; p.y += p.vy * dt; p.z += p.vz * dt;
          if (p.floor != null && p.y < p.floor) { p.y = p.floor; p.vy *= -0.25; p.vx *= 0.5; p.vz *= 0.5; }
        }
        const u = p.age / p.life;
        const a = p.alpha * Math.min(1, p.age / p.fadeIn) * (p.curve ? p.curve(u) : (1 - u));
        pos[n * 3] = p.x; pos[n * 3 + 1] = p.y; pos[n * 3 + 2] = p.z;
        col[n * 4] = p.col[0] + (p.col2[0] - p.col[0]) * u;
        col[n * 4 + 1] = p.col[1] + (p.col2[1] - p.col[1]) * u;
        col[n * 4 + 2] = p.col[2] + (p.col2[2] - p.col[2]) * u;
        col[n * 4 + 3] = a;
        misc[n * 3] = p.size[0] + (p.size[1] - p.size[0]) * u;
        misc[n * 3 + 1] = p.add; misc[n * 3 + 2] = p.soft;
        list[n] = p;
        n++;
      }
      list.length = n;
      g.setDrawRange(0, n);
      g.attributes.position.needsUpdate = g.attributes.aCol.needsUpdate = g.attributes.aMisc.needsUpdate = true;
      mat.uniforms.uScale.value = scale;
      return n;
    },
  };
}

// ---- the Flood's wave: a ring of sea rising round the island and rolling in ---------------------
// Each vertex knows its angle round the island and the coast's distance at that angle, so the
// crest reaches every wall at the same moment.
function makeWave(SEG = 180, ACROSS = 26) {
  const n = (SEG + 1) * (ACROSS + 1);
  const ang = new Float32Array(n), across = new Float32Array(n), coast = new Float32Array(n);
  const idx = [];
  for (let i = 0; i <= SEG; i++) for (let j = 0; j <= ACROSS; j++) {
    const k = i * (ACROSS + 1) + j;
    ang[k] = (i / SEG) * Math.PI * 2;
    across[k] = (j / ACROSS) * 2 - 1;
    coast[k] = 4;
    if (i < SEG && j < ACROSS) { const a = k, b = k + ACROSS + 1; idx.push(a, b, a + 1, b, b + 1, a + 1); }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(n * 3), 3));
  g.setAttribute('aAng', new THREE.BufferAttribute(ang, 1));
  g.setAttribute('aAcross', new THREE.BufferAttribute(across, 1));
  g.setAttribute('aCoast', new THREE.BufferAttribute(coast, 1));
  g.setIndex(idx);
  const uniforms = {
    uDist: { value: 5 }, uHeight: { value: 0 }, uAlpha: { value: 0 }, uTime: { value: 0 }, uFlash: { value: 0 }, uBreak: { value: 0 },
    uLight: { value: new THREE.Vector3(0.4, 0.75, 0.5).normalize() },
  };
  const mat = new THREE.ShaderMaterial({
    uniforms,
    vertexShader: /* glsl */`
      attribute float aAng, aAcross, aCoast;
      uniform float uDist, uHeight, uTime;
      varying float vProf, vAcross, vAng; varying vec3 vN, vW;
      // the crest's profile across the band: a steep face toward the island, a long back
      float prof(float v) {
        float p = v < -0.55 ? smoothstep(-1.0, -0.55, v) : 1.0 - smoothstep(-0.55, 1.0, v);
        return p * p * (3.0 - 2.0 * p);
      }
      float H(float v) { return uHeight * prof(v) * (0.85 + 0.15 * sin(aAng * 9.0 + uTime * 2.3) * sin(aAng * 4.0 - uTime)); }
      void main() {
        float w = 0.45 + 0.35 * uHeight;
        float r = aCoast + uDist + aAcross * w;
        float y = ${SEA_Y.toFixed(2)} + H(aAcross);
        float dv = 0.02;
        float slope = (H(aAcross + dv) - H(aAcross - dv)) / (2.0 * dv * w);
        vec2 dir = vec2(cos(aAng), sin(aAng));
        vN = normalize(vec3(-slope * dir.x, 1.0, -slope * dir.y));
        vec3 p = vec3(dir.x * r, y, dir.y * r);
        vW = p; vProf = prof(aAcross); vAcross = aAcross; vAng = aAng;
        gl_Position = projectionMatrix * viewMatrix * vec4(p, 1.0);
      }`,
    fragmentShader: /* glsl */`
      uniform float uAlpha, uTime, uFlash, uHeight, uBreak; uniform vec3 uLight;
      varying float vProf, vAcross, vAng; varying vec3 vN, vW;
      float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
      float nz(vec2 p) { vec2 i = floor(p), f = fract(p), u = f * f * (3.0 - 2.0 * f);
        return mix(mix(h(i), h(i + vec2(1, 0)), u.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), u.x), u.y); }
      void main() {
        vec3 n = normalize(vN);
        vec3 v = normalize(cameraPosition - vW);
        float diff = max(dot(n, uLight), 0.0);
        float fres = pow(1.0 - max(dot(n, v), 0.0), 3.0);
        float spec = pow(max(dot(reflect(-uLight, n), v), 0.0), 40.0);
        // dark water, glassy green-blue where the crest thins, foam along the top and the face
        vec3 deep = vec3(0.003, 0.009, 0.012), glass = vec3(0.012, 0.05, 0.055);
        vec3 c = mix(deep, glass, smoothstep(0.55, 1.0, vProf) * smoothstep(0.3, -0.5, vAcross));
        // foam: streaks along the crest, and over the whole face once it breaks
        float fn = nz(vec2(vAng * 110.0, vAcross * 3.0 - uTime * 2.0)) * 0.65 + nz(vec2(vAng * 260.0, vAcross * 9.0 + uTime)) * 0.35;
        float cap = smoothstep(0.84, 0.98, vProf) * smoothstep(0.42, 0.68, fn);
        float wn = nz(vW.xz * 7.0 + uTime * 1.5) * 0.6 + nz(vW.xz * 17.0 - uTime * 2.0) * 0.4;
        float white = smoothstep(-1.0, -0.3, vAcross) * smoothstep(0.42, 0.7, wn + 0.2 * vProf) * uBreak;
        float foam = clamp((cap + white) * smoothstep(0.1, 0.3, uHeight + uBreak), 0.0, 1.0);
        c = c * (0.3 + 0.7 * diff) + vec3(0.045, 0.06, 0.085) * fres + vec3(0.55, 0.6, 0.7) * spec * 0.5;
        c = mix(c, vec3(0.26, 0.29, 0.32) * (0.45 + 0.55 * diff), foam);
        c *= 1.0 + 2.5 * uFlash;
        float a = uAlpha * smoothstep(0.0, 0.1, vProf) * (0.9 + 0.1 * foam);
        gl_FragColor = vec4(c, a);
      }`,
    transparent: true, depthWrite: false, side: THREE.DoubleSide,
  });
  const mesh = new THREE.Mesh(g, mat);
  mesh.frustumCulled = false;
  mesh.renderOrder = 2;
  return { mesh, uniforms, setCoast(fn) { for (let k = 0; k < n; k++) coast[k] = fn(ang[k]); g.attributes.aCoast.needsUpdate = true; } };
}

// ---- the Reckoning's sky: a wheel of storm cloud turning round the island -----------------------
function makeStormRing() {
  const g = new THREE.RingGeometry(4.6, 22, 96, 6).rotateX(-Math.PI / 2);
  const uniforms = { uAlpha: { value: 0 }, uRot: { value: 0 }, uFlash: { value: 0 }, uTime: { value: 0 } };
  const mat = new THREE.ShaderMaterial({
    uniforms,
    vertexShader: /* glsl */`
      varying vec2 vP;
      void main() { vP = position.xz; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }`,
    fragmentShader: /* glsl */`
      uniform float uAlpha, uRot, uFlash, uTime; varying vec2 vP;
      float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
      float nz(vec2 p) { vec2 i = floor(p), f = fract(p), u = f * f * (3.0 - 2.0 * f);
        return mix(mix(h(i), h(i + vec2(1, 0)), u.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), u.x), u.y); }
      void main() {
        float r = length(vP);
        // turned more near the eye: the clouds spiral in
        float a = uRot + 2.2 / (0.4 + r * 0.25);
        vec2 p = mat2(cos(a), -sin(a), sin(a), cos(a)) * vP * 0.32;
        float n = nz(p) * 0.6 + nz(p * 2.3 + vec2(4.1, 1.7) + uTime * 0.05) * 0.4;
        float dens = smoothstep(0.32, 0.78, n) * smoothstep(4.6, 6.8, r) * (1.0 - smoothstep(13.0, 22.0, r));
        vec3 c = mix(vec3(0.008, 0.007, 0.012), vec3(0.035, 0.026, 0.05), n) * (1.0 + 2.5 * uFlash * n);
        gl_FragColor = vec4(c, dens * uAlpha);
      }`,
    transparent: true, depthWrite: false,
  });
  const mesh = new THREE.Mesh(g, mat);
  mesh.position.y = 0.42;
  mesh.renderOrder = 4;
  return { mesh, uniforms };
}

// ---- lightning bolts: jagged ribbons facing the camera, all in one draw -------------------------
function makeBolts(MAXSEG = 400) {
  const pos = new Float32Array(MAXSEG * 4 * 3), col = new Float32Array(MAXSEG * 4 * 3), across = new Float32Array(MAXSEG * 4), idx = [];
  for (let s = 0; s < MAXSEG; s++) { const a = s * 4; idx.push(a, a + 1, a + 2, a + 1, a + 3, a + 2); across.set([-1, 1, -1, 1], a); }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.BufferAttribute(pos, 3).setUsage(THREE.DynamicDrawUsage));
  g.setAttribute('color', new THREE.BufferAttribute(col, 3).setUsage(THREE.DynamicDrawUsage));
  g.setAttribute('aAcross', new THREE.BufferAttribute(across, 1));
  g.setIndex(idx);
  const mat = new THREE.ShaderMaterial({
    vertexShader: /* glsl */`
      attribute vec3 color; attribute float aAcross; varying vec3 vC; varying float vX;
      void main() { vC = color; vX = aAcross; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }`,
    fragmentShader: /* glsl */`
      varying vec3 vC; varying float vX;
      void main() { float k = 1.0 - abs(vX); gl_FragColor = vec4(vC * k * k, 1.0); }`,
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, side: THREE.DoubleSide });
  const mesh = new THREE.Mesh(g, mat);
  mesh.frustumCulled = false;
  mesh.renderOrder = 6;
  const a = new THREE.Vector3(), b = new THREE.Vector3(), d = new THREE.Vector3(), side = new THREE.Vector3(), eye = new THREE.Vector3();
  let segs = 0;
  return {
    mesh,
    begin() { segs = 0; },
    // a path of points, drawn [width] wide in colour [c] (already scaled by its strength)
    path(pts, width, c, camPos) {
      for (let i = 0; i + 1 < pts.length && segs < MAXSEG; i++) {
        a.copy(pts[i]); b.copy(pts[i + 1]);
        d.subVectors(b, a);
        eye.copy(camPos).sub(a);
        side.crossVectors(d, eye).normalize().multiplyScalar(width * (1 - 0.5 * i / pts.length));
        const o = segs * 12;
        pos.set([a.x - side.x, a.y - side.y, a.z - side.z, a.x + side.x, a.y + side.y, a.z + side.z,
          b.x - side.x, b.y - side.y, b.z - side.z, b.x + side.x, b.y + side.y, b.z + side.z], o);
        for (let k = 0; k < 4; k++) col.set(c, o + k * 3);
        segs++;
      }
    },
    end() {
      g.setDrawRange(0, segs * 6);
      g.attributes.position.needsUpdate = g.attributes.color.needsUpdate = true;
      mesh.visible = segs > 0;
    },
  };
}
// a bolt's jagged path from the sky down to [to]
function boltPath(to, seed) {
  let s = seed * 9301 + 49297;
  const r = () => ((s = (s * 16807) % 2147483647) / 2147483647) - 0.5;
  const top = new THREE.Vector3(to.x + r() * 2.5, 6.5, to.z + r() * 2.5);
  let pts = [top, to.clone()];
  for (let pass = 0, amp = 0.9; pass < 4; pass++, amp *= 0.52) {
    const out = [pts[0]];
    for (let i = 1; i < pts.length; i++) {
      const m = pts[i - 1].clone().lerp(pts[i], 0.5);
      m.x += r() * amp; m.z += r() * amp; m.y += r() * amp * 0.3;
      out.push(m, pts[i]);
    }
    pts = out;
  }
  // a branch or two off the upper half
  const branches = [];
  for (let k = 0; k < 2; k++) {
    const i = 2 + Math.floor((r() + 0.5) * pts.length * 0.4);
    const from = pts[i], br = [from.clone()];
    const dir = new THREE.Vector3(r(), -0.8, r()).normalize();
    for (let j = 1; j < 5; j++) br.push(br[j - 1].clone().addScaledVector(dir, 0.35).add(new THREE.Vector3(r() * 0.25, 0, r() * 0.25)));
    branches.push(br);
  }
  return { main: pts, branches };
}

// ---- the Reckoning's shields: a dome of light over a building it cannot touch ------------------
function makeShield() {
  const g = new THREE.SphereGeometry(1, 28, 12, 0, Math.PI * 2, 0, Math.PI / 2);
  const mat = new THREE.ShaderMaterial({
    uniforms: { uColor: { value: new THREE.Color() }, uA: { value: 0 }, uRip: { value: 0 } },
    vertexShader: /* glsl */`
      varying vec3 vN, vV; varying float vY;
      void main() {
        vec4 w = modelMatrix * vec4(position, 1.0);
        vN = normalize(mat3(modelMatrix) * normal); vV = normalize(cameraPosition - w.xyz); vY = position.y;
        gl_Position = projectionMatrix * viewMatrix * w;
      }`,
    fragmentShader: /* glsl */`
      uniform vec3 uColor; uniform float uA, uRip; varying vec3 vN, vV; varying float vY;
      void main() {
        float rim = pow(1.0 - abs(dot(normalize(vN), normalize(vV))), 2.2);
        float ring = exp(-pow((1.0 - vY - uRip) * 9.0, 2.0));      // a ripple running down from the top
        gl_FragColor = vec4(uColor * (0.15 + rim * 1.2 + ring * 1.4) * uA, 1.0);
      }`,
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, side: THREE.DoubleSide,
  });
  const mesh = new THREE.Mesh(g, mat);
  mesh.visible = false;
  mesh.renderOrder = 7;
  return mesh;
}

const GOLD = 0xffcf5a, WARD = 0x9fd8ff;

// ---- the director ---------------------------------------------------------------------------------
// opts: { sky, seaFx, sea } (any may be null). hooks (set by the viewer): camera(on, plan),
// pose(key, matrix | null), ruin(key), done(kind), sound(cues): the sounds to play, [{ name, at
// (seconds from now), volume }], the same as the game's (board_fx.dart soundsTo).
export function makeDisasters(scene, { sky = null, seaFx = null, sea = null } = {}) {
  const root = new THREE.Group();
  root.name = 'disasters';
  scene.add(root);
  const parts = makeParticles(1600), wave = makeWave(), storm = makeStormRing(), bolts = makeBolts();
  const shields = Array.from({ length: 6 }, makeShield);
  root.add(parts.pts, wave.mesh, storm.mesh, bolts.mesh, ...shields);

  // the looks picture: which tile each texel is on, and what each tile shows
  const data = new Uint8Array(RES * RES * 4);
  const tex = new THREE.DataTexture(data, RES, RES, THREE.RGBAFormat);
  tex.magFilter = tex.minFilter = THREE.LinearFilter;
  tex.needsUpdate = true;
  scarUniforms.uScar.value = tex;
  let tiles = [], texelTile = new Int16Array(RES * RES).fill(-1), byKey = new Map();
  let looks = new Map(), lookSig = '', struck = new Set(), struckSig = '';
  let coastAt = () => 4;

  const api = {
    hooks: { camera() {}, pose() {}, ruin() {}, done() {}, sound() {} },
    saver: false, calm: false,
    timeScale: 1,                    // slower, for checking frames (?fxSpeed=0.25)
    freeze: null,                    // seconds: hold the disaster at that moment (checks)
    // the island's tiles: [{ key: 'q,r', x, z }]
    setTiles(list) {
      tiles = list;
      byKey = new Map(list.map((t, i) => [t.key, i]));
      texelTile.fill(-1);
      for (let j = 0; j < RES; j++) for (let i = 0; i < RES; i++) {
        const x = ((i + 0.5) / RES - 0.5) * AREA, z = ((j + 0.5) / RES - 0.5) * AREA;
        for (let k = 0; k < list.length; k++) {
          const px = x - list[k].x, pz = z - list[k].z;
          let inside = true;
          for (let s = 0; s < 6 && inside; s++) { const a = s * Math.PI / 3; if (px * Math.cos(a) + pz * Math.sin(a) > APOTHEM) inside = false; }
          if (inside) { texelTile[j * RES + i] = k; break; }
        }
      }
      // the coast's distance from the middle at each angle (the walls' faces), a little smoothed
      const N = 360, prof = new Float32Array(N);
      for (let s = 0; s < N; s++) {
        const a = s / N * Math.PI * 2, cx = Math.cos(a), cz = Math.sin(a);
        let r = 0;
        for (let d = 0.5; d < 7; d += 0.01) {
          const x = cx * d, z = cz * d;
          if (list.some((t) => { const px = x - t.x, pz = z - t.z; for (let q = 0; q < 6; q++) { const b = q * Math.PI / 3; if (px * Math.cos(b) + pz * Math.sin(b) > WALL) return false; } return true; })) r = d;
        }
        prof[s] = r;
      }
      const sm = new Float32Array(N);
      for (let s = 0; s < N; s++) { let m = 0; for (let k = -6; k <= 6; k++) m += prof[(s + k + N) % N]; sm[s] = Math.max(prof[s] - 0.05, m / 13); }
      coastAt = (a) => { const f = ((a / (Math.PI * 2)) % 1 + 1) % 1 * N; const i = Math.floor(f) % N; return sm[i] + (sm[(i + 1) % N] - sm[i]) * (f - Math.floor(f)); };
      wave.setCoast(coastAt);
      lookSig = struckSig = '#';
      write();
    },
    // what lies on each tile now: [{ key, cause: 'flood' | 'volcano', x: 0 | 2 }]
    setLooks(list) {
      looks = new Map(list.filter((l) => l.x !== 1 && (l.cause === 'flood' || l.cause === 'volcano')).map((l) => [l.key, l]));
      write();
    },
    // the coming disaster: null, or { kind, crater: { x, z } | null }
    setWarning(w) { warn = w; },
    // play a disaster: { kind: 'flood', tiles: [keys] } | { kind: 'volcano', tiles: [keys], crater: { x, y, z } }
    //   | { kind: 'reckoning', hits: [{ key, x, y, z, what: 'fall' | 'crumble' | 'ward' | 'home' }] }
    play(ev) {
      if (seq) finish();
      const now = performance.now() / 1000;
      seq = { ...ev, t0: now, speed: (api.calm ? 1.45 : 1) * api.timeScale, fired: new Set(), end: ev.kind === 'flood' ? 4.8 : 4.9 };
      if (ev.kind !== 'reckoning') { struck = new Set(ev.tiles); write(); }
      if (ev.kind === 'reckoning') setupReckoning(seq);
      if (ev.kind === 'volcano') setupVolcano(seq);
      if (!api.calm) api.hooks.camera(true, plan(seq));
      api.hooks.sound(cues(seq).map((c) => ({ ...c, at: c.at / seq.speed })));
      return seq.end / seq.speed;
    },
    running: () => !!seq,
    // the shaking of the camera this frame (added to its position)
    shake: new THREE.Vector3(),
    // the shaders ready before the first frame: everything shown once for renderer.compile
    setCompiling(on) {
      for (const o of [parts.pts, wave.mesh, storm.mesh, bolts.mesh, ...shields]) o.visible = on || o.userData.on === true;
      if (on) { scarUniforms.uScarOn.value.x = 1; scarUniforms.uScarEvt.value.x = 2; scarUniforms.uScarWarn.value.x = 0.5; }
      else { scarUniforms.uScarEvt.value.x = 0; }
    },
    update(camera, pxPerUnit) {
      const now = performance.now() / 1000;
      const dt = Math.min(0.1, Math.max(0, now - (lastNow || now)));
      lastNow = now;
      api.shake.set(0, 0, 0);
      let tint = 0, tintCol = null, boost = 0, stormA = 0, unrest = 0;
      // the coming disaster's hints
      const wk = warn?.kind;
      if (wk === 'flood') unrest = 1;
      if (wk === 'reckoning') {
        // a violet sky, cloud beginning to turn, and now and then far-off lightning
        tint = 0.5; tintCol = VIOLET; stormA = 0.6;
        const p = now % 6.5;
        boost = p < 0.08 ? 0.22 : p > 0.18 && p < 0.3 ? 0.12 : 0;
      }
      warnLevel += ((wk === 'volcano' && warn.crater ? 1 : 0) - warnLevel) * Math.min(1, dt * 1.5);
      scarUniforms.uScarWarn.value.set(warnLevel, warn?.crater?.x ?? 0, warn?.crater?.z ?? 0, 0);
      if (wk === 'volcano' && warn.crater && !seq) wisp(warn.crater, dt);
      seaUnrest += (unrest - seaUnrest) * Math.min(1, dt * 0.8);
      if (seaFx?.setUnrest) seaFx.setUnrest(seaUnrest);
      if (sea) sea.position.y = SEA_Y + 0.035 * seaUnrest;
      // the disaster playing
      let evKind = 0, evT = 0;
      if (seq) {
        const t = api.freeze ?? (now - seq.t0) * seq.speed;     // freeze: a still moment, for checks
        const step = seq.kind === 'flood' ? stepFlood : seq.kind === 'volcano' ? stepVolcano : stepReckoning;
        const out = step(seq, t, dt * seq.speed, camera);
        tint = Math.max(tint, out.tint ?? 0); if (out.tintCol) tintCol = out.tintCol;
        boost = Math.max(boost, out.boost ?? 0); stormA = Math.max(stormA, out.storm ?? 0);
        evKind = seq.kind === 'flood' ? 1 : seq.kind === 'volcano' ? 2 : 0; evT = t;
        if (t >= seq.end) finish();
      }
      if (sky) { sky.tint = tint; if (tintCol) sky.tintColor = tintCol; sky.boost = boost; }
      // the storm's clouds
      stormNow += (stormA - stormNow) * Math.min(1, dt * 1.6);
      storm.mesh.visible = storm.mesh.userData.on = stormNow > 0.005;
      storm.uniforms.uAlpha.value = stormNow;
      storm.uniforms.uRot.value -= dt * (0.04 + 0.2 * stormNow);
      storm.uniforms.uTime.value = now % 1000;
      storm.uniforms.uFlash.value = Math.min(1, boost + (sky ? sky.flash * 0.3 : 0));
      // the looks' uniforms
      const on = looks.size > 0 || evKind > 0 || warnLevel > 0.01;
      scarUniforms.uScarOn.value.set(on ? 1 : 0, now % 1000, 0, 0);
      scarUniforms.uScarEvt.value.set(evKind, evT, seq?.crater?.x ?? 0, seq?.crater?.z ?? 0);
      // the particles
      const n = parts.update(dt * api.timeScale, pxPerUnit);
      parts.pts.visible = parts.pts.userData.on = n > 0;
      return seq ? 'busy' : n > 0 || stormNow > 0.005 ? 'settling' : 'idle';
    },
  };

  const VIOLET = lin(0x6a3fa0), FLOODSKY = lin(0x3a5a78), ASHSKY = lin(0x6a3a22);
  let seq = null, warn = null, lastNow = 0, warnLevel = 0, seaUnrest = 0, stormNow = 0;
  const camShake = (amp, t) => { if (api.calm) return; api.shake.set(Math.sin(t * 61) * amp, Math.sin(t * 47 + 1) * amp * 0.6, Math.sin(t * 53 + 2) * amp); };
  const F = (k) => Math.max(1, Math.round(k * (api.saver ? 0.5 : 1)));   // particle counts

  function write() {
    const sig = [...looks.values()].map((l) => l.key + l.cause + l.x).sort().join() + '|';
    const sSig = [...struck].sort().join();
    if (sig === lookSig && sSig === struckSig) return;
    lookSig = sig; struckSig = sSig;
    const per = tiles.map((t) => {
      const l = looks.get(t.key);
      const water = l && l.cause === 'flood' && l.x === 0 ? 255 : 0;
      const ash = l && l.cause === 'volcano' && l.x === 0 ? 255 : 0;
      const rich = l && l.x === 2 ? (l.cause === 'volcano' ? 255 : 128) : 0;
      return [water, ash, rich, struck.has(t.key) ? 255 : 0];
    });
    for (let i = 0; i < RES * RES; i++) {
      const k = texelTile[i], v = k >= 0 ? per[k] : null;
      data[i * 4] = v ? v[0] : 0; data[i * 4 + 1] = v ? v[1] : 0; data[i * 4 + 2] = v ? v[2] : 0; data[i * 4 + 3] = v ? v[3] : 0;
    }
    tex.needsUpdate = true;
  }

  function finish() {
    const s = seq;
    seq = null;
    struck = new Set(); write();
    wave.mesh.visible = wave.mesh.userData.on = false;
    bolts.begin(); bolts.end(); bolts.mesh.userData.on = false;
    for (const m of shields) { m.visible = m.userData.on = false; }
    if (sky) { sky.boost = 0; }
    api.hooks.camera(false);
    api.hooks.done(s.kind);
  }

  // the sounds, at the moments the animation reaches (as the game's: board_fx.dart soundsTo)
  function cues(s) {
    const out = [], cue = (name, at, volume = 0.8) => out.push({ name, at, volume });
    if (s.kind === 'flood') cue('isles_flood', 0, 0.85);
    if (s.kind === 'volcano') {
      cue('isles_volcano', 0, 0.85);
      let last = -1, n = 0;                              // tiles landing together: one thud; a few at most
      for (const land of s.bombs.map((b) => b.land).sort((a, b) => a - b)) {
        if (land - last < 0.3 || n >= 4) continue;
        cue('isles_lava', land, 0.7 - 0.08 * n); last = land; n++;
      }
    }
    if (s.kind === 'reckoning') {
      cue('isles_storm', 0, 0.7);
      const real = s.hits.filter((h) => h.what !== 'sea'), loud = real.length > 6 ? 0.55 : 0.75;
      s.hits.forEach((h, i) => {
        if (h.what === 'sea') { cue(i % 2 ? 'isles_strike2' : 'isles_strike', h.at, 0.45 - 0.05 * i); return; }
        const shielded = h.what === 'ward' || h.what === 'home';
        cue(shielded ? 'isles_shield' : i % 2 ? 'isles_strike2' : 'isles_strike', h.at, loud * (0.85 + 0.15 * ((i * 7) % 3) / 2));
      });
      const falls = s.hits.filter((h) => h.what === 'fall').map((h) => h.at);
      if (falls.length) {
        cue('isles_ruin', falls[0] + 0.1, 0.6);
        if (falls[falls.length - 1] - falls[0] > 1.0) cue('isles_ruin', falls[falls.length - 1] + 0.1, 0.5);
      }
    }
    return out;
  }

  // where the camera goes: the whole island for the Flood and the Reckoning, the crater's side for the Volcano
  function plan(s) {
    if (s.kind === 'volcano') return { kind: s.kind, focus: new THREE.Vector3(s.crater.x * 0.7, 0, s.crater.z * 0.7), pull: 1, frame: 0.72 };
    return { kind: s.kind, focus: new THREE.Vector3(0, 0, 0), pull: s.kind === 'reckoning' ? 1.16 : 1.12, higher: s.kind === 'reckoning' ? 8 : 0 };
  }
  const tilePos = (key) => { const i = byKey.get(key); return i == null ? null : tiles[i]; };

  // ---- the Flood ----
  function stepFlood(s, t, dt, camera) {
    s.end = 4.8;
    const out = { tint: 0.5 * smooth(t, 0, 0.6) * (1 - smooth(t, 3.6, 4.6)), tintCol: FLOODSKY };
    // the wave: far out and low, rising as it nears the coast and rushing in; it breaks over the walls
    const k = clamp01((t - 0.45) / 1.3);
    const dist = t < 1.75 ? 6.2 * (1 - Math.pow(k, 1.7)) : -0.3 * smooth(t, 1.75, 2.2);
    const height = t < 1.75 ? 0.1 + 0.46 * Math.pow(k, 1.4) : 0.56 * (1 - smooth(t, 1.75, 2.15));
    const alpha = smooth(t, 0.45, 0.8) * (1 - smooth(t, 2.0, 2.35));
    wave.mesh.visible = wave.mesh.userData.on = alpha > 0;
    wave.uniforms.uDist.value = dist; wave.uniforms.uHeight.value = height; wave.uniforms.uAlpha.value = alpha;
    wave.uniforms.uTime.value = t; wave.uniforms.uFlash.value = sky ? sky.flash : 0;
    wave.uniforms.uBreak.value = smooth(t, 1.5, 1.85);
    // the spray as it breaks, all round the coast
    if (once(s, 'spray', t >= 1.7)) {
      if (!api.saver) for (let i = 0; i < 150; i++) {
        const a = rand() * Math.PI * 2, r = coastAt(a) + between(-0.05, 0.12);
        const up = between(1.1, 2.2), out_ = between(-0.5, 0.25);
        parts.emit({ x: Math.cos(a) * r, y: between(-0.1, 0.05), z: Math.sin(a) * r, vx: Math.cos(a) * out_, vy: up, vz: Math.sin(a) * out_,
          life: between(0.8, 1.3), size: [between(0.05, 0.1), between(0.18, 0.32)], col: [0.32, 0.36, 0.4], col2: [0.16, 0.19, 0.22],
          alpha: 0.5, soft: 0.8, grav: -3.2, drag: 0.6 });
      }
      for (let i = 0; i < F(60); i++) {             // a low mist hanging over the walls
        const a = rand() * Math.PI * 2, r = coastAt(a) + between(-0.2, 0.2);
        parts.emit({ x: Math.cos(a) * r, y: between(0.0, 0.15), z: Math.sin(a) * r, vx: 0, vy: between(0.05, 0.2), vz: 0,
          life: between(1.4, 2.2), size: [0.3, 0.7], col: [0.12, 0.14, 0.17], alpha: 0.32, soft: 1, fadeIn: 0.3, drag: 1 });
      }
    }
    // the inland surge, where the Totem drew it (a tile off the coast)
    for (const key of s.tiles) {
      const p = tilePos(key);
      if (!p || Math.hypot(p.x, p.z) > 3.2 || !once(s, 'surge' + key, t >= 1.95 + (3.3 - Math.hypot(p.x, p.z)) * 0.35)) continue;
      for (let i = 0; i < F(40); i++) {
        const a = rand() * Math.PI * 2, r = between(0, 0.7);
        parts.emit({ x: p.x + Math.cos(a) * r, y: 0.05, z: p.z + Math.sin(a) * r, vx: Math.cos(a) * 0.3, vy: between(0.5, 1.0), vz: Math.sin(a) * 0.3,
          life: between(0.6, 1.0), size: [0.05, 0.16], col: [0.3, 0.34, 0.38], alpha: 0.45, soft: 0.8, grav: -3, drag: 0.8 });
      }
    }
    // the water draining off the land: streams pouring over the walls into the sea
    if (t > 2.7 && t < 3.9) {
      s.acc = (s.acc || 0) + dt * F(90);
      for (; s.acc >= 1; s.acc--) {
        const a = rand() * Math.PI * 2, r = coastAt(a) - 0.02;
        parts.emit({ x: Math.cos(a) * r, y: 0.03, z: Math.sin(a) * r, vx: Math.cos(a) * between(0.15, 0.35), vy: 0.05, vz: Math.sin(a) * between(0.15, 0.35),
          life: between(0.45, 0.7), size: [0.035, 0.07], col: [0.28, 0.32, 0.36], alpha: 0.55, soft: 0.6, grav: -2.6 });
      }
    }
    return out;
  }

  // ---- the Volcano ----
  function setupVolcano(s) {
    const c = s.crater;
    s.bombs = s.tiles.map((key) => tilePos(key)).filter((p) => p && Math.hypot(p.x - c.x, p.z - c.z) > 0.3).map((p) => {
      const d = Math.hypot(p.x - c.x, p.z - c.z), land = 1.5 + 0.4 * Math.min(d, 3.5), flight = 0.85 + 0.08 * d;
      return { to: { x: p.x + between(-0.15, 0.15), y: 0.05, z: p.z + between(-0.15, 0.15) }, land, launch: land - flight, flight, h: 1.0 + 0.3 * d };
    });
  }
  function stepVolcano(s, t, dt) {
    s.end = 4.9;
    const c = s.crater, out = { tint: 0.4 * smooth(t, 0, 0.6) * (1 - smooth(t, 3.6, 4.6)), tintCol: ASHSKY };
    // the ground shakes as it builds, and as it blows
    camShake(0.012 * smooth(t, 0.1, 0.6) * (1 - smooth(t, 1.6, 2.4)) + 0.02 * Math.exp(-Math.max(0, t - 0.6) * 4) * (t > 0.6 ? 1 : 0), t);
    if (t > 0.6 && t < 1.9) {                         // the fountain
      s.lava = (s.lava || 0) + dt * F(150);
      for (; s.lava >= 1; s.lava--) {
        const a = rand() * Math.PI * 2, sp = between(0, 0.55);
        parts.emit({ x: c.x + between(-0.05, 0.05), y: c.y + 0.05, z: c.z + between(-0.05, 0.05), vx: Math.cos(a) * sp, vy: between(2.4, 3.6), vz: Math.sin(a) * sp,
          life: between(0.9, 1.3), size: [between(0.07, 0.12), 0.03], col: [4.0, 2.4, 0.7], col2: [1.6, 0.25, 0.04], alpha: 1, add: 1, soft: 0.55, grav: -5.2, floor: c.y });
      }
      if (rand() < dt * 24) parts.emit({ x: c.x + between(-0.05, 0.05), y: c.y + between(0.1, 0.4), z: c.z + between(-0.05, 0.05), vx: 0, vy: 0.4, vz: 0, life: 0.4, size: [0.7, 1.1], col: [1.4, 0.45, 0.08], alpha: 0.45, add: 1, soft: 1 });
    }
    if (t > 0.55 && t < 3.4) {                        // the smoke column, leaning downwind
      s.smoke = (s.smoke || 0) + dt * F(40);
      const w = wind.dir.value;
      for (; s.smoke >= 1; s.smoke--) {
        parts.emit({ x: c.x + between(-0.1, 0.1), y: c.y + 0.25, z: c.z + between(-0.1, 0.1), vx: w.x * 0.25 + between(-0.12, 0.12), vy: between(0.85, 1.3), vz: w.y * 0.25 + between(-0.12, 0.12),
          life: between(2.6, 3.4), size: [0.35, between(1.3, 1.8)], col: [0.4, 0.15, 0.05], col2: [0.08, 0.075, 0.08], alpha: 0.65, soft: 1, fadeIn: 0.25, drag: 0.35,
          curve: (u) => Math.pow(1 - u, 1.4) });
      }
    }
    for (const b of s.bombs) {                       // the bombs: thrown, trailing sparks, landing
      if (once(s, b, t >= b.launch)) {
        b.p = parts.emit({ x: c.x, y: c.y, z: c.z, vx: 0, vy: 0, vz: 0, life: b.flight, size: [0.16, 0.11], col: [5, 2.6, 0.8], col2: [3, 0.8, 0.12], alpha: 1, add: 1, soft: 0.45,
          path: (p) => { const u = p.age / b.flight; p.x = c.x + (b.to.x - c.x) * u; p.z = c.z + (b.to.z - c.z) * u; p.y = c.y + (b.to.y - c.y) * u + b.h * 4 * u * (1 - u); } });
      }
      if (b.p && t > b.launch && t < b.land) {
        b.acc = (b.acc || 0) + dt * F(45);
        for (; b.acc >= 1; b.acc--) parts.emit({ x: b.p.x, y: b.p.y, z: b.p.z, vx: between(-0.1, 0.1), vy: between(-0.1, 0.2), vz: between(-0.1, 0.1),
          life: between(0.3, 0.55), size: [0.07, 0.02], col: [3, 1.2, 0.25], col2: [1, 0.15, 0.03], alpha: 0.8, add: 1, soft: 0.6, grav: -1 });
      }
      if (once(s, 'land' + s.bombs.indexOf(b), t >= b.land)) {
        api.shakeKick = 1;
        for (let i = 0; i < F(22); i++) {
          const a = rand() * Math.PI * 2, sp = between(0.3, 1.0);
          parts.emit({ x: b.to.x, y: b.to.y + 0.03, z: b.to.z, vx: Math.cos(a) * sp, vy: between(0.6, 1.5), vz: Math.sin(a) * sp,
            life: between(0.5, 0.9), size: [0.045, 0.02], col: [4, 2, 0.5], col2: [1.2, 0.18, 0.03], alpha: 1, add: 1, soft: 0.5, grav: -5, floor: 0.02 });
        }
        for (let i = 0; i < F(6); i++) parts.emit({ x: b.to.x + between(-0.1, 0.1), y: b.to.y + 0.05, z: b.to.z + between(-0.1, 0.1), vx: between(-0.2, 0.2), vy: between(0.2, 0.45), vz: between(-0.2, 0.2),
          life: between(1.2, 1.8), size: [0.2, 0.55], col: [0.05, 0.045, 0.045], alpha: 0.5, soft: 1, fadeIn: 0.15, drag: 0.8 });
      }
    }
    if (t > 2.5 && t < 4.3) {                         // the ash coming down over the struck tiles
      s.ash = (s.ash || 0) + dt * F(70);
      for (; s.ash >= 1; s.ash--) {
        const p = tilePos(s.tiles[Math.floor(rand() * s.tiles.length)]);
        if (!p) continue;
        const a = rand() * Math.PI * 2, r = Math.sqrt(rand()) * 0.85;
        parts.emit({ x: p.x + Math.cos(a) * r, y: between(1.2, 1.9), z: p.z + Math.sin(a) * r, vx: between(-0.08, 0.08) + wind.dir.value.x * 0.1, vy: between(-0.55, -0.35), vz: between(-0.08, 0.08),
          life: 3.2, size: [0.03, 0.022], col: [0.2, 0.19, 0.18], alpha: 0.75, soft: 0.6, fadeIn: 0.3, floor: 0.03, curve: (u) => 1 - smooth(u, 0.7, 1) });
      }
    }
    if (api.shakeKick > 0) { camShake(0.01 * api.shakeKick, t + 3); api.shakeKick = Math.max(0, api.shakeKick - dt * 8); }
    return out;
  }

  // ---- the Reckoning ----
  function setupReckoning(s) {
    // the buildings struck one after another, round the island
    s.hits = (s.hits || []).slice().sort((a, b) => Math.atan2(a.z, a.x) - Math.atan2(b.z, b.x));
    if (!s.hits.length) {
      for (let i = 0; i < 2; i++) { const a = rand() * Math.PI * 2, r = between(5, 6.5); s.hits.push({ x: Math.cos(a) * r, y: SEA_Y, z: Math.sin(a) * r, what: 'sea' }); }
    }
    const gap = Math.min(0.25, 2.6 / s.hits.length);
    s.hits.forEach((h, i) => { h.at = 1.15 + i * gap; h.seed = i * 7 + 3; h.axis = new THREE.Vector3(between(-1, 1), 0, between(-1, 1)).normalize(); });
    s.end = s.hits[s.hits.length - 1].at + 2.4;
  }
  const _m = new THREE.Matrix4(), _q = new THREE.Quaternion(), _s = new THREE.Vector3(), _p = new THREE.Vector3();
  function stepReckoning(s, t, dt, camera) {
    const lastAt = s.hits[s.hits.length - 1].at;
    const lift = smooth(t, lastAt + 0.8, lastAt + 2.0);
    const out = { tint: smooth(t, 0, 1.0) * (1 - lift), tintCol: VIOLET, storm: smooth(t, 0, 1.1) * (1 - lift), boost: 0 };
    bolts.begin();
    let shieldN = 0, kick = 0;
    for (const h of s.hits) {
      const u = t - h.at;
      if (u >= -0.02 && u < 0.3) {                   // the bolt: two flickers, its glow and its core
        const top = h.what === 'ward' || h.what === 'home' ? 0.34 : h.what === 'sea' ? 0 : 0.18;
        const path = boltPath(new THREE.Vector3(h.x, h.y + top, h.z), h.seed + (u > 0.12 ? 1 : 0));
        const f = (u < 0.07 ? 1 : u < 0.12 ? 0.35 : u < 0.2 ? 0.9 : 0.9 * (1 - (u - 0.2) / 0.1));
        for (const [pts, w, c] of [[path.main, 0.09, [0.35, 0.2, 0.55]], [path.main, 0.02, [3, 2.6, 3.6]]]) bolts.path(pts, w, c.map((x) => x * f), camera.position);
        for (const br of path.branches) bolts.path(br, 0.014, [1.8, 1.5, 2.4].map((x) => x * f * 0.7), camera.position);
        out.boost = Math.max(out.boost, (u < 0.07 ? 1.1 : u < 0.12 ? 0.3 : 0.8 * Math.max(0, 1 - (u - 0.12) / 0.2)));
      }
      if (u >= 0 && u < 0.3) kick = Math.max(kick, 1 - u / 0.3);
      if (once(s, h, u >= 0)) impact(h);
      // a falling Inn sinks and topples into its dust; a Guildhall's upper floor crumbles away
      if ((h.what === 'fall' || h.what === 'crumble') && u >= 0) {
        const k = smooth(u, 0.05, h.what === 'fall' ? 0.75 : 0.6);
        if (h.what === 'fall') {
          _q.setFromAxisAngle(h.axis, 0.55 * k);
          _s.set(1 + 0.1 * k, 1 - 0.8 * k, 1 + 0.1 * k);
          _p.set(0, -0.03 * k, 0);
          api.hooks.pose(h.key, k >= 1 ? null : _m.compose(_p, _q, _s), k >= 1);
          if (once(s, 'ruin' + h.key, u >= 0.45)) api.hooks.ruin(h.key);
        } else {
          _q.setFromAxisAngle(h.axis, 0.06 * Math.sin(k * Math.PI));
          _s.set(1, 1 - 0.38 * k, 1);
          _p.set(0, 0, 0);
          api.hooks.pose(h.key, _m.compose(_p, _q, _s), false);
        }
      }
      // the shield it cannot pass: gold over a Home Inn, ward-blue over a Warded building
      if ((h.what === 'ward' || h.what === 'home') && u >= 0 && u < 0.9 && shieldN < shields.length) {
        const m = shields[shieldN++];
        m.visible = m.userData.on = true;
        m.position.set(h.x, h.y, h.z);
        m.scale.setScalar(0.3 * (0.7 + 0.3 * smooth(u, 0, 0.12)));
        m.material.uniforms.uColor.value.set(h.what === 'home' ? GOLD : WARD);
        m.material.uniforms.uA.value = (1 - smooth(u, 0.15, 0.9)) * 1.2;
        m.material.uniforms.uRip.value = u * 2.2;
      }
    }
    for (let i = shieldN; i < shields.length; i++) shields[i].visible = shields[i].userData.on = false;
    bolts.end();
    bolts.mesh.userData.on = bolts.mesh.visible;
    camShake(0.012 * kick, t);
    s.end = lastAt + 2.4;
    return out;
  }
  function impact(h) {
    const at = { x: h.x, y: h.y + 0.05, z: h.z };
    const sparks = h.what === 'ward' || h.what === 'home' ? (h.what === 'home' ? [3, 2.2, 0.8] : [1.4, 2.4, 3.2]) : [2.4, 2.0, 3.0];
    const top = h.what === 'ward' || h.what === 'home' ? 0.3 : 0.15;
    for (let i = 0; i < F(18); i++) {
      const a = rand() * Math.PI * 2, sp = between(0.4, 1.1);
      parts.emit({ x: at.x, y: h.y + top, z: at.z, vx: Math.cos(a) * sp, vy: between(0.2, 1.0), vz: Math.sin(a) * sp,
        life: between(0.35, 0.7), size: [0.06, 0.015], col: sparks, col2: sparks.map((x) => x * 0.3), alpha: 1, add: 1, soft: 0.5, grav: -4 });
    }
    if (h.what === 'fall' || h.what === 'crumble') {
      const big = h.what === 'fall' ? 1 : 0.6;
      for (let i = 0; i < F(28 * big); i++) {           // dust rolling out
        const a = rand() * Math.PI * 2, sp = between(0.25, 0.7) * big;
        parts.emit({ x: at.x + Math.cos(a) * 0.05, y: at.y + between(0, 0.1), z: at.z + Math.sin(a) * 0.05, vx: Math.cos(a) * sp, vy: between(0.1, 0.4), vz: Math.sin(a) * sp,
          life: between(1.4, 2.2), size: [0.14, between(0.45, 0.7) * big], col: [0.3, 0.26, 0.22], col2: [0.12, 0.11, 0.11], alpha: 0.6, soft: 1, fadeIn: 0.08, drag: 1.6,
          curve: (u) => Math.pow(1 - u, 1.3) });
      }
      for (let i = 0; i < F(14 * big); i++) {           // stones thrown
        const a = rand() * Math.PI * 2, sp = between(0.3, 0.8);
        parts.emit({ x: at.x, y: at.y + 0.1, z: at.z, vx: Math.cos(a) * sp, vy: between(0.8, 1.6), vz: Math.sin(a) * sp,
          life: between(0.6, 0.9), size: [0.028, 0.024], col: [0.04, 0.035, 0.03], alpha: 1, soft: 0.25, grav: -6, floor: h.y + 0.01, curve: (u) => 1 - smooth(u, 0.8, 1) });
      }
      for (let i = 0; i < F(10); i++) {                 // and fire
        const a = rand() * Math.PI * 2, sp = between(0.1, 0.4);
        parts.emit({ x: at.x, y: at.y + 0.08, z: at.z, vx: Math.cos(a) * sp, vy: between(0.3, 0.7), vz: Math.sin(a) * sp,
          life: between(0.4, 0.8), size: [0.08, 0.03], col: [3, 1.2, 0.3], col2: [1, 0.2, 0.05], alpha: 0.8, add: 1, soft: 0.8 });
      }
    }
  }

  // the coming eruption's smoke: a thin wisp from the crater
  function wisp(c, dt) {
    wispAcc += dt * F(9);
    for (; wispAcc >= 1; wispAcc--) {
      parts.emit({ x: c.x + between(-0.08, 0.08), y: (c.y ?? 0) + 0.12, z: c.z + between(-0.08, 0.08), vx: wind.dir.value.x * 0.08, vy: between(0.2, 0.3), vz: wind.dir.value.y * 0.08,
        life: between(3.5, 4.5), size: [0.1, 0.65], col: [0.45, 0.17, 0.05], col2: [0.1, 0.095, 0.1], alpha: 0.5, soft: 1, fadeIn: 0.6, curve: (u) => Math.pow(1 - u, 1.5) });
    }
  }
  let wispAcc = 0;
  // true once, the first time [cond] holds for [key]
  function once(s, key, cond) { if (!cond || s.fired.has(key)) return false; s.fired.add(key); return true; }

  return api;
}
