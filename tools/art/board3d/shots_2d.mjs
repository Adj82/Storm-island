// Photographs the 3D board for the 2D board's art: each terrain tile, the island's coast and sea,
// and the far sea behind it. tools/art/board2d_from_3d.py turns the photos into the 2D board's
// pictures (assets/isles/tiles/*.webp, assets/isles/board/sea.webp and scenery.webp).
//
//   cd tools/art && python -m http.server 8765            # in another terminal
//   cd <any scratch folder> && npm i puppeteer-core        # once; it is loaded from the folder you run in
//   node <repo>/tools/art/board3d/shots_2d.mjs <out dir> [chrome path]
//
// The 2D board is an orthographic view 33° above the horizon from the south (art.dart). The
// viewer's camera is pulled far back with a long lens so its view is all but orthographic, and
// aimed so the board's centre lands on each picture's anchor (assets/isles/sprites.json):
//  - tiles: one tile, 256 px per unit, 512 x 655 px shot at twice the size, over black and over
//    white so the picture's transparency can be worked out (the effects in post.js cannot draw
//    onto a clear background);
//  - sea: the match's island (the game's 19 hexes and 9 harbour sides) with its piers, surf, mist
//    and sea stacks, the tiles' tops and all on them taken away (the 2D board draws its own
//    tiles over them), 128 px per unit, 2560 x 1664;
//  - backdrop: the open sea, its haze and the far islands from low over the water, the island
//    itself moved out of sight, 1920 x 1080, the horizon 0.286 of the way down (MatchBackdrop).
// All are still (motion=0), without numbers or lightning.
import fs from 'fs';
import path from 'path';
import { createRequire } from 'module';

const { default: puppeteer } = await import(createRequire(path.join(process.cwd(), 'x.js')).resolve('puppeteer-core'));
const out = path.resolve(process.argv[2] || 'shots_2d');
// ONLY=tiles,sea,backdrop,pieces: just those parts
const only = new Set((process.env.ONLY || 'tiles,sea,backdrop,pieces').split(','));
const chrome = process.argv[3] || process.env.CHROME || '/usr/bin/google-chrome';
const base = process.env.VIEWER || 'http://127.0.0.1:8765/board3d/viewer.html';
const EL = 33 * Math.PI / 180;
const DIST = 400;                                   // the camera's distance: perspective under 0.3%

// the game's island (lib/isles/game.dart): its hexes and harbour sides are the same every match
const HEXES = [[-2, 0], [-2, 1], [-2, 2], [-1, -1], [-1, 0], [-1, 1], [-1, 2], [0, -2], [0, -1], [0, 0], [0, 1], [0, 2],
  [1, -2], [1, -1], [1, 0], [1, 1], [2, -2], [2, -1], [2, 0]];
const HARBOURS = [[[-2, -1], [-2, 0]], [[-1, -2], [0, -2]], [[1, -3], [1, -2]], [[2, -2], [3, -2]], [[2, 0], [3, -1]],
  [[1, 1], [2, 1]], [[-1, 3], [0, 2]], [[-2, 2], [-2, 3]], [[-3, 2], [-2, 1]]];
const island = (shift = 0) => ({
  seed: 3,
  tiles: HEXES.map(([q, r]) => ({ hex: [q + shift, r], terrain: 'desert', number: null })),
  harbours: HARBOURS.map((s) => ({ side: s.map(([q, r]) => [q + shift, r]), resource: null })),
  settings: { quality: 'high', numbers: 'off', motion: false },
});

// where the viewer must aim (it looks at (0, 0.05, z)) for the ground's centre to land ay px down
// a picture h px tall at ppu px per unit
const aimZ = (h, ay, ppu) => (0.05 * Math.cos(EL) - (ay - h / 2) / ppu) / Math.sin(EL);

fs.mkdirSync(out, { recursive: true });
const browser = await puppeteer.launch({
  executablePath: chrome, headless: 'new',
  args: ['--no-sandbox', '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'],
});
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function open(w, h, query, match) {
  const page = await browser.newPage();
  page.on('pageerror', (e) => console.log('page error:', e.message));
  await page.setViewport({ width: w, height: h, deviceScaleFactor: 1 });
  await page.goto(`${base}?${new URLSearchParams({ motion: 0, time: 2, dof: 0, vig: 0, lightning: 0, debug: 1, ...query })}`);
  if (match) {
    await page.waitForFunction(() => window.board3d, { timeout: 60000 });
    await page.evaluate((m) => window.board3d.receive(JSON.stringify({ type: 'init', data: m })), match);
    await page.waitForFunction(() => window.board3d.peek().ready, { timeout: 600000, polling: 1000 });
  } else {
    await page.waitForFunction(() => window.__camera && document.getElementById('loading').style.display === 'none',
      { timeout: 600000, polling: 1000 });
  }
  await page.evaluate(() => document.querySelectorAll('body > *:not(canvas)').forEach((e) => { e.style.display = 'none'; }));
  return page;
}

// the far camera: a long lens [h / ppu] units tall, and no haze (it would swallow the view)
const longLens = (page, h, ppu) => page.evaluate((h, dist, ppu) => {
  const cam = window.__camera;
  cam.near = dist - 40; cam.far = dist + 60;
  cam.fov = 2 * Math.atan(h / ppu / 2 / dist) * 180 / Math.PI;
  cam.updateProjectionMatrix();
  const fog = window.__scene.fog;
  if (fog.isFogExp2) fog.density = 0; else { fog.near = 1e4; fog.far = 2e4; }
}, h, DIST, ppu);

// ---- tiles ------------------------------------------------------------------------------------
for (const tile of !only.has('tiles') ? [] :  ['forest', 'fields', 'fishing', 'clay', 'quarry', 'desert']) {
  const S = 2, W = 512, H = 655, PPU = 256, AY = 358.22;
  const page = await open(W * S, H * S, {
    tile, el: 33, az: 0, numbers: 'off', sea: 0, horizon: 0, mist: 0, sky: 0,
    at: `0,${aimZ(H, AY, PPU)}`, zoom: 5.2 / DIST,
  });
  await longLens(page, H, PPU);
  await page.evaluate(() => window.__scene.traverse((o) => { if (o.isMesh && o.geometry?.parameters?.width === 200) o.visible = false; }));
  for (const bg of ['black', 'white']) {
    await page.evaluate((c) => { window.__scene.background.set(c); }, bg === 'black' ? 0x000000 : 0xffffff);
    await sleep(8000);                                // a few frames (software GL is slow), shadows settled
    await page.screenshot({ path: path.join(out, `${tile}_${bg}.png`) });
  }
  await page.close();
  console.log(tile, 'shot');
}

// ---- the coast and the sea --------------------------------------------------------------------
if (only.has('sea')) {
  const W = 2560, H = 1664, PPU = 128, AY = 896;
  const page = await open(W, H, { embed: 1, el: 33, az: 0, quality: 'high', at: `0,${aimZ(H, AY, PPU)}`, zoom: 13 / DIST }, island());
  await longLens(page, H, PPU);
  await page.evaluate(() => {
    window.__scene.traverse((root) => {
      // a tile type's copies (a harbour's hold its cargo): only the tiles' rock sides stay
      if (!root.userData.statics) return;
      let harbour = false;
      root.traverse((o) => { if (o.name && o.name.startsWith('cargo_')) harbour = true; });
      if (harbour) return;
      for (const g of [root, root.userData.statics]) g.traverse((o) => {
        if ((o.isMesh || o.isPoints || o.isSprite || o.isLine) && [].concat(o.material).every((m) => m.name !== 'cliff_rock')) o.visible = false;
        if (o.isPointLight) o.intensity = 0;
      });
    });
    // far things belong to the backdrop: the far islands, the ship and its lantern
    window.__scene.traverse((o) => {
      if (o.name === 'far_island' || o.name === 'far_ship') o.visible = false;
      if ((o.isSprite || o.isMesh) && o.material?.blending === 2 && o.parent?.children.some((c) => c.name === 'far_ship')) o.visible = false;
    });
  });
  await sleep(15000);
  await page.screenshot({ path: path.join(out, 'sea.png') });
  await page.close();
  console.log('sea shot');
}

// ---- the backdrop -----------------------------------------------------------------------------
if (only.has('backdrop')) {
  // the camera 8 units back and 1.2 up, looking down 8.85° (with the lens's 40° the horizon is
  // then 0.286 down the picture); the island 500 units away, out of sight
  const page = await open(1920, 1080, { embed: 1, el: 8.85, az: 0, quality: 'high', at: '0,0', zoom: 13 / 8 }, island(300));
  await page.evaluate(() => {
    const c = window.__camera; c.far = 400; c.updateProjectionMatrix();
    window.__scene.traverse((o) => { if (o.name === 'sea_stack') o.visible = false; });   // they stand by the island (sea)
  });
  await sleep(12000);
  await page.screenshot({ path: path.join(out, 'backdrop.png') });
  await page.close();
  console.log('backdrop shot');
}
// ---- the pieces -------------------------------------------------------------------------------
// One at a time on the match's island, everything else hidden: an Inn, Home Inn and Guildhall on
// the top corner of the middle tile, a Passage on each of its three upper sides (the 2D board's
// 30, 90 and 150 degree Passages), the shaft head where two Passages meet, for each player's
// colour; the Totem on the middle tile and a ruin on the top corner. Shot at 512 px per unit, the
// camera aimed at (AIM); board2d_from_3d.py cuts each piece out round its board point.
if (only.has('pieces')) {
  const W = 1600, H = 1600, PPU = 512, AIM = [0.2, -0.6];
  const top = [[0, 0], [0, -1], [1, -1]];
  const sides = { 30: [[0, 0], [0, -1]], 90: [[0, 0], [1, 0]], 150: [[0, 0], [1, -1]] };
  const colours = ['red', 'blue', 'gold', 'ivory'];
  const shots = [];
  for (let p = 0; p < 4; p++) {
    shots.push([`inn_${colours[p]}`, { buildings: [{ at: top, owner: p }] }]);
    shots.push([`inn_home_${colours[p]}`, { buildings: [{ at: top, owner: p, home: true }] }]);
    shots.push([`guildhall_${colours[p]}`, { buildings: [{ at: top, owner: p, guildhall: true }] }]);
    shots.push([`guildhall_home_${colours[p]}`, { buildings: [{ at: top, owner: p, guildhall: true, home: true }] }]);
    for (const [deg, side] of Object.entries(sides)) shots.push([`passage${deg}_${colours[p]}`, { passages: [{ side, owner: p }] }]);
    shots.push([`junction_${colours[p]}`, { passages: [{ side: sides[30], owner: p }, { side: sides[150], owner: p }] }, 'junction']);
  }
  shots.push(['totem', { totem: [0, 0] }]);
  shots.push(['ruin', { ruins: [top] }]);
  const page = await open(W, H, { embed: 1, el: 33, az: 0, quality: 'high', workers: 0, halos: 0, mist: 0, sea: 0, horizon: 0, sky: 0, winpools: 0, lights: 0,
    at: AIM.join(','), zoom: 13 / DIST }, island());
  await longLens(page, H, PPU);
  await page.evaluate(() => {
    // the tiles, the harbours and the sea: all hidden, their lights out
    window.__scene.traverse((root) => {
      if (!root.userData.statics) return;
      for (const g of [root, root.userData.statics]) g.traverse((o) => {
        if (o.isMesh || o.isPoints || o.isSprite || o.isLine) o.visible = false;
        if (o.isPointLight) o.intensity = 0;
      });
    });
    // and everything else but the pieces and the overlay (the ruins): the sea, the lanterns' light pools
    for (const c of window.__scene.children) if (!c.isLight && c.name !== 'pieces' && c.name !== 'overlay') c.visible = false;
  });
  for (const [name, state, hide] of shots) {
    await page.evaluate((st) => window.board3d.receive(JSON.stringify({ type: 'state', data: st })), state);
    await sleep(3000);
    if (hide === 'junction') {
      // only the shaft head: the two Passages leading to it, and their glow on the ground, hidden
      await page.evaluate(() => {
        const pieces = window.__scene.getObjectByName('pieces');
        const zero = new window.__camera.matrix.constructor().makeScale(0, 0, 0);
        pieces.traverse((o) => {
          if (!o.isInstancedMesh) return;
          if (o.geometry?.parameters?.width === 1) { o.setMatrixAt(0, zero); o.setMatrixAt(1, zero); o.instanceMatrix.needsUpdate = true; }
          else if (o.count === 2) o.visible = false;
        });
      });
    }
    for (const bg of ['black', 'white']) {
      await page.evaluate((c) => { window.__scene.background.set(c); }, bg === 'black' ? 0x000000 : 0xffffff);
      await sleep(4000);
      await page.screenshot({ path: path.join(out, `piece_${name}_${bg}.png`) });
    }
    console.log(name, 'shot');
  }
  await page.close();
}
await browser.close();
