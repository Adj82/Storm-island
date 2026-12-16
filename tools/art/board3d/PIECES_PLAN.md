# Pieces plan: Passage, Inn, Guildhall, Totem

Status: designed and approved (Dec 16); all built Dec 16 (see "As built" at the end); reviewed
by the user Dec 16 (looks and life approved; owner colour made stronger, see "After review"). Concept images: `design_refs/pieces/` (passage, inn,
guildhall, totem). Names are locked: Passage (was Tunnel), Inn (Bunker), Guildhall (Stronghold),
Home Inn (first Inn), Great Passage (award), Masons (card); Totem keeps its name.

## Shared rules

- Built procedurally in Blender (like the tiles: a `.py` per piece in this folder, run headless,
  exported to `../out/board3d/pieces/<piece>.glb`), simplified for the board: chunky shapes,
  clean silhouettes, few materials, low triangle counts (they repeat dozens of times).
- Same family as the tiles: grey fieldstone, dark tarred timber, slate, moss, wet surfaces,
  warm lantern glow (emissive only, no real lights; they would break the light budget).
- Owner's colour on one material named `player` (crimson in the concepts), recoloured in
  three.js per player. It must read from the straight-down view: always a roof ridge, plus roof
  edges on Inn and Guildhall.
- Scale (tile circumradius 1, edge length 1, villagers drawn at SIZE 2):
  Passage ~0.62 long x 0.085 wide x 0.06 high (doorways stop short of the corners, leaving room
  for an Inn); shaft head ~0.12 across; Inn footprint ~0.20 x 0.20, ridge ~0.24 high; Guildhall
  ~0.30 x 0.26, tower top ~0.42; Totem ~0.35 high on a ~0.10 base.
- Performance: every piece type is one InstancedMesh per material (like the tile statics in
  `island.js`), with the colour per instance; animated bits (smoke, weathervane, lamp glow) as
  cheap shared effects. Check with `?perf` on the full island with ~40 pieces.
- Viewer test mode replaces the old Bunker test mode: click an edge to place a Passage, a corner for an Inn,
  click an Inn to upgrade to a Guildhall, a tile to move the Totem. Placeholder hut is replaced.

## 1. Passage (concept: passage.png, nearly final)

- A low half-buried barrel vault of fieldstone along the tile edge, turf and moss over its back,
  a ridge of flat capstones in the player colour along the top.
- An arched doorway at each end: timber frame, small iron lantern glowing warm over the arch,
  dim warm glow inside, wet stones and a puddle at the threshold.
- Changes from the concept: slimmer and lower, simpler stonework, ends stop short of corners.
- Life: now and then a warm lamp glow travels from one doorway to the other (a moving emissive
  spot seen through the doorways and two small vent slits). No real light.
- Junction (no concept image; design from the Passage's style): where 2-3 Passages meet at a
  corner with no Inn, a small round fieldstone shaft head (well-like), rim capstones in the
  player colour, a wooden A-frame winch with rope and bucket, a small lantern.

## 2. Inn (concept: inn.png, nearly as is)

- Stone ground floor, dark tarred timber upper floor jettied out a little, steep slate roof,
  stone chimney, small warm windows, lantern by the door, crates, rain barrel, bench.
- Hanging sign in the player colour with the gold lantern emblem, no lettering.
- Change: roof ridge AND roof edges (barge boards, eaves trim) in the player colour, so the
  owner reads from straight above (the concept's thin ridge alone would not).
- Life: chimney smoke drifting with the shared wind (as the clay furnace), window glow flicker.
- Home Inn: the same Inn plus a small distinguishing mark (to decide when built, e.g. a hearth
  fire glow in the doorway or a second sign).

## 3. Guildhall (concept: guildhall.png, simplify a lot)

- Keep: stone hall with a timber upper floor (clearly the Inn grown up), steep slate roofs with
  red edges and ridges, the stone bell tower with an open belfry and a copper weathervane, two
  long banners in the player colour, the wooden hoist beam with a rope and cargo net, a few
  barrels by an arched door, warm windows.
- Drop: the arcade yard, most dormers, most clutter (noise at board size).
- Life: weathervane turns with the gusts, banners sway (sway shader), the bell swings when the
  Guildhall sends an Expedition (later, with the game hookup).

## 4. Totem (concept: totem.png, fix the symbolism)

- Keep: sea-bleached driftwood post, rope bindings, torn dark sailcloth, cairn of wet stones
  with shells and fish bones, faint teal-green glow from the carvings (the only cold light on
  the board, so it reads as wrong), invented spiral and wave carvings.
- Change: NO crossbar arms and NO ring of nails round the head (together they read as a
  crucifixion with a crown of thorns). The sailcloth hangs from one bent, broken spar; nails are
  driven into the body. Face more carved and stylised: deep eye slits glowing teal, not a
  realistic human face. Avoid any real culture's totem-pole look.
- Placement: stands beside the tile's number plaque (offset ~0.35 from the tile centre), so
  both stay visible.
- Life: the glow pulses slowly; rain streams down it; when it moves, a brief cold flash.

## As built (Dec 16)

- `pieces.py` models all six (Passage, junction shaft head, Inn, Home Inn, Guildhall, Totem);
  `export_pieces.py` writes them to one file, `../out/board3d/pieces.glb` (1.7 MB, textures at
  512 px, 500-2400 triangles a piece); `piece_preview.py` renders a row of them in Blender.
  Moving parts are named children (`guildhall_vane`, `guildhall_banners`, `totem_cloth`), chimney
  tops are empties (`inn_smoke`, `home_inn_smoke`, `guildhall_smoke`).
- `pieces.js` draws them in the viewer: one InstancedMesh per material per piece type, the owner's
  colour per instance, only the big parts casting shadows, one smoke system for every chimney.
  Cost on the full island (Radeon 780M, High): ~56 fps bare, ~54 with 64 pieces, ~53 with their
  ~40 workers too.
- Drawn bigger than the sizes above: buildings and Totem 1.5x, shaft heads 1.3x, Passages 1.25x
  wider and taller (`PIECE_SCALE` in pieces.js). At the planned sizes they read as dolls' houses
  next to the tiles' sheds and the workers (drawn at twice true size) and vanished from the top view.
- Home Inn mark: the door stands open on the hearth's glow, and a pennant in the owner's colour
  flies from the gable peak. The Guildhall got a chimney (smoke) on the hall's back slope.
- The Totem finds open, dry ground beside the number by itself (round it from the upper right).
- Life: chimney smoke in the shared wind, windows and lanterns flickering per building, a lamp
  carried through each Passage every 15 s (lights the doorways and vents as it passes; subtle),
  weathervane into the wind with gust swings, banners and the Totem's sailcloth blowing, the
  Totem's slow cold pulse with teal halos, and a cold flash when it moves.
- Viewer test mode: the Build button. A ring at a corner makes an Inn (a player's first is their
  Home Inn), click it again for a Guildhall, again to remove; a dash on an edge makes a Passage
  (click it to remove); a click inside a tile moves the Totem; shaft heads appear by themselves
  where 2+ Passages meet at an empty corner. URL: `?demo=1` (a game's worth on the island),
  `?b=0r,3bG,5gH` / `?p=1r,2b` / `?t=1` (one tile), `?pscale=` / `?wscale=` (sizes),
  `?workers=0`, `?pshadow=0` (cost checks).
- Not done yet: the bell swinging on an Expedition (game hookup), rain streaming down the Totem.

## After review (Dec 16)

The user found the owner hard to read from the top view. Changes:
- **Whole roofs in the owner's colour** on the Inn, Home Inn and Guildhall: a new material
  `owner_roof` (the slate texture lifted and greyed in Blender, tinted per player in three.js,
  `ROOF_GAIN` 1.4 so Cream reads pale and Gold golden). Ridge caps, barge boards and eaves stay
  solid owner colour. The Guildhall's bell-tower roof stays dark slate with owner-coloured hips,
  so from above it shows as a dark square with a coloured cross beside an L of coloured roofs:
  an Inn is a plain coloured rectangle.
- **Passages:** the thin ridge became a wide band of glazed tiles in the owner's colour, two
  courses each side following the vault (about half its width); the turf keeps clear of it.
- **Buildings drawn at 2x** (`PIECE_SCALE` inn/home_inn/guildhall 2; shaft heads 1.3, Passages
  [1, 1.25, 1.25] and the Totem 1.5 unchanged). Trade-off: they now crowd some tile landmarks
  (an Inn beside a windmill, for example).
- **Turn glow** (user's pick): at the start of a turn the player's pieces light up for 1.8 s, one
  soft swell. Their owner-coloured parts brighten a little (`ownerPatch`, a per-instance `aOwner`
  attribute and one shared uniform), and a pool of light in their colour spreads on the ground
  round each piece, an ellipse along each Passage (one additive instanced quad per piece, drawn
  over the ground; on the piece itself the tone mapping would turn a bright colour pale). The
  viewer's "Next turn" button now moves to the next player, snaps to the top view and plays it.
- **Home Inn mark** (user's pick): a broad gilded ridge with a finial at each gable instead of the
  owner-coloured ridge cap (`home_gilt`, faintly lit), so the Home Inn shows from straight above;
  the pennant stays.
