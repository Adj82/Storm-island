// The key round trip: every corner and side of a match, sent in the game's own coordinates, must
// turn into a key that the board itself also makes for that spot (viewer.html allCorners() and
// allEdges(): each tile's six corners, turned with the tile and moved to its place). One mistake
// in the mapping shows up here at once.
//
//   node tools/art/board3d/test/keys.mjs [spots.json]
//
// spots.json: {"tiles": [[q,r]...], "corners": [[[q,r],[q,r],[q,r]]...], "sides": [[[q,r],[q,r]]...]},
// written by test/isles_ui/board3d_test.dart from a real Game. Without it, the 19-tile island is
// made here by the same rules as lib/isles/geometry.dart.
import { readFileSync } from 'node:fs';
import { cornerKey, sideKey, ckey, edgeKey, tileRot } from '../bridge.js';

const DIRS = [[1, 0], [1, -1], [0, -1], [-1, 0], [-1, 1], [0, 1]];
let spots;
if (process.argv[2]) spots = JSON.parse(readFileSync(process.argv[2], 'utf8'));
else {
  const tiles = [];
  for (let q = -2; q <= 2; q++) for (let r = -2; r <= 2; r++) if (Math.abs(q + r) <= 2) tiles.push([q, r]);
  const add = (h, d) => [h[0] + d[0], h[1] + d[1]];
  const corners = new Map(), sides = new Map();
  for (const h of tiles) for (let i = 0; i < 6; i++) {
    const v = [h, add(h, DIRS[i]), add(h, DIRS[(i + 1) % 6])].sort((a, b) => a[0] - b[0] || a[1] - b[1]);
    corners.set(JSON.stringify(v), v);
    const e = [h, add(h, DIRS[i])].sort((a, b) => a[0] - b[0] || a[1] - b[1]);
    sides.set(JSON.stringify(e), e);
  }
  spots = { tiles, corners: [...corners.values()], sides: [...sides.values()] };
}

// the board's own keys: viewer.html places each tile at hexCentre(q, r), turned rot * 60° about y,
// and villager.js tileCorners() puts the corners at (cos a, -sin a), a = 30° + 60° i
const SQ3 = Math.sqrt(3);
const boardCorners = new Set(), boardEdges = new Set();
for (const [q, r] of spots.tiles) {
  const cx = SQ3 * (q + r / 2), cz = 1.5 * r, t = tileRot(12345, q, r) * Math.PI / 3;
  const pts = Array.from({ length: 6 }, (_, i) => {
    const a = (30 + 60 * i) * Math.PI / 180, x = Math.cos(a), z = -Math.sin(a);
    return { x: cx + x * Math.cos(t) + z * Math.sin(t), z: cz - x * Math.sin(t) + z * Math.cos(t) };   // Object3D rotation.y
  });
  pts.forEach((p, i) => { boardCorners.add(ckey(p)); boardEdges.add(edgeKey(ckey(p), ckey(pts[(i + 1) % 6]))); });
}

const fails = [];
const ck = new Set(spots.corners.map(cornerKey)), sk = new Set(spots.sides.map(sideKey));
for (const v of spots.corners) if (!boardCorners.has(cornerKey(v))) fails.push('corner ' + JSON.stringify(v) + ' -> ' + cornerKey(v));
for (const e of spots.sides) if (!boardEdges.has(sideKey(e))) fails.push('side ' + JSON.stringify(e) + ' -> ' + sideKey(e));
if (ck.size !== spots.corners.length) fails.push(`two corners share a key (${ck.size} keys for ${spots.corners.length})`);
if (sk.size !== spots.sides.length) fails.push(`two sides share a key (${sk.size} keys for ${spots.sides.length})`);
if (ck.size !== boardCorners.size) fails.push(`the board has ${boardCorners.size} corners, the game ${ck.size}`);
if (sk.size !== boardEdges.size) fails.push(`the board has ${boardEdges.size} sides, the game ${sk.size}`);
if (fails.length) { console.error(fails.slice(0, 20).join('\n')); process.exit(1); }
console.log(`ok: ${ck.size} corners and ${sk.size} sides map onto the board's own keys`);
