# The 3D board (three.js)

A real-time 3D version of the Stormbound Isles board: a medieval island at night in a storm,
built from six terrain tiles modelled in Blender and brought to life in the browser. It runs as a
standalone page (pieces placed by hand) and, embedded, as the match board in the web app. See
[In the game](#in-the-game).

## Opening it

You need Python (or any static web server). three.js and its helpers are in `vendor/`.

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
| Quality | Auto / High / Balanced / Low (the full island only); Battery saver with `saver=1` |
| Colours (C) | Low (the original dark night) / Moderate (default) / High (brighter terrain colours) |
| Motion | pauses all animation |
| New island / Show full island | a new random island by the game's rules / one tile on its own |
| Flood / Volcano / Reckoning / All three | (these turn Sound on) play a disaster as a match would (the bar at the bottom; `demo=3` gives the Reckoning buildings to strike), leaving the tiles as the rules leave them |
| Warning | cycles the coming disaster's hint: a rougher, higher sea; smoke and glowing cracks at a crater; a violet sky with cloud turning and far lightning |

Useful address-bar switches (add `&name=value`): `demo=1` places a game's worth of pieces,
`seed=` picks the island, `quality=high|balanced|low`, `saver=1` (Battery saver),
`colours=low|moderate|high`, `numbers=off`, `docks=0` hides the harbours' marks, `roll=8` forces the roll, `flash=1` forces lightning,
`el=` `az=` `zoom=` `at=x,z` aim the camera, `perf=10000` prints a frame-time report, `debug=1` logs
workers, windows and harbours. `demo=3` places 16 buildings (4 Home Inns, 8 Inns, 4 Guildhalls) for
the Reckoning, `fxSpeed=0.25` plays the disasters in slow motion, `crater=q,r` fixes the Volcano's
crater, `disasters=0` turns them off. To compare costs: `fps=60` draws at that rate always (`0`: the
screen's), `dpr=1.5` fixes the sharpness, `msaa=4` the antialiasing samples, `fxaa=1` the cheap
smoothing.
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
| `plaque.py` | renders the 30 number plaques (the numeral, its odds as dots under it: 2 and 12 one, 6 and 8 five; then copy them to the app as WebP, `assets/isles/plaques`) |
| `export_tile.py` | builds one tile (or `harbour`) and exports it |
| `compress.sh` | makes the web copies the viewer loads: textures 1024 px WebP, then `share_textures.py` puts each picture once in `web/tex/` for all the models |
| `shots_2d.mjs` | photographs the tiles, the coast and sea, and the far sea from the 2D board's camera; `tools/art/board2d_from_3d.py` turns the photos into the 2D board's pictures |

Browser side (JavaScript modules, loaded by `viewer.html`):

| File | What |
|---|---|
| `viewer.html` | the page: loading, camera, input, buttons, layout of the island, the frame loop |
| `island.js` | still parts merged and instanced per tile type, the lantern light budget, a random island by the game's rules, quality levels |
| `anim.js` | each tile's life: wind sway, flicker, smoke, the mill, the boat, fish, sand, the harbour |
| `villager.js` `batch.js` | the workers (jointed figures with work loops) and drawing their like parts together |
| `pieces.js` | the players' pieces, owner colours, turn glow |
| `numbers.js` | the number plaques, the roll pop-up |
| `docks.js` | each harbour's trade over its pier (2:1 and the resource, or 3:1) and a line to each of the two corners that may use it, ringed, in the trade's colour (as the 2D board draws them) |
| `sky.js` | cloud shadows, the moon's clear spells, lightning, a disaster's tint of the sky |
| `disasters.js` | the disasters played out: the Flood's wave and drain, the Volcano's eruption and lava, the Reckoning's storm, bolts and shields; the camera's pull back; the looks they leave on the ground (standing water, ash and cracks, fresh silt and black soil for a tile at x2) and the coming disaster's hint. One particle draw, no new lights; runs only while something plays |
| `sea.js` `mist.js` `horizon.js` | waves and surf; mist and village smoke; far islands, sea stacks, the passing ship |
| `weather.js` `track.js` `grade.js` | weathered walls; cart tracks on the ground; per-terrain colour grade |
| `cloth.js` `flicker.js` `halos.js` `windowpools.js` | cloth in the wind; window flicker; glow round lights; light pools under windows |
| `post.js` | ambient occlusion, far blur, vignette, grade |
| `sound.js` | the island's sound, made in the browser; on the bare page also the disasters' sounds, the game's own files (`assets/sounds`, from `tools/sound/make_sounds.py`) fetched from `?sfx=` (default `../assets/assets/sounds/`, where the app's build keeps them; in a match the game plays them) |
| `PIECES_PLAN.md` | the pieces' design notes |

## Rebuilding the models

Blender 4.1 (free). From the repo root:

```sh
"<path to>/blender.exe" -b --factory-startup --python tools/art/board3d/export_tile.py -- forest   # or any tile, or harbour
"<path to>/blender.exe" -b --factory-startup -P tools/art/board3d/export_pieces.py
"<path to>/blender.exe" -b --factory-startup --python tools/art/board3d/plaque.py
bash tools/art/board3d/compress.sh            # then the web copies (needs Node and Python)
```

The first run downloads the textures (Poly Haven, CC0) into `tools/art/cache/`.

## Speed and heat

A board game needn't keep a laptop's graphics chip flat out, so the full island is paced
(viewer.html, `pace`): 30 frames a second, the screen's full rate while the camera moves, 20 after
10 s with no input and no news from the game, none while the game covers it (`settings.paused`: a
dialog, the pass & play curtain). High quality draws 2x antialiasing (post.js `LEVELS`) and at most
1.6 million pixels (island.js `QUALITY`: a 150% laptop screen at 1.25x instead of 1.5x); Auto steps
down a level when the chip can't keep the pace. Battery saver (`settings.saver`) is the Low level
(FXAA instead of hardware antialiasing, 1x pixels) at 20 frames a second.

Measured on a laptop with a Radeon 780M (integrated graphics), plugged in, full island with a
game's worth of pieces, the whole chip's power (about 10 W with a blank page):

| | Before (every refresh, 4x antialiasing, 1.5x pixels) | Now |
|---|---|---|
| Playing | 41 W (the chip's limit) | 21 W |
| Idle | 41 W | 17 W |
| A dialog over the board | 41 W | 10 W |
| Battery saver | | 14 W |

The camera turns at about 48 fps at High.

The download is about 20 MB as sent: 8 models (23 MB of geometry, which the server brotli-compresses
to about 8) and 53 pictures (11 MB). The tiles share most of their textures, so the pictures sit once
in `tex/` (`share_textures.py`) rather than inside each model, where they came to 28 MB; the viewer
fetches and decodes each once and keeps one copy on the graphics chip (`shareTextures`: 67
textures instead of 135). The embedded board's number plaques are the app's own WebP copies
(`assets/isles/plaques`), which the 2D board has usually fetched already. The app prefetches the
rest on its home screen (`frame_web.dart`, from the build's `files.txt`).

The game's own screens count too: on the web every Flutter frame redraws the whole page, so
nothing there may move at the screen's rate for long. The turn glow breathes three times and then
holds (`_Breathe`, about 11 W when it breathed all match), and the storms behind the menus move 30
times a second (`SlowLoop` in `lib/isles_ui/fx.dart`).

## In the game

Matches show this board by default on the web (the **3D board** setting at the table, the cube
button in the top bar or the ⋮ menu on a phone, switches to the 2D board). The 2D board shows
while the island loads, beneath the 3D board, which fades in over it once its first frame is
drawn; it takes over for good if the 3D board can't run (no WebGL 2, a model that fails to load, a
frame rate too low even at Low quality, a page that never answers, a GPU that keeps losing the
picture). A lost GPU context (`lost`) or a reloaded page shows the 2D board until the island is
back, never a black board.

Smoothness rules the page keeps (viewer.html):

- The canvas is only resized right before a draw (`resizeNow`): a resize clears it, and an
  undrawn cleared canvas is a black frame.
- Shaders are readied for every quality level's number of lantern lights at load (`warmUp`), so
  the automatic quality steps swap programs instead of rebuilding them mid-match.
- The camera eases by time (`EASE`), not by frame, so rotation glides the same at any frame rate.
- Nothing is allocated per frame for picking (`rayAt`, `groundHit`) or the view report.

How it fits together:

- The game embeds `viewer.html?full=1&embed=1` in an iframe (`lib/isles_ui/board3d.dart`,
  `lib/isles_ui/board3d/frame_web.dart`) and drives it with JSON messages. The game keeps the
  rules; the board draws what it is told and sends clicks back in the game's own coordinates.
- `bridge.js`: the messages, and the mapping from the game's hexes, corners and sides to the
  board's keys. `overlay.js`: what a match shows over the island (where you may click, Storm Wards,
  the coming disaster, ruins, a burst on struck tiles).
- `lib/isles_ui/board3d_messages.dart`: the game's side of the messages (`init`, `state`, `targets`,
  `events`), plain Dart so they are tested without a browser.
- Embed mode has no buttons, keys, demo or Build mode, and no Totem until the game places one.

| Game to board | When | Data |
|---|---|---|
| `init` | the board says `hello` | tiles, harbours, seed (the tiles' cosmetic turns), with the first `state`, `targets`, `settings` |
| `state` | every change | buildings, passages, ruins, totem, output (tiles at x0 / x2, and the disaster that did it), current, next (kind, tiles, crater) |
| `targets` | what may be clicked changes | player, corners, sides, tiles with a label |
| `events` | after `state` (before it when a disaster strikes, so the board shows the island as it was until the disaster reaches it) | build, ruin, totem, roll, strike, eruption, reckoning (each building and what befalls it: fall, crumble, or a Ward's or Home Inn's shield), announce, turn |
| `settings` | a setting changes | quality, saver, paused, colours, numbers, sound, motion |

Board to game: `hello`, `progress`, `ready`, `corner` / `side` / `tile` (the target's JSON as sent),
`hover`, `view` (each tile's centre on screen, for the card flights), `slow`, `error`, `lost`.

**In the build.** `bash tools/art/board3d/add_to_build.sh` after `flutter build web` copies the page
into `build/web/board3d/` and the models and their pictures into `build/web/board3d/models/v2/`
(Vercel: append `&& bash tools/art/board3d/add_to_build.sh` to the Build Command). Then the bare
page is also at
`/board3d/viewer.html?full=1&demo=1&models=models/v2/&plaques=../assets/assets/isles/plaques/&plaqueType=webp`.
When a model changes, bump the `v2` in the script and in `frame_web.dart`, so browsers fetch it
again (`vercel.json` lets them keep the models for a year).

**three.js** loads from `vendor/` (the exact versions; refresh with `bash vendor.sh`), not a CDN.

**Checking it.**

- `flutter test test/isles_ui/board3d_test.dart`: the messages against replayed matches, and the key
  round trip (every corner and side of a match lands on a key the board makes; needs Node).
  `node test/keys.mjs` runs the round trip alone.
- `flutter test tools/art/board3d/make_replay_test.dart` records a bot match as messages; then
  `replay.html` (served from `tools/art`, like the viewer) steps the board through it (arrow keys,
  space to play, `?step=120`).
- The app with a bot match and 3D on: `?isles=hbbb&seed=5` (add `&auto=60` to jump ahead).

Still to do: the Android app (a WebView with the same messages), the peek card on hover, the
harvest animation per tile, per-kind disaster effects, and measuring phones.
