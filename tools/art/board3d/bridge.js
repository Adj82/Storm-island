// The bridge between the game (the Flutter app) and the board page, when the page is embedded
// (viewer.html?embed=1). The game keeps the rules and the match; the board only draws what it is
// told and answers clicks with the game's own coordinates.
//
// Every message is a JSON string {"type": ..., "data": ...}. On the web the page sits in an iframe
// on the same site and the messages go through postMessage; in the Android app's WebView the game
// calls window.board3d.receive(json) and the board answers through the Board3D JavaScript channel.
//
// Game to board: init, state, targets, events, settings (see viewer.html for what each does).
// Board to game: hello (listening: send init), progress, ready, corner / side / tile (a click on a
// target, its JSON exactly as it arrived), hover, view, slow, error, lost (the GPU took the
// board's picture away: the game reloads the page).
//
// The mapping from the game's coordinates (lib/isles/geometry.dart) is here, in plain functions,
// so it can be checked on its own (tools/art/board3d/test/keys.mjs): a hex [q, r] sits at
// hexCentre(q, r), the same formula as BoardLayout.hex in board.dart; a corner [[q,r],[q,r],[q,r]]
// at the average of its 3 hexes' centres; a side [[q,r],[q,r]] runs between the corners it shares
// with the 2 hexes next to both. Keys are rounded to 0.01, so every device makes the same ones.

const SQ3 = Math.sqrt(3);
const DIRS = [[1, 0], [1, -1], [0, -1], [-1, 0], [-1, 1], [0, 1]];

// A plain {x, y, z} point, so this file runs without three.js too (the key test runs it in Node).
export function hexXZ(q, r) { return { x: SQ3 * (q + r / 2), z: 1.5 * r }; }

// The key of a point on the board: the viewer's corner key (buildings, passages' ends)
export const ckey = (w) => (Math.round(w.x * 100) / 100 + 0).toFixed(2) + ',' + (Math.round(w.z * 100) / 100 + 0).toFixed(2);
export const edgeKey = (ka, kb) => (ka < kb ? ka + '|' + kb : kb + '|' + ka);

const hexDist = ([aq, ar], [bq, br]) => (Math.abs(aq - bq) + Math.abs(ar - br) + Math.abs(aq + ar - bq - br)) / 2;

// a corner: [[q,r],[q,r],[q,r]] -> {x, z}
export function cornerXZ(v) {
  let x = 0, z = 0;
  for (const [q, r] of v) { const c = hexXZ(q, r); x += c.x; z += c.z; }
  return { x: x / 3, z: z / 3 };
}
// a side: [[q,r],[q,r]] -> its two ends, {x, z} each
export function sideEndsXZ(e) {
  const [a, b] = e;
  const flanks = DIRS.map(([dq, dr]) => [a[0] + dq, a[1] + dr]).filter((n) => hexDist(n, b) === 1);
  return flanks.map((f) => cornerXZ([a, b, f]));
}
export const cornerKey = (v) => ckey(cornerXZ(v));
export function sideKey(e) { const [p, q] = sideEndsXZ(e); return edgeKey(ckey(p), ckey(q)); }

// The game's terrain names to the board's tile types.
export const TERRAIN = { fields: 'fields', forest: 'forest', quarry: 'quarry', fishery: 'fishing', clayPit: 'clay', desert: 'desert' };

// A tile's turn is cosmetic and the game doesn't keep it: made from the match's seed and the hex,
// so every player in an online match sees the same island.
export function tileRot(seed, q, r) {
  let h = (Math.imul(seed | 0, 0x9E3779B1) ^ Math.imul(q + 17, 0x85EBCA6B) ^ Math.imul(r + 31, 0xC2B2AE35)) >>> 0;
  h = Math.imul(h ^ (h >>> 16), 0x7FEB352D) >>> 0;
  h = Math.imul(h ^ (h >>> 15), 0x846CA68B) >>> 0;
  return (h ^ (h >>> 16)) % 6;
}

// init's tiles -> the island plan the viewer lays out ({q, r, type, num, rot}, like makeIsland)
export function planOf(init) {
  return init.tiles.map((t) => {
    const [q, r] = t.hex;
    return { q: q + 0, r: r + 0, type: TERRAIN[t.terrain] || 'desert', num: t.number ?? null, rot: tileRot(init.seed || 0, q, r) };
  });
}

// init's harbours -> where each pier stands: the middle of its land tile's wall on that side,
// facing out to sea, and its cargo (the resource's name, or any)
export const WALL = 0.857;                                    // a tile's centre to its wall face
export function harbourSpots(init) {
  const land = new Set(init.tiles.map((t) => t.hex[0] + ',' + t.hex[1]));
  return init.harbours.map((h) => {
    const [a, b] = h.side;
    const [l, s] = land.has(a[0] + ',' + a[1]) ? [a, b] : [b, a];
    const c = hexXZ(l[0], l[1]), o = hexXZ(s[0], s[1]);
    const len = Math.hypot(o.x - c.x, o.z - c.z);
    const dir = { x: (o.x - c.x) / len, z: (o.z - c.z) / len };
    return { mid: { x: c.x + dir.x * WALL, z: c.z + dir.z * WALL }, dir, kind: h.resource || 'any' };
  });
}

// Listening to the game, and answering it.
export function makeBridge(handlers) {
  const android = () => window.Board3D && typeof window.Board3D.postMessage === 'function';
  function send(type, data = null) {
    const msg = JSON.stringify({ type, data });
    if (android()) window.Board3D.postMessage(msg);
    else if (window.parent !== window) window.parent.postMessage(msg, location.origin);
  }
  function receive(raw) {
    let m;
    try { m = typeof raw === 'string' ? JSON.parse(raw) : raw; } catch { return; }
    const h = m && handlers[m.type];
    if (!h) return;
    try { h(m.data ?? null); } catch (e) { console.error('board3d', m.type, e); }
  }
  // only the page that holds this one, on the same site, may drive it
  addEventListener('message', (e) => { if (e.origin === location.origin && e.source === window.parent) receive(e.data); });
  window.board3d = { receive };
  return { send };
}
