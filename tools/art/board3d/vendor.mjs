// Copies the libraries the board uses into vendor/, so the page loads them from its own site
// rather than from a CDN (a slow or blocked CDN would stop the board; the Android app's offline
// build needs them too). Run by vendor.sh after an npm install of the exact versions.
//
//   node vendor.mjs <node_modules> <vendor dir>
//
// Only the files the board imports are copied, with everything they import in turn.
import { readFileSync, writeFileSync, mkdirSync, copyFileSync, existsSync } from 'node:fs';
import { dirname, join, resolve, relative } from 'node:path';

const [nm, out] = process.argv.slice(2).map((p) => resolve(p));
const entries = [
  'three/build/three.module.min.js',
  'three/examples/jsm/loaders/GLTFLoader.js',
  'three/examples/jsm/postprocessing/EffectComposer.js',
  'three/examples/jsm/postprocessing/ShaderPass.js',
  'three/examples/jsm/postprocessing/Pass.js',
  'three/examples/jsm/utils/BufferGeometryUtils.js',
  'three-mesh-bvh/build/index.module.js',
  'postprocessing/build/index.js',
  'n8ao/dist/N8AO.js',
];
const seen = new Set();
function copy(rel) {
  if (seen.has(rel)) return;
  seen.add(rel);
  const src = join(nm, rel), dst = join(out, rel);
  mkdirSync(dirname(dst), { recursive: true });
  copyFileSync(src, dst);
  if (!rel.endsWith('.js')) return;
  const code = readFileSync(src, 'utf8');
  // relative imports (bare ones like 'three' go through the page's importmap)
  for (const m of code.matchAll(/(?:import|export)\s[^'"]*?from\s*['"](\.{1,2}\/[^'"]+)['"]|import\s*['"](\.{1,2}\/[^'"]+)['"]/g)) {
    const spec = m[1] || m[2];
    const target = relative(nm, resolve(dirname(src), spec));
    if (existsSync(join(nm, target))) copy(target);
  }
}
for (const e of entries) copy(e);
for (const lib of ['three', 'three-mesh-bvh', 'postprocessing', 'n8ao']) {
  const lic = ['LICENSE', 'LICENSE.md', 'LICENSE.txt'].map((f) => join(lib, f)).find((f) => existsSync(join(nm, f)));
  if (lic) copy(lic);
}
const versions = Object.fromEntries(['three', 'three-mesh-bvh', 'postprocessing', 'n8ao'].map((l) => [l, JSON.parse(readFileSync(join(nm, l, 'package.json'), 'utf8')).version]));
writeFileSync(join(out, 'VERSIONS.json'), JSON.stringify(versions, null, 2) + '\n');
console.log(`copied ${seen.size} files into ${out}`, versions);
