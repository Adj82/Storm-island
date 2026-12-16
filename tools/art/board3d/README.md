# The 3D board (three.js)

A real-time 3D version of the Stormbound Isles board: a medieval island at night in a storm,
built from six terrain tiles modelled in Blender and brought to life in the browser. It is a
**standalone page**, not part of the Flutter app yet: it shows the board, pieces placed by hand
and the effects, but it does not follow a real match. See [Joining it to the game](#joining-it-to-the-game).

## Opening it

You need Python (or any static web server) and internet the first time (three.js and its
helpers load from the jsDelivr CDN, see the importmap in `viewer.html`).

```sh
cd tools/art
python -m http.server 8765
```

Then open in Chrome or Edge:

- the full island: http://127.0.0.1:8765/board3d/viewer.html?full=1
- one tile: http://127.0.0.1:8765/board3d/viewer.html?tile=forest (forest, fields, fishing, clay, quarry, desert)

Double-clicking `viewer.html` does not work: a page opened from disk may not load its own
model files.

The models it loads are already in the repo: `tools/art/out/board3d/web/*.glb` (textures shrunk
to 1024 px WebP) and the number plaques `tools/art/out/board3d/plaques/*.png`. Everything else in
`tools/art/out/` stays out of git.

## Using it

Left clicks are for playing (building). To look round: middle-drag turns and tilts (Shift +
middle-drag moves), the wheel zooms; on a touchpad, two-finger swipe turns and tilts, pinch zooms,
Shift + swipe moves; on a touch screen, two fingers turn and pinch, three fingers move.
Double-click for the top view.

| Button / key | What it does |
|---|---|
| Numbers: auto / always / off (N) | auto: the numbers show while you play (one finger, cursor on the island) and fade when you look round (two fingers, zoom) |
| Output: normal / mixed | shows the plaques' three states (x0 cracked, x1, x2 glowing) |
| Build: on / off | click a corner for an Inn (the first per player is the Home Inn), again for a Guildhall, again to remove; a side for a Passage; a tile to move the Totem |
| Player | whose pieces you place |
| Next turn | the next player's pieces glow for a moment; the camera stays put |
| Roll (R) | rolls the dice: the rolled number's plaques pop up, a 7 flashes the Totem |
| Sound | sea, wind, windmill creaks, a distant bell, thunder after lightning (remembered; starts on the first click) |
| Quality | Auto / High / Balanced / Low (the full island only) |
| Colours (C) | Low (the original dark night) / Moderate (default) / High (brighter terrain colours) |
| Motion | pauses all animation |
| New island / Show full island | a new random island by the game's rules / one tile on its own |

Useful address-bar switches (add `&name=value`): `demo=1` places a game's worth of pieces,
`seed=` picks the island, `quality=high|balanced|low`, `colours=low|moderate|high`, `numbers=off`,
`roll=8` forces the roll, `flash=1` forces lightning, `el=` `az=` `zoom=` `at=x,z` aim the camera,
`perf=10000` prints a frame-time report, `debug=1` logs workers, windows and harbours.
Each effect can be switched off to compare: `sea=0 mist=0 smoke=0 finish=0 dof=0 weather=0 tracks=0
cloth=0 flicker=0 winpools=0 halos=0 harbours=0 horizon=0 sky=0 clouds=0 lightning=0 post=0
workers=0 batch=0 grade=0`, `rain=1` brings back the falling rain, `raw=1` loads Blender's full-size
exports (only on a machine that has them).

## The files

Blender side (Python, run headless; each tile is a script):

| File | What |
|---|---|
| `common.py` | shared helpers: the hex plinth, materials (Poly Haven textures, downloaded to `tools/art/cache/`), scattering that keeps clear of the cart tracks |
| `forest.py` `fields.py` `fishing.py` `clay.py` `quarry.py` `desert.py` | the six tiles |
| `props.py` `lived.py` `lived_tiles.py` | small props; lived-in details (washing lines, well, beehives, camp...) and where they stand |
| `harbour.py` | the harbour pier, with its six kinds of cargo |
| `pieces.py` `export_pieces.py` | Inn, Home Inn, Guildhall, Passage, shaft head, Totem |
| `plaque.py` | renders the 30 number plaques |
| `export_tile.py` | builds one tile (or `harbour`) and exports it |
| `compress.sh` | makes the web copies the viewer loads |

Browser side (JavaScript modules, loaded by `viewer.html`):

| File | What |
|---|---|
| `viewer.html` | the page: loading, camera, input, buttons, layout of the island, the frame loop |
| `island.js` | still parts merged and instanced per tile type, the lantern light budget, a random island by the game's rules, quality levels |
| `anim.js` | each tile's life: wind sway, flicker, smoke, the mill, the boat, fish, sand, the harbour |
| `villager.js` `batch.js` | the workers (jointed figures with work loops) and drawing their like parts together |
| `pieces.js` | the players' pieces, owner colours, turn glow |
| `numbers.js` | the number plaques, the roll pop-up |
| `sky.js` | cloud shadows, the moon's clear spells, lightning |
| `sea.js` `mist.js` `horizon.js` | waves and surf; mist and village smoke; far islands, sea stacks, the passing ship |
| `weather.js` `track.js` `grade.js` | weathered walls; cart tracks on the ground; per-terrain colour grade |
| `cloth.js` `flicker.js` `halos.js` `windowpools.js` | cloth in the wind; window flicker; glow round lights; light pools under windows |
| `post.js` | ambient occlusion, far blur, vignette, grade |
| `sound.js` | all the sound, made in the browser |
| `PIECES_PLAN.md` | the pieces' design notes |

## Rebuilding the models

Blender 4.1 (free). From the repo root:

```sh
"<path to>/blender.exe" -b --factory-startup --python tools/art/board3d/export_tile.py -- forest   # or any tile, or harbour
"<path to>/blender.exe" -b --factory-startup -P tools/art/board3d/export_pieces.py
"<path to>/blender.exe" -b --factory-startup --python tools/art/board3d/plaque.py
bash tools/art/board3d/compress.sh            # then the web copies (needs Node)
```

The first run downloads the textures (Poly Haven, CC0) into `tools/art/cache/`.

## Speed

Measured on a laptop with a Radeon 780M (integrated graphics), full island with a game's worth
of pieces, High quality: about 39 fps; one tile: 60+. The download is about 55 MB in all.

## Joining it to the game

Right now the page keeps its own state: `buildings` (corner -> Inn / Home Inn / Guildhall and
owner), `passages` (side -> owner), `totem` (which tile), `player`, and the plaques' output per
tile (`placeNumbers`). To show a real match it needs the game to drive those:

- the island: tile types and numbers from the match instead of `makeIsland(seed)` (`island.js`
  already follows the game's rules, so the layouts look alike);
- after each action: set `buildings`, `passages` and `totem`, then call `pcs.set(pieceList())`;
- a roll: `numbers.roll(n)`; a new turn: what the Next turn button does;
- Floods and Volcanoes: the plaques' state (0, 1, 2) per tile, as `placeNumbers` sets them;
- the harbours: their kinds from the match (`placeHarbours` uses the game's placement rule with
  its own shuffle).

Two ways to put it in the app: embed the page (on the web an iframe / HtmlElementView, on
Android a WebView) and talk to it with messages, or rebuild the board with Flutter's own 3D
tools. The first keeps all of this as it is.
