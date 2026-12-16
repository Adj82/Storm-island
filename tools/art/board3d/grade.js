// Each terrain's signature colour, a little stronger: graded in the shader at load (no re-export).
// sat: saturation (1 = as exported), mul: linear rgb multiplier (brightness and tint).
// The grade works on the surface colour (texture x vertex colour x colour) before lighting, so
// the night lighting stays as it is.
import * as THREE from 'three';

const G = (sat, r, g, b) => ({ sat, mul: [r, g, b] });
const RIM = G(1.05, 0.95, 1.08, 0.92);          // the grassy rim most tiles share: mossy, not lawn-bright

export const GRADE = {
  forest: {                                   // deep green canopy instead of near-black
    needles: G(1.35, 1.10, 1.50, 1.05), leaves: G(1.35, 1.10, 1.45, 1.00),
    forest_moss: G(1.25, 1.10, 1.30, 1.00), plants: G(1.25, 1.10, 1.30, 1.00),
    bark: G(1.10, 1.20, 1.08, 0.95),
  },
  fields: {                                   // golden wheat
    wheat: G(1.45, 1.40, 1.20, 0.78), straw: G(1.30, 1.25, 1.12, 0.85),
    field_soil: G(1.15, 1.12, 1.02, 0.92), grass_moss: RIM, plants: G(1.2, 1.05, 1.22, 0.95),
  },
  quarry: {                                   // warm pale stone, so it no longer reads as water
    crag: G(0.5, 1.50, 1.36, 1.06), scree: G(0.6, 1.38, 1.27, 1.04), cut_stone: G(0.65, 1.46, 1.36, 1.12),
    grass_moss: RIM, plants: G(1.2, 1.05, 1.22, 0.95),
  },
  clay: {                                     // rich terracotta
    clay_mud: G(1.22, 1.24, 1.00, 0.88), clay_wet: G(1.22, 1.20, 0.98, 0.88),
    brick: G(1.15, 1.18, 0.98, 0.90), grass_moss: RIM, plants: G(1.2, 1.05, 1.22, 0.95),
  },
  fishing: {                                  // deeper teal-blue water, greener banks
    pond_water: G(1.5, 0.85, 1.45, 1.75), pond_bed: G(1.3, 0.90, 1.25, 1.35), ripple: G(1.3, 0.9, 1.2, 1.35),
    grass_moss: RIM, wet_earth: G(1.1, 1.05, 1.10, 1.0), plants: G(1.25, 1.05, 1.28, 0.95),
  },
  desert: {                                   // warm sand
    sand: G(0.95, 1.22, 1.14, 1.00), cracked_mud: G(1.0, 1.16, 1.06, 0.95), pave: G(1.0, 1.15, 1.08, 1.0),
    plants: G(1.2, 1.05, 1.22, 0.95),
  },
};

// Once, before anything compiles: every lit material grades its surface colour when it has the
// GRADE_SAT / GRADE_MUL defines (so ungraded materials are untouched, and the grade costs nothing).
let installed = false;
function install() {
  if (installed) return;
  installed = true;
  THREE.ShaderChunk.color_fragment += `
#ifdef GRADE_SAT
  {
    float gl = dot(diffuseColor.rgb, vec3(0.2126, 0.7152, 0.0722));
    diffuseColor.rgb = max(mix(vec3(gl), diffuseColor.rgb, GRADE_SAT), 0.0) * GRADE_MUL;
  }
#endif
`;
}
install();

const f = (v) => v.toFixed(3);

// The colour scheme sets how much of the grade shows: 0 = the tiles exactly as exported (Low),
// 1 = the full grade above (High), in between = part of the way (Moderate).
let strength = 1;
const graded = new Map();                       // material -> its grade
function apply(m, g) {
  const d = { ...(m.defines || {}) };
  if (strength <= 0) { delete d.GRADE_SAT; delete d.GRADE_MUL; }      // Low: the old shader, untouched
  else {
    const at = (v) => 1 + (v - 1) * strength;
    d.GRADE_SAT = f(at(g.sat));
    d.GRADE_MUL = `vec3(${g.mul.map((v) => f(at(v))).join(', ')})`;
  }
  m.defines = d;
  m.needsUpdate = true;                         // the defines are part of the shader: it recompiles
}

export function setGradeStrength(k) {
  strength = Math.max(0, k);
  for (const [m, g] of graded) apply(m, g);
}

// Grade a loaded tile's materials. off: leave them as exported (?grade=0, for comparisons).
export function gradeTile(type, source, off = false) {
  const table = GRADE[type];
  if (!table || off) return;
  source.traverse((o) => {
    if (!o.isMesh || !o.material || graded.has(o.material)) return;
    const g = table[o.material.name.replace(/_hang$/, '')];
    if (!g) return;
    graded.set(o.material, g);
    apply(o.material, g);
  });
}
