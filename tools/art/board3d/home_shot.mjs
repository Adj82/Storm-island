// Photographs the island for the home page and the menus (assets/isles/board/island.webp): the whole 3D
// board, low over the water from the south (15 degrees up), lanterns lit, without numbers, at
// 3200 x 1800 so the home page's dive into it stays sharp.
//
//   cd tools/art && python -m http.server 8765            # in another terminal
//   cd <any scratch folder> && npm i puppeteer-core        # once; it is loaded from the folder you run in
//   node <repo>/tools/art/board3d/home_shot.mjs <out.png> [chrome path]
//   python3 -c "from PIL import Image; Image.open('<out.png>').convert('RGB').save('assets/isles/board/island.webp', quality=84, method=6)"
//
// The game (lib/isles_ui/island_scene.dart) knows where the island stands on the picture
// (IslandPicture.island): move the camera here and that must change too.
import path from 'path';
import { createRequire } from 'module';

const { default: puppeteer } = await import(createRequire(path.join(process.cwd(), 'x.js')).resolve('puppeteer-core'));
const out = path.resolve(process.argv[2] || 'home_island.png');
const chrome = process.argv[3] || process.env.CHROME || '/usr/bin/google-chrome';
const base = process.env.VIEWER || 'http://127.0.0.1:8765/board3d/viewer.html';
const query = 'full=1&az=0&el=15&zoom=1.3&quality=high&numbers=off&colours=high&lightning=0';

const browser = await puppeteer.launch({
  executablePath: chrome, headless: 'new',
  args: ['--no-sandbox', '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'],
});
const page = await browser.newPage();
page.on('pageerror', (e) => console.log('page error:', e.message));
await page.setViewport({ width: 3200, height: 1800, deviceScaleFactor: 1 });
await page.goto(`${base}?${query}`, { timeout: 120000 });
await page.addStyleTag({ content: '#bar,#stats,#loading{display:none!important}' });
// software rendering draws about a frame a second: wait for the models, the lanterns and the
// numbers' fade to settle
await new Promise((r) => setTimeout(r, 60000));
await page.screenshot({ path: out });
await browser.close();
console.log('saved', out);
