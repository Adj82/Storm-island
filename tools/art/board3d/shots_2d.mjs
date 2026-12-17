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
for (const tile of ['forest', 'fields', 'fishing', 'clay', 'quarry', 'desert']) {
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
{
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
{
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
await browser.close();
