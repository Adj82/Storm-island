# Pieces plan: Passage, Inn, Guildhall, Totem

Status: designed and approved (Dec 16), not built yet. Build when asked, one piece at a time,
each shown for review before the next. Concept images: `design_refs/pieces/` (passage, inn,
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
- Viewer test mode extends the Bunker mode: click an edge to place a Passage, a corner for an Inn,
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
