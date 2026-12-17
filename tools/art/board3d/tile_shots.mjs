// Photographs the 3D board's six tiles from the 2D board's camera, for the 2D board's tile art
// (tools/art/tile_sprites.py turns the photos into assets/isles/tiles/*.webp).
//
//   cd tools/art && python -m http.server 8765            # in another terminal
//   npm i --prefix /tmp/shots puppeteer-core               # once
//   NODE_PATH=/tmp/shots/node_modules node tools/art/board3d/tile_shots.mjs [out dir] [chrome path]
//
// The 2D board is an orthographic view 33° above the horizon from the south, 256 px per world
// unit, each tile picture 512 x 655 px with the tile's centre at (256, 358.22) (see
// assets/isles/sprites.json). The viewer is opened on one tile, still (motion=0), without sea,
// sky, mist or numbers, and its camera pulled far back with a long lens so the view is all but
// orthographic. Each tile is shot twice, over black and over white, so the picture's
// transparency can be worked out (the effects in post.js cannot draw onto a clear background).
// The shots are twice the final size, for a clean downscale.
import puppeteer from 'puppeteer-core';
import fs from 'fs';
import path from 'path';

const out = process.argv[2] || 'tools/art/out/tile_shots';
const chrome = process.argv[3] || process.env.CHROME || '/usr/bin/google-chrome';
const base = process.env.VIEWER || 'http://127.0.0.1:8765/board3d/viewer.html';
const TILES = ['forest', 'fields', 'fishing', 'clay', 'quarry', 'desert'];
const S = 2, W = 512, H = 655, PPU = 256, AY = 358.22, EL = 33 * Math.PI / 180;
const DIST = 400;                                   // the camera's distance: perspective under 0.3%

// The viewer aims at (0, 0.05, z): pick z so that it lands mid-picture and the tile's centre
// on the ground lands on the anchor.
const aimZ = (0.05 * Math.cos(EL) - (AY - H / 2) / PPU) / Math.sin(EL);

fs.mkdirSync(out, { recursive: true });
const browser = await puppeteer.launch({
  executablePath: chrome, headless: 'new',
  args: ['--no-sandbox', '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'],
});
for (const tile of TILES) {
  const page = await browser.newPage();
  page.on('pageerror', (e) => console.log(tile, 'page error:', e.message));
  await page.setViewport({ width: W * S, height: H * S, deviceScaleFactor: 1 });
  const q = new URLSearchParams({
    tile, el: 33, az: 0, motion: 0, time: 2, numbers: 'off', sea: 0, horizon: 0, mist: 0, sky: 0,
    dof: 0, vig: 0, debug: 1, at: `0,${aimZ}`, zoom: 5.2 / DIST,
  });
  await page.goto(`${base}?${q}`);
  await page.waitForFunction(() => window.__camera && document.getElementById('loading').style.display === 'none',
    { timeout: 600000, polling: 1000 });
  await page.evaluate((h, dist, ppu) => {
    document.querySelectorAll('body > *:not(canvas)').forEach((e) => { e.style.display = 'none'; });
    const cam = window.__camera;
    cam.near = dist - 20; cam.far = dist + 20;
    cam.fov = 2 * Math.atan(h / ppu / 2 / dist) * 180 / Math.PI;
    cam.updateProjectionMatrix();
    const fog = window.__scene.fog;                   // the night haze would swallow a far camera's view
    if (fog.isFogExp2) fog.density = 0; else { fog.near = 1e4; fog.far = 2e4; }
    window.__scene.traverse((o) => { if (o.isMesh && o.geometry?.parameters?.width === 200) o.visible = false; });   // the sea plane
  }, H, DIST, PPU);
  for (const bg of ['black', 'white']) {
    await page.evaluate((c) => { window.__scene.background.set(c); }, bg === 'black' ? 0x000000 : 0xffffff);
    await new Promise((r) => setTimeout(r, 8000));    // a few frames (software GL is slow), shadows settled
    await page.screenshot({ path: path.join(out, `${tile}_${bg}.png`) });
  }
  await page.close();
  console.log(tile, 'shot');
}
await browser.close();
