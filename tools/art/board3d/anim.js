// Subtle, looping life for the board tiles: wind in the crops, trees and grass, turning sails,
// flickering fires, smoke, rain rings, a bobbing boat, a leaping fish, blowing sand...
//
// animate(tileName, root, source) patches the tile's materials / finds its moving parts in every
// copy under [root] and returns update(seconds, dt), to be called every frame. [source] is the
// loaded tile itself (unplaced), used to measure the ground once. Everything is a pure function
// of the time, so ?time=3&motion=0 freezes the same moment every run (screenshots).
//
// One shared wind blows across the whole island in world space, so gusts roll on from tile to tile.
import * as THREE from 'three';

export const wind = {
  time: { value: 0 },
  dir: { value: new THREE.Vector2(0.94, 0.34).normalize() },   // world x/z the gusts travel along
};

// GLSL shared by every swaying material: gustAt(worldXZ) -> 0..1 gust strength.
export const WIND_GLSL = /* glsl */`
uniform float uWindTime;
uniform vec2 uWindDir;
float gustAt(vec2 p) {
  float s = dot(p, uWindDir);
  float c = dot(p, vec2(-uWindDir.y, uWindDir.x));
  // two long swells at different speeds, bent a little sideways so the fronts aren't straight
  float a = sin(s * 2.1 - uWindTime * 1.35 + sin(c * 1.7) * 0.8);
  float b = sin(s * 3.3 - uWindTime * 2.05 + c * 0.9 + 1.7);
  float g = clamp(0.5 + 0.35 * a + 0.25 * b, 0.0, 1.0);
  return g * g * g;
}`;

// The same gust curve on the CPU, for things that move as whole objects.
export function gustCPU(x, z, t) {
  const d = wind.dir.value;
  const s = x * d.x + z * d.y, c = -x * d.y + z * d.x;
  const a = Math.sin(s * 2.1 - t * 1.35 + Math.sin(c * 1.7) * 0.8);
  const b = Math.sin(s * 3.3 - t * 2.05 + c * 0.9 + 1.7);
  const g = Math.min(1, Math.max(0, 0.5 + 0.35 * a + 0.25 * b));
  return g * g * g;
}

// ---- wind sway (vertex shader) -------------------------------------------------------------
// Vertices sway by how far they stand above [base] (mesh space y), reaching full sway at
// [base + height]: the roots stay put. amp: lean of a full gust (world units), calm: steady lean,
// flutter: quick shiver, rate: its speed, sheen: how much a gust brightens the bent tips.
// The height is read from the aSwayY attribute (the vertex's height in its own object, kept when
// the tile's static parts are merged and instanced); meshes without one get it from position.y.
function sway(material, { base = 0.0, height = 0.17, amp = 0.03, calm = 0.006, flutter = 0.003, rate = 7.3, sheen = 0.0 }) {
  const f = (v) => v.toFixed(4);
  const patch = (shader) => {
    shader.uniforms.uWindTime = wind.time;
    shader.uniforms.uWindDir = wind.dir;
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', `#include <common>\n${WIND_GLSL}\nvarying float vGust;\nattribute float aSwayY;`)
      .replace('#include <begin_vertex>', `#include <begin_vertex>
      {
        mat4 swayM = modelMatrix;
        #ifdef USE_INSTANCING
        swayM = modelMatrix * instanceMatrix;
        #endif
        vec3 wp = (swayM * vec4(transformed, 1.0)).xyz;
        float w = clamp((aSwayY - ${f(base)}) / ${f(height)}, 0.0, 1.0);
        w = w * w;
        float g = gustAt(wp.xz);
        float shiver = sin(uWindTime * ${f(rate)} + wp.x * 41.0 + wp.z * 37.0) * ${f(flutter)};
        float lean = ${f(calm)} + ${f(amp)} * g;
        vec3 worldPush = vec3(uWindDir.x, 0.0, uWindDir.y) * (lean + shiver) * w;
        worldPush += vec3(-uWindDir.y, 0.0, uWindDir.x) * shiver * 0.6 * w;
        vec3 localPush = inverse(mat3(swayM)) * worldPush;
        transformed += localPush;
        transformed.y -= dot(localPush, localPush) / (2.0 * ${f(height)}) * w;   // keep stalks their length
        vGust = g * w;
      }`);
    shader.fragmentShader = shader.fragmentShader.replace('#include <common>', '#include <common>\nvarying float vGust;');
    if (sheen > 0 && shader.fragmentShader.includes('#include <color_fragment>')) {
      shader.fragmentShader = shader.fragmentShader
        .replace('#include <color_fragment>', `#include <color_fragment>\n diffuseColor.rgb *= 1.0 + ${sheen.toFixed(3)} * vGust;`);
    }
  };
  material.onBeforeCompile = patch;
  material.customProgramCacheKey = () => 'sway' + base + height + amp + calm + flutter + rate + sheen;
  material.needsUpdate = true;
  // the shadow has to move with it
  const depth = new THREE.MeshDepthMaterial({ depthPacking: THREE.RGBADepthPacking });
  depth.onBeforeCompile = patch;
  depth.customProgramCacheKey = material.customProgramCacheKey;
  return depth;
}

// Every mesh of a tile type: the copies under [root], and the merged static parts drawn for all
// copies at once (root.userData.statics, see island.js).
function eachMesh(root, fn) {
  root.traverse((o) => { if (o.isMesh) fn(o); });
  root.userData.statics?.traverse((o) => { if (o.isMesh) fn(o); });
}

function meshesWith(root, materialName) {
  const out = [];
  eachMesh(root, (o) => { if (o.material && o.material.name === materialName) out.push(o); });
  return out;
}

export function addSwayY(geo) {
  if (geo.attributes.aSwayY) return;
  const p = geo.attributes.position, y = new Float32Array(p.count);
  for (let i = 0; i < p.count; i++) y[i] = p.getY(i);
  geo.setAttribute('aSwayY', new THREE.BufferAttribute(y, 1));
}

function swayAll(root, materialName, opts) {
  const meshes = meshesWith(root, materialName);
  if (!meshes.length) return;
  const depth = sway(meshes[0].material, opts);
  for (const m of meshes) { addSwayY(m.geometry); m.customDepthMaterial = depth; }
}

// ---- rain rings on standing water (fragment shader) ----------------------------------------
// Drops land at random on a world grid; each makes a ring that spreads and fades. The rings add
// a little light, the way they catch the sky.
const RAIN_GLSL = /* glsl */`
uniform float uWindTime;
varying vec2 vRainP;
float rh(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float rainRings(vec2 p, float t) {
  float sum = 0.0;
  for (int k = 0; k < 3; k++) {
    float fk = float(k);
    vec2 q = p / 0.055 + fk * vec2(0.37, 0.61);
    vec2 id = floor(q), f = fract(q);
    float h = rh(id + fk * 17.0);
    float tt = t / (1.3 + 0.7 * h) + h * 7.0;
    float cyc = floor(tt), age = fract(tt);
    if (rh(id + cyc * 1.73 + fk * 5.1) < 0.5) continue;          // most cells stay quiet each beat
    vec2 c = 0.3 + 0.4 * vec2(rh(id + cyc), rh(id + cyc + 3.1));
    float d = length(f - c);
    float fade = (1.0 - age) * (1.0 - age);
    float r = age * 0.3;
    sum += (1.0 - smoothstep(0.0, 0.07, abs(d - r))) * fade;
    sum += (1.0 - smoothstep(0.0, 0.06, abs(d - r * 0.55))) * fade * 0.5 * step(0.15, age);
  }
  return sum;
}`;

function rainOn(material, strength) {
  if (material.userData.rain) return;
  material.userData.rain = true;
  material.onBeforeCompile = (shader) => {
    shader.uniforms.uWindTime = wind.time;
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', '#include <common>\nvarying vec2 vRainP;')
      .replace('#include <begin_vertex>', `#include <begin_vertex>
        #ifdef USE_INSTANCING
        vRainP = (modelMatrix * instanceMatrix * vec4(transformed, 1.0)).xz;
        #else
        vRainP = (modelMatrix * vec4(transformed, 1.0)).xz;
        #endif`);
    shader.fragmentShader = shader.fragmentShader
      .replace('#include <common>', `#include <common>\n${RAIN_GLSL}`)
      .replace('#include <emissivemap_fragment>', `#include <emissivemap_fragment>
        totalEmissiveRadiance += vec3(0.55, 0.62, 0.75) * ${strength.toFixed(3)} * rainRings(vRainP, uWindTime);`);
  };
  material.customProgramCacheKey = () => 'rain' + strength;
  material.needsUpdate = true;
}

const WATERS = { puddle: 0.10, pond_water: 0.07, pit_water: 0.07, rut_water: 0.06, mud_puddle: 0.07 };
function rainAll(root) {
  eachMesh(root, (o) => {
    if (o.material && WATERS[o.material.name] !== undefined) rainOn(o.material, WATERS[o.material.name]);
  });
}

// ---- fire and lantern flicker --------------------------------------------------------------
function flick(t, p) {
  return 0.5 * Math.sin(t * 11.3 + p) + 0.3 * Math.sin(t * 17.9 + p * 1.7) + 0.2 * Math.sin(t * 5.1 + p * 2.3)
       + 0.25 * Math.sin(t * 2.3 + p * 0.7) * Math.sin(t * 29.0 + p);
}

// Each copy of the tile gets its own glow material and lights, so the copies flicker apart.
// lights: names of point lights to flicker, glows: names of emissive materials, depth: how much.
function flickers(root, { glows, lights, depth }) {
  const items = [];
  root.children.forEach((copy, ci) => {
    const own = new Map();
    copy.traverse((o) => {
      if (o.isMesh && o.material && glows.includes(o.material.name)) {
        if (!own.has(o.material)) own.set(o.material, o.material.clone());
        o.material = own.get(o.material);
      }
    });
    for (const [orig, m] of own) items.push({ m, base: orig.emissiveIntensity, key: 'emissiveIntensity', p: ci * 2.7 + glows.indexOf(m.name) });
    copy.traverse((o) => {
      if (o.isPointLight && lights.some((n) => o.name.startsWith(n))) items.push({ m: o, base: o.intensity, key: 'intensity', p: ci * 2.7 + lights.findIndex((n) => o.name.startsWith(n)) });
    });
  });
  return (t) => { for (const it of items) it.m[it.key] = it.base * Math.max(0.2, 1 + depth * flick(t, it.p)); };
}

// ---- parts that swing or rock about a pivot ------------------------------------------------
// The tile's nodes all sit at the origin with their geometry in tile space, so a rotation about a
// pivot is: position = pivot - q * pivot.
function pivotRig(objects, pivot) {
  const rest = objects.map((o) => o.position.clone());
  const tmp = new THREE.Vector3();
  return (q) => {
    objects.forEach((o, i) => {
      tmp.copy(rest[i]).sub(pivot).applyQuaternion(q).add(pivot);
      if (o.isLight) { o.position.copy(tmp); return; }
      o.quaternion.copy(q);
      o.position.copy(pivot).sub(tmp.copy(pivot).applyQuaternion(q)).add(rest[i]);
    });
  };
}

// The wind's direction in a copy's own frame (copies may be turned on the full island).
function localWind(copy) {
  const d = wind.dir.value;
  return new THREE.Vector3(d.x, 0, d.y).applyAxisAngle(new THREE.Vector3(0, 1, 0), -copy.rotation.y);
}

// A lantern hanging from a hook, nudged by the gusts. The hook is just above its cap.
function hangingLantern(root, names = ['lantern', 'lantern_cap', 'lantern_light']) {
  let pivot = null;
  root.children[0]?.traverse((o) => {
    if (o.name === names[1] && o.isMesh) {
      o.geometry.computeBoundingBox();
      const b = o.geometry.boundingBox;
      pivot = new THREE.Vector3((b.min.x + b.max.x) / 2, b.max.y + 0.006, (b.min.z + b.max.z) / 2);
    }
  });
  if (!pivot) return () => {};
  const rigs = root.children.map((copy, ci) => {
    const objs = [];
    copy.traverse((o) => { if (names.includes(o.name)) objs.push(o); });
    const wl = localWind(copy);
    const axis = new THREE.Vector3(-wl.z, 0, wl.x).normalize();          // bottom swings downwind
    const world = copy.localToWorld(pivot.clone());
    return { rig: pivotRig(objs, pivot), axis, world, p: ci * 1.9 };
  });
  const q = new THREE.Quaternion(), side = new THREE.Quaternion(), up = new THREE.Vector3();
  return (t) => {
    for (const r of rigs) {
      const g = gustCPU(r.world.x, r.world.z, t);
      const a = 0.02 + 0.09 * g + 0.025 * Math.sin(t * 2.4 + r.p) * (0.4 + g);
      q.setFromAxisAngle(r.axis, a);
      up.set(0, 1, 0);
      side.setFromAxisAngle(up.cross(r.axis).normalize(), 0.03 * Math.sin(t * 1.7 + r.p * 1.3));
      r.rig(q.multiply(side));
    }
  };
}

// ---- particles -----------------------------------------------------------------------------
// Soft round sprites sized in world units. Each copy gets its own set, in the copy's frame.
export function sprites(n, { color, additive = false, soft = 0.5 }) {
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(n * 3), 3));
  g.setAttribute('aAlpha', new THREE.BufferAttribute(new Float32Array(n), 1));
  g.setAttribute('aSize', new THREE.BufferAttribute(new Float32Array(n), 1));
  const m = new THREE.ShaderMaterial({
    uniforms: { uColor: { value: new THREE.Color(...color) }, uScale: { value: 1000 }, uSoft: { value: soft } },
    vertexShader: /* glsl */`
      attribute float aAlpha; attribute float aSize; uniform float uScale; varying float vA;
      void main() {
        vec4 mv = modelViewMatrix * vec4(position, 1.0);
        gl_Position = projectionMatrix * mv;
        gl_PointSize = aSize * uScale / -mv.z;
        vA = aAlpha;
      }`,
    fragmentShader: /* glsl */`
      uniform vec3 uColor; uniform float uSoft; varying float vA;
      void main() {
        float d = length(gl_PointCoord - 0.5) * 2.0;
        float a = vA * (1.0 - smoothstep(1.0 - uSoft, 1.0, d));
        if (a < 0.003) discard;
        gl_FragColor = vec4(uColor, a);
        #include <tonemapping_fragment>
        #include <colorspace_fragment>
      }`,
    transparent: true, depthWrite: false,
    blending: additive ? THREE.AdditiveBlending : THREE.NormalBlending,
  });
  const pts = new THREE.Points(g, m);
  pts.frustumCulled = false;
  pts.renderOrder = 2;
  return {
    pts, pos: g.attributes.position.array, alpha: g.attributes.aAlpha.array, size: g.attributes.aSize.array,
    done() {
      g.attributes.position.needsUpdate = g.attributes.aAlpha.needsUpdate = g.attributes.aSize.needsUpdate = true;
      // pixels per world unit at distance 1 (the viewer's camera: 40 degree field of view)
      m.uniforms.uScale.value = innerHeight * Math.min(devicePixelRatio, 2) / (2 * Math.tan(THREE.MathUtils.degToRad(20)));
    },
  };
}

export function rnd(i, k = 0) { const s = Math.sin(i * 127.1 + k * 311.7) * 43758.5453; return s - Math.floor(s); }

// Ground height under (x, z) in the tile's own frame, measured on the unplaced tile.
function heightProbe(source, names) {
  source.updateMatrixWorld(true);
  const targets = [];
  source.traverse((o) => {
    if (!names || names.includes(o.name)) o.traverse((c) => { if (c.isMesh && !targets.includes(c)) targets.push(c); });
  });
  const ray = new THREE.Raycaster(), from = new THREE.Vector3(), down = new THREE.Vector3(0, -1, 0);
  return (x, z) => {
    ray.set(from.set(x, 3, z), down);
    const hit = ray.intersectObjects(targets, false)[0];
    return hit ? hit.point.y : null;
  };
}

// A marker empty's position in a copy's own frame (null if the tile has none).
function marker(copy, name) {
  let p = null;
  copy.traverse((o) => { if (!p && o.name === name) p = o.position.clone(); });
  return p;
}

// The mine: someone is working the face. Pick blows come in bouts (six strikes, a rest); each
// one flashes the face and throws a spray of sparks towards the mouth; the work light glows and
// gutters between blows.
function mineWork(root) {
  const PERIOD = 1.15, BOUT = 6, REST = 3.2, CYCLE = BOUT * PERIOD + REST, SPARKS = 18;
  const rigs = root.children.map((copy, ci) => {
    const face = marker(copy, 'mine_face'), mouth = marker(copy, 'mine_mouth');
    if (!face || !mouth) return null;
    const out = mouth.clone().sub(face).normalize();
    const glows = [], lights = [];
    const own = new Map();
    copy.traverse((o) => {
      if (o.isMesh && o.material && o.material.name === 'mine_glow') {
        if (!own.has(o.material)) own.set(o.material, o.material.clone());
        o.material = own.get(o.material);
      }
      if (o.isPointLight && o.name.startsWith('mine_light')) lights.push({ o, base: o.intensity });
    });
    for (const [orig, m] of own) glows.push({ m, base: orig.emissiveIntensity });
    const sp = sprites(SPARKS, { color: [3.4, 1.5, 0.35], additive: true, soft: 0.5 });
    copy.add(sp.pts);
    return { face, out, glows, lights, sp, off: ci * 2.3 };
  }).filter(Boolean);
  return (t) => {
    for (const r of rigs) {
      const tc = t + r.off;
      const inCycle = ((tc % CYCLE) + CYCLE) % CYCLE;
      const k = Math.floor(inCycle / PERIOD);
      const working = k < BOUT;
      const age = working ? inCycle - k * PERIOD : 99;
      const strike = Math.floor(tc / CYCLE) * BOUT + k;
      const flash = working ? Math.exp(-age * 14) : 0;
      const base = 0.8 + 0.12 * flick(t, r.off);
      for (const g of r.glows) g.m.emissiveIntensity = g.base * (base + 2.2 * flash);
      for (const l of r.lights) l.o.intensity = l.base * (base + 1.6 * flash);
      for (let i = 0; i < SPARKS; i++) {
        const life = 0.35 + 0.3 * rnd(i, strike);
        const a = age / life;
        if (a > 1 || rnd(i, strike + 5) < 0.2) { r.sp.alpha[i] = 0; continue; }
        // out from the face towards the mouth, fanned, falling
        const sx = (rnd(i, strike + 1) - 0.5) * 1.1, sy = 0.2 + rnd(i, strike + 2) * 0.8;
        const v = 0.2 + 0.18 * rnd(i, strike + 3);
        const d = v * age;
        r.sp.pos[i * 3] = r.face.x + (r.out.x - r.out.z * sx) * d;
        r.sp.pos[i * 3 + 1] = r.face.y + sy * d - 0.6 * age * age;
        r.sp.pos[i * 3 + 2] = r.face.z + (r.out.z + r.out.x * sx) * d;
        r.sp.size[i] = 0.009 * (1 - 0.5 * a);
        r.sp.alpha[i] = Math.pow(1 - a, 1.2);
      }
      r.sp.done();
    }
  };
}

// ---- the tiles -----------------------------------------------------------------------------
const TILES = {
  fields(root) {
    swayAll(root, 'wheat', { base: 0.012, height: 0.17, amp: 0.034, calm: 0.006, flutter: 0.0025, sheen: 0.35 });
    swayAll(root, 'plants', { base: 0.008, height: 0.05, amp: 0.006, calm: 0.001, flutter: 0.0012 });
    const sails = [];
    root.traverse((o) => { if (o.name === 'windmill_sails') sails.push({ o, rest: o.quaternion.clone() }); });
    const q = new THREE.Quaternion(), axis = new THREE.Vector3(0, 0, 1);
    const fire = flickers(root, { glows: ['lantern_glow'], lights: ['lantern_light'], depth: 0.07 });
    return (t) => {
      fire(t);
      for (const s of sails) {
        // about a turn every 25 s, surging a little as the gusts come through
        const turn = 0.25 * t + 0.18 * Math.sin(t * 0.55) + 0.08 * Math.sin(t * 1.3 + 1.0);
        s.o.quaternion.copy(s.rest).multiply(q.setFromAxisAngle(axis, -turn));
      }
    };
  },

  forest(root, source) {
    // whole trees lean into the gusts from the roots up; the needles and leaves shiver on top
    const tree = { base: 0.0, height: 0.9, amp: 0.016, calm: 0.003, flutter: 0.0022, rate: 5.3 };
    swayAll(root, 'bark', tree);
    swayAll(root, 'needles', tree);
    swayAll(root, 'leaves', { ...tree, flutter: 0.003, rate: 8.1 });
    swayAll(root, 'plants', { base: 0.004, height: 0.05, amp: 0.006, calm: 0.001, flutter: 0.0012 });
    const fire = flickers(root, { glows: ['lantern_glow'], lights: ['lantern_light'], depth: 0.07 });

    // leaves let go of the trees in little flurries and see-saw down to the ground
    const trees = [];
    source.traverse((o) => {
      if (/^oak_/.test(o.name)) trees.push({ p: o.position, top: 0.30 * o.scale.y, rad: 0.19 * o.scale.x, w: 3 });
      else if (/^pine_/.test(o.name)) trees.push({ p: o.position, top: 0.30 * o.scale.y, rad: 0.26 * o.scale.x, w: 1 });
    });
    const pool = trees.flatMap((tr) => Array(tr.w).fill(tr));                // oaks shed more than pines
    const ground = heightProbe(source, ['forest_ground']);
    // a leaf: a pointed oval with a stem, cupped a little
    const shape = new THREE.Shape();
    shape.moveTo(0, -0.017);
    shape.bezierCurveTo(0.012, -0.010, 0.011, 0.008, 0, 0.016);
    shape.bezierCurveTo(-0.011, 0.008, -0.012, -0.010, 0, -0.017);
    const leafGeo = new THREE.ShapeGeometry(shape, 6);
    { const pa = leafGeo.attributes.position; for (let i = 0; i < pa.count; i++) pa.setZ(i, 60 * pa.getX(i) * pa.getX(i)); }
    leafGeo.computeVertexNormals();
    const tones = [0xc0701c, 0x9a5418, 0xb88a2a, 0x7a4a16, 0xc4581a];
    const N = 22, CYCLE = 10, FALL = 5.2;
    const plans = [];
    for (let i = 0; i < N && pool.length; i++) {
      const tr = pool[Math.floor(rnd(i, 9) * pool.length)];
      const a = rnd(i, 1) * 6.283, r = tr.rad * (0.8 + 0.35 * rnd(i, 2));   // from the edge of the crown
      plans.push({
        sx: tr.p.x + Math.cos(a) * r, sz: tr.p.z + Math.sin(a) * r, sy: tr.p.y + tr.top * (0.7 + 0.3 * rnd(i, 3)),
        off: Math.floor(rnd(i, 4) * 3) * 3.3 + rnd(i, 5) * 0.9,              // three flurries each cycle
        swing: 1.8 + rnd(i, 6) * 1.2, phase: rnd(i, 7) * 6.283, tone: tones[i % tones.length],
      });
    }
    // all of a copy's leaves are one instanced object (one draw, not 22): each keeps its own
    // colour and glow (instance colour) and fades out by itself (aFade)
    const leafMat = new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: 0.65, side: THREE.DoubleSide,
      transparent: true, emissive: 0xffffff, emissiveIntensity: 0.16 });
    leafMat.onBeforeCompile = (shader) => {
      shader.vertexShader = shader.vertexShader
        .replace('#include <common>', '#include <common>\nattribute float aFade;\nvarying float vFade;')
        .replace('#include <begin_vertex>', '#include <begin_vertex>\nvFade = aFade;');
      shader.fragmentShader = shader.fragmentShader
        .replace('#include <common>', '#include <common>\nvarying float vFade;')
        .replace('#include <color_fragment>', '#include <color_fragment>\ndiffuseColor.a *= vFade;')
        .replace('#include <emissivemap_fragment>', '#include <emissivemap_fragment>\ntotalEmissiveRadiance *= vColor;');
    };
    leafMat.customProgramCacheKey = () => 'leaf';
    const tone = new THREE.Color();
    const leaves = root.children.map((copy) => {
      const wl = localWind(copy);
      const geo = leafGeo.clone();
      const fade = new THREE.InstancedBufferAttribute(new Float32Array(plans.length).fill(1), 1);
      geo.setAttribute('aFade', fade);
      const im = new THREE.InstancedMesh(geo, leafMat, Math.max(1, plans.length));
      im.castShadow = true;
      im.frustumCulled = false;
      plans.forEach((p, i) => im.setColorAt(i, tone.set(p.tone)));
      copy.add(im);
      const list = plans.map((p) => {
        const reach = 0.18 + rnd(p.sx, 3) * 0.1;                          // carried downwind as it falls
        const lx = p.sx + wl.x * reach, lz = p.sz + wl.z * reach;
        return { p, wl, reach, gy: (ground(lx, lz) ?? 0.02) + 0.0025 };
      });
      return { im, fade, list };
    });
    const lp = new THREE.Vector3(), le = new THREE.Euler(), lq = new THREE.Quaternion(), ls = new THREE.Vector3(), lm = new THREE.Matrix4();
    const GONE = new THREE.Matrix4().makeScale(0, 0, 0);
    return (t) => {
      fire(t);
      for (const set of leaves) {
        set.list.forEach((L, i) => {
          const { p, wl, reach, gy } = L;
          const age = ((t + p.off) % CYCLE + CYCLE) % CYCLE;
          if (age > FALL + 3.5) { set.im.setMatrixAt(i, GONE); return; }
          const s = Math.min(age / FALL, 1);
          // see-saw: swings side to side across the wind, tilting into each swing
          const sw = Math.sin(age * p.swing + p.phase);
          const side = 0.03 * sw * (1 - s * 0.3) * (s < 1 ? 1 : 0);
          const along = reach * (1 - Math.pow(1 - s, 1.6));
          lp.set(p.sx + wl.x * along - wl.z * side, p.sy + (gy - p.sy) * (s * s * (3 - 2 * s) * 0.3 + s * 0.7),
                 p.sz + wl.z * along + wl.x * side);
          if (s < 1) le.set(-Math.PI / 2 + 0.7 * sw, age * 0.9 + p.phase, 0.5 * Math.cos(age * p.swing + p.phase));
          else le.set(-Math.PI / 2, p.phase, 0);                              // lying flat
          set.im.setMatrixAt(i, lm.compose(lp, lq.setFromEuler(le), ls.setScalar(1.3)));
          set.fade.array[i] = age > FALL + 2.5 ? Math.max(0, 1 - (age - FALL - 2.5)) : 1;
        });
        set.im.instanceMatrix.needsUpdate = true;
        set.fade.needsUpdate = true;
      }
    };
  },

  quarry(root, source) {
    swayAll(root, 'plants', { base: 0.004, height: 0.06, amp: 0.008, calm: 0.0015, flutter: 0.0014 });
    const fire = flickers(root, { glows: ['lantern_glow'], lights: ['lantern_light', 'mine_lantern_light'], depth: 0.07 });
    const swing = hangingLantern(root);
    const mine = mineWork(root);

    // every so often a few pebbles break loose near a summit and rattle down the crag
    const h = heightProbe(source, ['crags', 'quarry_ground', 'boulders']);
    const tops = [[-0.28, -0.30], [0.40, -0.22]];
    const descend = (x, z) => {
      // steepest way down, one short step at a time, until the ground levels out
      const pts = [];
      for (let i = 0; i < 50; i++) {
        const y = h(x, z);
        if (y === null) break;
        pts.push(new THREE.Vector3(x, y, z));
        let best = null, by = y;
        for (let a = 0; a < 16; a++) {
          const nx = x + Math.cos(a / 16 * 6.283) * 0.016, nz = z + Math.sin(a / 16 * 6.283) * 0.016;
          const ny = h(nx, nz);
          if (ny !== null && ny < by - 0.0005) { by = ny; best = [nx, nz]; }
        }
        if (!best || y - by < 0.0015) break;                                   // flat ground: it stops
        [x, z] = best;
      }
      return pts;
    };
    // for each peak, of many starts on the side facing the front, keep the longest fall
    const paths = [];
    tops.forEach(([x0, z0], k) => {
      let best = null, score = 0;
      for (let i = 0; i < 24; i++) {
        const a = Math.PI / 2 + (rnd(i, k + 30) - 0.5) * 1.8, r = 0.05 + rnd(i, k + 40) * 0.12;
        const pts = descend(x0 + Math.cos(a) * r, z0 + Math.sin(a) * r);
        if (pts.length < 6) continue;
        const drop = pts[0].y - pts[pts.length - 1].y;
        if (drop > score) { score = drop; best = pts; }
      }
      if (best && score > 0.06) paths.push(best);
    });
    const pebbleGeo = new THREE.DodecahedronGeometry(0.0065, 0);
    let rockMat = null;
    source.traverse((o) => { if (o.isMesh && o.material && o.material.name === 'crag') rockMat = o.material; });
    const CYCLE = 9;
    const falls = root.children.map((copy, ci) => paths.map((path, k) => {
      const lens = [0];
      for (let i = 1; i < path.length; i++) lens.push(lens[i - 1] + path[i].distanceTo(path[i - 1]));
      const pebbles = [0, 1, 2].map((j) => {
        const m = new THREE.Mesh(pebbleGeo, rockMat || new THREE.MeshStandardMaterial({ color: 0x555049 }));
        m.castShadow = true; m.scale.setScalar(0.7 + rnd(j, k) * 0.7);
        copy.add(m);
        return { m, lag: j * 0.22 + rnd(j, k + 3) * 0.1 };
      });
      return { path, lens, pebbles, off: (k * 3.1 + ci * 1.3) % CYCLE };
    }));
    const tmp = new THREE.Vector3();
    return (t) => {
      fire(t); swing(t); mine(t);
      for (const set of falls) for (const f of set) {
        const total = f.lens[f.lens.length - 1];
        for (const pb of f.pebbles) {
          const age = (t + f.off) % (CYCLE * 2) - pb.lag;         // each slope lets go every 18 s
          const dur = 0.35 + total * 2.2;
          if (age < 0 || age > dur + 2.5) { pb.m.visible = false; continue; }
          pb.m.visible = true;
          const s = Math.min(age / dur, 1);
          const d = total * (s * s * (1.4 - 0.4 * s)) / 1.0;      // speeds up, then settles
          let i = 1;
          while (i < f.lens.length - 1 && f.lens[i] < d) i++;
          const u = Math.min(1, (d - f.lens[i - 1]) / Math.max(1e-6, f.lens[i] - f.lens[i - 1]));
          tmp.lerpVectors(f.path[i - 1], f.path[i], u);
          const bounce = s < 1 ? Math.abs(Math.sin(age * 14 + pb.lag * 9)) * 0.006 * (1 - s) : 0;
          pb.m.position.set(tmp.x, tmp.y + 0.003 + bounce, tmp.z);
          pb.m.rotation.set(d * 90, d * 60, 0);
        }
      }
    };
  },

  clay(root) {
    swayAll(root, 'plants', { base: 0.004, height: 0.045, amp: 0.006, calm: 0.001, flutter: 0.0012 });
    // the loose ends of the tarps lift and snap in the gusts
    swayAll(root, 'tarp_canvas', { base: 0.012, height: 0.06, amp: 0.0025, calm: 0.0004, flutter: 0.0012, rate: 13.0 });
    const lamp = flickers(root, { glows: ['lantern_glow'], lights: ['lantern_light'], depth: 0.07 });
    const coals = flickers(root, { glows: ['furnace_glow'], lights: ['furnace_light'], depth: 0.22 });

    // the furnace: flames in the fire port and licking out of the mouth, sparks and smoke from the chimney
    const N = 64, LIFE = 6.0;
    const sets = root.children.map((copy, ci) => {
      const port = marker(copy, 'furnace_port'), mouth = marker(copy, 'furnace_mouth'), top = marker(copy, 'chimney_top');
      if (!port || !mouth || !top) return null;
      const out = mouth.clone().sub(port).setY(0).normalize();                // the way the mouth faces
      const smoke = sprites(N, { color: [0.075, 0.08, 0.095], soft: 1.0 });
      const outer = sprites(30, { color: [2.4, 0.55, 0.08], additive: true, soft: 0.9 });
      const inner = sprites(22, { color: [3.0, 1.6, 0.45], additive: true, soft: 0.8 });
      const sparks = sprites(12, { color: [3.2, 0.9, 0.15], additive: true, soft: 0.6 });
      for (const x of [smoke, outer, inner, sparks]) copy.add(x.pts);
      return { port, mouth, top, out, smoke, outer, inner, sparks, wl: localWind(copy),
               world: copy.localToWorld(top.clone()), p: ci * 1.7 };
    }).filter(Boolean);

    // one flame tongue: rises from [from], wavers, shrinks; mouth flames curl out and up the brickwork
    function flame(set, i, t, from, life, size, height, out) {
      const age = ((t / life + rnd(i, 5)) % 1 + 1) % 1;
      const born = Math.floor(t / life + rnd(i, 5));
      const a = rnd(i, born) * 6.283, r = Math.sqrt(rnd(i, born + 1)) * size * 0.9;
      const lick = out ? 0.022 * Math.sqrt(age) : 0;
      const wav = 0.004 * Math.sin(t * 13 + i * 2.1);
      set.pos[i * 3] = from.x + Math.cos(a) * r + (out ? out.x * lick : 0) + wav;
      set.pos[i * 3 + 1] = from.y + height * age * (0.7 + 0.6 * rnd(i, born + 2));
      set.pos[i * 3 + 2] = from.z + Math.sin(a) * r + (out ? out.z * lick : 0) + wav * 0.7;
      set.size[i] = size * (1.15 - age) * (0.8 + 0.4 * rnd(i, born + 3));
      set.alpha[i] = Math.min(1, age * 7) * Math.pow(1 - age, 1.3) * 0.55;
    }

    return (t) => {
      lamp(t); coals(t);
      for (const S of sets) {
        const { port, mouth, top, out, smoke, outer, inner, sparks, wl, world } = S;
        const g = gustCPU(world.x, world.z, t);
        // flames: most in the port (seen from above), a few curling out of the mouth
        for (let i = 0; i < 30; i++) {
          const atMouth = i >= 20;
          flame(outer, i, t, atMouth ? mouth : port, 0.55, atMouth ? 0.016 : 0.024, atMouth ? 0.035 : 0.06, atMouth ? out : null);
        }
        for (let i = 0; i < 22; i++) {
          const atMouth = i >= 15;
          flame(inner, i, t + 0.13, atMouth ? mouth : port, 0.4, atMouth ? 0.010 : 0.014, atMouth ? 0.022 : 0.04, atMouth ? out : null);
        }
        for (let i = 0; i < 30; i++) {                                          // the wind bends the tops over
          const k = Math.max(0, outer.pos[i * 3 + 1] - port.y) * (0.25 + 0.5 * g);
          outer.pos[i * 3] += wl.x * k; outer.pos[i * 3 + 2] += wl.z * k;
        }
        // sparks out of the chimney now and then
        for (let i = 0; i < 12; i++) {
          const L = 1.3, age = ((t / L + rnd(i, 11)) % 1 + 1) % 1, born = Math.floor(t / L + rnd(i, 11));
          const on = rnd(i, born + 7) < 0.45 ? 1 : 0;
          const sw = rnd(i, born);
          sparks.pos[i * 3] = top.x + (sw - 0.5) * 0.012 + wl.x * (0.05 + 0.08 * g) * age;
          sparks.pos[i * 3 + 1] = top.y + 0.12 * age * (0.6 + 0.6 * rnd(i, born + 1));
          sparks.pos[i * 3 + 2] = top.z + (rnd(i, born + 2) - 0.5) * 0.012 + wl.z * (0.05 + 0.08 * g) * age;
          sparks.size[i] = 0.007 * (1 - 0.6 * age);
          sparks.alpha[i] = on * Math.pow(1 - age, 1.4) * (0.7 + 0.3 * Math.sin(t * 31 + i));
        }
        // smoke from the chimney, bent over by the wind
        for (let i = 0; i < N; i++) {
          const age = ((t / LIFE + i / N) % 1 + 1) % 1;
          const born = t - age * LIFE;
          const push = (0.07 + 0.16 * g) * Math.pow(age, 1.3);
          const curl = 0.012 * age * Math.sin(born * 3.1 + age * 5);
          smoke.pos[i * 3] = top.x + wl.x * push - wl.z * curl + (rnd(i, 1) - 0.5) * 0.005;
          smoke.pos[i * 3 + 1] = top.y + 0.28 * Math.pow(age, 0.8);
          smoke.pos[i * 3 + 2] = top.z + wl.z * push + wl.x * curl + (rnd(i, 2) - 0.5) * 0.005;
          smoke.size[i] = 0.025 + 0.16 * Math.sqrt(age);
          smoke.alpha[i] = 0.30 * Math.min(1, age * 6) * Math.pow(1 - age, 1.6);
        }
        for (const x of [smoke, outer, inner, sparks]) x.done();
      }
    };
  },

  fishing(root, source) {
    swayAll(root, 'plants', { base: -0.03, height: 0.19, amp: 0.012, calm: 0.002, flutter: 0.0016 });
    const fire = flickers(root, { glows: ['lantern_glow'], lights: ['lantern_light'], depth: 0.07 });
    const swing = hangingLantern(root);

    const LEVEL = -0.025;
    // the painted rain and splash rings give way to live ones, and the frozen leapers to one that jumps
    root.traverse((o) => { if (o.name === 'ripples' || o.name === 'leaping_fish') o.visible = false; });

    // the moored boat rocks on the water
    const BOAT = new THREE.Vector3(0.163, LEVEL, 0.254);
    const boats = root.children.map((copy, ci) => {
      const objs = [];
      copy.traverse((o) => { if (o.name === 'rowboat') objs.push(o); });
      return { rig: pivotRig(objs, BOAT), world: copy.localToWorld(BOAT.clone()), p: ci * 2.3 };
    });

    // the still shoal makes way for fish that really swim (below)
    root.traverse((o) => { if (o.name === 'shoal') o.visible = false; });

    // one fish at a time leaps from one of the three spots, with splash rings in and out
    const SPOTS = [[-0.18, 0.010, -0.10, 0.4], [0.22, 0.010, -0.22, 2.2], [-0.36, 0.010, 0.12, 4.0]];
    const fishGeo = (() => {
      let src = null;
      root.children[0]?.traverse((o) => { if (o.name === 'leaping_fish') src = o; });
      if (!src) return null;
      // cut the first fish out of the frozen three and put it back to rest at the origin
      const g = src.geometry.index ? src.geometry.toNonIndexed() : src.geometry.clone();
      const p = g.attributes.position, n = g.attributes.normal;
      const [cx, cy, cz, yaw] = SPOTS[0];
      const keep = [];
      for (let i = 0; i < p.count; i += 3) {
        let ok = true;
        for (let j = 0; j < 3; j++) if (Math.hypot(p.getX(i + j) - cx, p.getY(i + j) - cy, p.getZ(i + j) - cz) > 0.06) ok = false;
        if (ok) keep.push(i);
      }
      const undo = new THREE.Matrix4().makeRotationZ(-0.6).multiply(new THREE.Matrix4().makeRotationY(-yaw));
      const pos = [], nor = [], col = [];
      const v = new THREE.Vector3(), c = g.attributes.color;
      for (const i of keep) for (let j = 0; j < 3; j++) {
        v.set(p.getX(i + j) - cx, p.getY(i + j) - cy, p.getZ(i + j) - cz).applyMatrix4(undo); pos.push(v.x, v.y, v.z);
        v.set(n.getX(i + j), n.getY(i + j), n.getZ(i + j)).applyMatrix4(undo); nor.push(v.x, v.y, v.z);
        if (c) col.push(c.getX(i + j), c.getY(i + j), c.getZ(i + j), c.itemSize === 4 ? c.getW(i + j) : 1);
      }
      const out = new THREE.BufferGeometry();
      out.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
      out.setAttribute('normal', new THREE.Float32BufferAttribute(nor, 3));
      if (c) out.setAttribute('color', new THREE.Float32BufferAttribute(col, 4));
      if (g.attributes.uv) {
        const uv = []; for (const i of keep) for (let j = 0; j < 3; j++) uv.push(g.attributes.uv.getX(i + j), g.attributes.uv.getY(i + j));
        out.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
      }
      return { geo: out, mat: src.material };
    })();
    // a dozen fish swimming just under the surface, each on its own wandering loop round the
    // open water: tails beating, cruising, now and then a quick dart
    const swimmers = (() => {
      if (!fishGeo) return [];
      source.updateMatrixWorld(true);
      const targets = [];
      source.traverse((o) => {
        if (['pond_water', 'fishing_ground', 'jetty', 'rowboat', 'reeds', 'rocks', 'boulders', 'lily_pads'].includes(o.name))
          o.traverse((c) => { if (c.isMesh) targets.push(c); });
      });
      const ray = new THREE.Raycaster(), from = new THREE.Vector3(), down = new THREE.Vector3(0, -1, 0);
      const open = (x, z) => {
        ray.set(from.set(x, 2, z), down);
        const hit = ray.intersectObjects(targets, false)[0];
        return !!hit && hit.object.name.startsWith('pond_water');
      };
      const clear = (x, z) => open(x, z) && open(x + 0.03, z) && open(x - 0.03, z) && open(x, z + 0.03) && open(x, z - 0.03);
      const loops = [];
      for (let i = 0; loops.length < 12 && i < 600; i++) {
        const L = {
          cx: -0.6 + rnd(i, 21) * 1.2, cz: -0.5 + rnd(i, 22) * 1.0,
          rx: 0.05 + rnd(i, 23) * 0.12, rz: 0.04 + rnd(i, 24) * 0.10, rot: rnd(i, 25) * 6.283,
          eight: rnd(i, 26) < 0.35, dir: rnd(i, 27) < 0.5 ? 1 : -1,
          speed: 0.035 + rnd(i, 28) * 0.03, ph: rnd(i, 29) * 6.283, depth: 0.004 + rnd(i, 30) * 0.008,
          dart: 6 + rnd(i, 31) * 6,
        };
        L.perim = 2 * Math.PI * Math.sqrt((L.rx * L.rx + L.rz * L.rz) / 2) * (L.eight ? 1.4 : 1);
        let ok = true;
        for (let k = 0; k < 40 && ok; k++) { const q = loopAt(L, k / 40 * 6.283); ok = clear(q.x, q.z); }
        if (ok) loops.push(L);
      }
      return loops;
    })();
    function loopAt(L, th) {
      const x = L.rx * Math.cos(th), z = L.eight ? L.rz * Math.sin(2 * th) * 0.7 : L.rz * Math.sin(th);
      const c = Math.cos(L.rot), s = Math.sin(L.rot);
      return { x: L.cx + x * c - z * s, z: L.cz + x * s + z * c };
    }
    // the phase along the loop: cruising with an easy surge, and a quick dart every few seconds
    function phaseAt(L, t) {
      const u = t / L.dart + L.ph;
      const dart = Math.floor(u) + THREE.MathUtils.smoothstep(u - Math.floor(u), 0, 0.12);
      return L.dir * ((L.speed * t + 0.012 * Math.sin(t * 0.7 + L.ph) + 0.05 * dart) / L.perim * 6.283) + L.ph;
    }
    let swimMat = null;
    if (fishGeo && swimmers.length) {
      swimMat = fishGeo.mat.clone();
      swimMat.onBeforeCompile = (shader) => {
        shader.uniforms.uWindTime = wind.time;
        shader.vertexShader = shader.vertexShader
          .replace('#include <common>', '#include <common>\nuniform float uWindTime;')
          .replace('#include <begin_vertex>', `#include <begin_vertex>
          {
            float id = float(gl_InstanceID);
            float tailw = smoothstep(0.012, -0.04, transformed.x);           // the back half swings
            transformed.z += sin(uWindTime * (11.0 + mod(id, 3.0)) + id * 1.7 - transformed.x * 70.0) * 0.006 * tailw;
          }`);
      };
      swimMat.customProgramCacheKey = () => 'swimmer';
    }
    const schools = root.children.map((copy) => {
      if (!swimMat) return null;
      const im = new THREE.InstancedMesh(fishGeo.geo, swimMat, swimmers.length);
      im.frustumCulled = false;
      copy.add(im);
      return im;
    }).filter(Boolean);
    const fm = new THREE.Matrix4(), fq = new THREE.Quaternion(), fp = new THREE.Vector3(), fs = new THREE.Vector3(1, 1, 1);
    const UP = new THREE.Vector3(0, 1, 0);
    function swim(t) {
      swimmers.forEach((L, i) => {
        const th = phaseAt(L, t), th2 = phaseAt(L, t + 0.05);
        const a = loopAt(L, th), b = loopAt(L, th2);
        const yaw = Math.atan2(-(b.z - a.z), b.x - a.x);
        fp.set(a.x, LEVEL - L.depth + 0.0015 * Math.sin(t * 0.9 + i), a.z);
        fq.setFromAxisAngle(UP, yaw);
        fs.setScalar(1.05 + 0.35 * rnd(i, 40));
        fm.compose(fp, fq, fs);
        for (const im of schools) im.setMatrixAt(i, fm);
      });
      for (const im of schools) im.instanceMatrix.needsUpdate = true;
    }

    const ringGeo = new THREE.RingGeometry(0.86, 1.0, 48).rotateX(-Math.PI / 2);
    const CYCLE = 6.5, LEAP = 0.8, L = 0.075, H = 0.05;
    const leaps = root.children.map((copy, ci) => {
      const fish = fishGeo ? new THREE.Mesh(fishGeo.geo, fishGeo.mat) : null;
      if (fish) { fish.castShadow = true; copy.add(fish); }
      const rings = [0, 1, 2, 3].map(() => {
        const r = new THREE.Mesh(ringGeo, new THREE.MeshBasicMaterial({ color: 0x8796ad, transparent: true, depthWrite: false }));
        r.renderOrder = 1; copy.add(r); return r;
      });
      return { fish, rings, off: ci * 2.9 };
    });
    const qa = new THREE.Quaternion(), qb = new THREE.Quaternion(), Y = new THREE.Vector3(0, 1, 0), Z = new THREE.Vector3(0, 0, 1);
    const q = new THREE.Quaternion(), e = new THREE.Euler();

    function ring(r, x, z, age, big) {
      if (age < 0 || age > 1.6) { r.visible = false; return; }
      r.visible = true;
      const k = age / 1.6;
      r.position.set(x, LEVEL + 0.0015, z);
      r.scale.setScalar((0.006 + (big ? 0.05 : 0.032) * Math.sqrt(k)));
      r.material.opacity = 0.55 * (1 - k) * (1 - k);
    }

    return (t) => {
      fire(t); swing(t); swim(t);
      for (const b of boats) {
        const g = gustCPU(b.world.x, b.world.z, t);
        const k = 0.6 + 0.8 * g;
        e.set(0.018 * k * Math.sin(t * 1.1 + b.p), 0.006 * Math.sin(t * 0.37 + b.p), 0.026 * k * Math.sin(t * 0.83 + 1 + b.p));
        q.setFromEuler(e);
        b.rig(q);
      }
      for (const lp of leaps) {
        const tc = t + lp.off;
        const k = Math.floor(tc / CYCLE) % 3, age = tc % CYCLE;
        const [x, , z, yaw] = SPOTS[k];
        const dx = Math.cos(yaw), dz = -Math.sin(yaw);
        const s = (age - 1.0) / LEAP;
        const x0 = x - dx * L / 2, z0 = z - dz * L / 2, x1 = x + dx * L / 2, z1 = z + dz * L / 2;
        if (lp.fish) {
          lp.fish.visible = s > 0 && s < 1;
          if (lp.fish.visible) {
            const y = LEVEL - 0.01 + (H + 0.01) * 4 * s * (1 - s);
            lp.fish.position.set(x0 + dx * L * s, y, z0 + dz * L * s);
            const pitch = Math.atan2(4 * H * (1 - 2 * s), L);
            lp.fish.quaternion.copy(qa.setFromAxisAngle(Y, yaw)).multiply(qb.setFromAxisAngle(Z, pitch));
          }
        }
        ring(lp.rings[0], x0, z0, age - 1.0 - 0.1 * LEAP, false);
        ring(lp.rings[1], x1, z1, age - 1.0 - 0.95 * LEAP, true);
        ring(lp.rings[2], x1, z1, age - 1.0 - 0.95 * LEAP - 0.35, false);
        ring(lp.rings[3], x0, z0, age - 1.0 - 0.1 * LEAP - 0.4, false);
      }
    };
  },

  desert(root, source) {
    swayAll(root, 'plants', { base: 0.004, height: 0.06, amp: 0.006, calm: 0.0012, flutter: 0.0014, rate: 11.0 });
    // the dead tree's thin twigs tremble; the trunk barely moves
    swayAll(root, 'deadwood', { base: 0.12, height: 0.34, amp: 0.004, calm: 0.0005, flutter: 0.0012, rate: 9.0 });
    const fire = flickers(root, { glows: ['ember_glow'], lights: ['brazier_light'], depth: 0.16 });

    // sparks spiralling up from the brazier
    const BRAZIER = new THREE.Vector3(-0.40, 0.068, -0.19);
    const NS = 26, SLIFE = 1.8;
    // sand streaming off the dune crests when a gust comes through
    const h = heightProbe(source, ['desert_ground']);
    const crests = [];
    {
      const d = new THREE.Vector2(0.94, 0.34).normalize();
      for (let i = 0; crests.length < 34 && i < 900; i++) {
        const x = (rnd(i, 11) - 0.5) * 1.6, z = (rnd(i, 12) - 0.5) * 1.8;
        if (Math.abs(x) * 0.866 + Math.abs(z) * 0.5 > 0.72 || Math.abs(z) > 0.8) continue;
        const y = h(x, z), yb = h(x - d.x * 0.03, z - d.y * 0.03), yf = h(x + d.x * 0.03, z + d.y * 0.03);
        if (y === null || yb === null || yf === null) continue;
        if (y > yb + 0.001 && y > yf + 0.003 && y > 0.015) crests.push(new THREE.Vector3(x, y, z));   // a lip with a drop behind it
      }
    }
    const NG = crests.length ? 260 : 0, GLIFE = 1.4;
    // the travellers' camp (lived.py): its fire smokes
    let camp = null;
    {
      const o = source.getObjectByName('camp_embers') || source.getObjectByName('camp_ash');
      if (o && o.geometry) {
        source.updateMatrixWorld(true);
        o.geometry.computeBoundingBox();
        camp = o.geometry.boundingBox.getCenter(new THREE.Vector3()).applyMatrix4(o.matrixWorld);
        camp.y += 0.006;
      }
    }
    const CN = 36, CLIFE = 5.0;
    const sets = root.children.map((copy) => {
      const sparks = sprites(NS, { color: [3.2, 0.75, 0.12], additive: true, soft: 0.6 });
      copy.add(sparks.pts);
      const sand = NG ? sprites(NG, { color: [1.1, 0.85, 0.62], soft: 1.0 }) : null;
      if (sand) copy.add(sand.pts);
      const smoke = camp ? sprites(CN, { color: [0.12, 0.125, 0.135], soft: 1.0 }) : null;
      if (smoke) copy.add(smoke.pts);
      return { sparks, sand, smoke, wl: localWind(copy), copy, world: camp ? copy.localToWorld(camp.clone()) : null };
    });
    const w = new THREE.Vector3();
    return (t) => {
      fire(t);
      for (const { sparks, sand, smoke, wl, copy, world } of sets) {
        if (smoke) {                                       // the camp fire's thin smoke, leaning downwind
          const g = gustCPU(world.x, world.z, t);
          for (let i = 0; i < CN; i++) {
            const age = ((t / CLIFE + i / CN) % 1 + 1) % 1, born = t - age * CLIFE;
            const push = (0.05 + 0.12 * g) * Math.pow(age, 1.3);
            const curl = 0.01 * age * Math.sin(born * 2.7 + age * 5);
            smoke.pos[i * 3] = camp.x + wl.x * push - wl.z * curl + (rnd(i, 1) - 0.5) * 0.004;
            smoke.pos[i * 3 + 1] = camp.y + 0.2 * Math.pow(age, 0.8);
            smoke.pos[i * 3 + 2] = camp.z + wl.z * push + wl.x * curl + (rnd(i, 2) - 0.5) * 0.004;
            smoke.size[i] = 0.015 + 0.1 * Math.sqrt(age);
            smoke.alpha[i] = 0.16 * Math.min(1, age * 6) * Math.pow(1 - age, 1.6);
          }
          smoke.done();
        }
        for (let i = 0; i < NS; i++) {
          const age = ((t / SLIFE + rnd(i, 3)) % 1 + 1) % 1;
          const born = Math.floor(t / SLIFE + rnd(i, 3));
          const sw = rnd(i, born);
          sparks.pos[i * 3] = BRAZIER.x + (sw - 0.5) * 0.02 + wl.x * 0.06 * age * age + 0.008 * Math.sin(age * 9 + sw * 6);
          sparks.pos[i * 3 + 1] = BRAZIER.y + 0.16 * age * (0.6 + 0.6 * rnd(i, born + 1));
          sparks.pos[i * 3 + 2] = BRAZIER.z + (rnd(i, born + 2) - 0.5) * 0.02 + wl.z * 0.06 * age * age + 0.008 * Math.cos(age * 7 + sw * 5);
          sparks.size[i] = 0.010 * (1 - age * 0.6);
          sparks.alpha[i] = (rnd(i, born + 4) < 0.55 ? 1 : 0) * Math.pow(1 - age, 1.2) * (0.7 + 0.3 * Math.sin(t * 30 + i));
        }
        sparks.done();
        if (!sand) continue;
        for (let i = 0; i < NG; i++) {
          const age = ((t / GLIFE + rnd(i, 21)) % 1 + 1) % 1;
          const born = Math.floor(t / GLIFE + rnd(i, 21));
          const c = crests[Math.floor(rnd(i, born + 7) * crests.length)];
          w.copy(c); copy.localToWorld(w);
          const g = gustCPU(w.x, w.z, t - age * GLIFE);
          const run = (0.04 + 0.12 * g) * age;
          const j = (rnd(i, born + 8) - 0.5) * 0.05;
          sand.pos[i * 3] = c.x + wl.x * run - wl.z * j;
          sand.pos[i * 3 + 1] = c.y + 0.004 + 0.012 * Math.sin(age * 3.1) - 0.02 * age * age;
          sand.pos[i * 3 + 2] = c.z + wl.z * run + wl.x * j;
          sand.size[i] = 0.016 + 0.03 * age;
          sand.alpha[i] = 0.16 * Math.sqrt(g) * Math.sin(age * Math.PI);
        }
        sand.done();
      }
    };
  },
};

// A harbour (harbour.py): its lantern flickers and swings, the moored boat rocks.
TILES.harbour = (root) => {
  const fire = flickers(root, { glows: ['lantern_glow'], lights: ['lantern_light'], depth: 0.07 });
  const swing = hangingLantern(root);
  const BOAT = new THREE.Vector3(0.3, -0.3, 0.128);           // harbour.py: (END - 0.1, -0.085) x SCALE
  const boats = root.children.map((copy, ci) => {
    const objs = [];
    copy.traverse((o) => { if (o.name === 'rowboat') objs.push(o); });
    return { rig: pivotRig(objs, BOAT), world: copy.localToWorld(BOAT.clone()), p: ci * 2.3 };
  });
  const q = new THREE.Quaternion(), e = new THREE.Euler();
  return (t) => {
    fire(t); swing(t);
    for (const b of boats) {                                     // the open sea: more swell than the pond
      const g = gustCPU(b.world.x, b.world.z, t);
      const k = 0.8 + 0.9 * g;
      e.set(0.03 * k * Math.sin(t * 0.9 + b.p), 0.012 * Math.sin(t * 0.31 + b.p), 0.04 * k * Math.sin(t * 0.7 + 1 + b.p));
      q.setFromEuler(e);
      b.rig(q);
    }
  };
};

export function animate(tile, root, source = root) {
  rainAll(root);
  const make = TILES[tile];
  const update = make ? make(root, source) : null;
  return (t, dt) => {
    wind.time.value = t;
    if (update) update(t, dt);
  };
}
