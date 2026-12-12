# Stormbound Isles (working title)

A build-and-trade game for 3–4 players on a small hex island, built with Flutter. Build Tunnels,
Bunkers and Strongholds to reach 10 points, while Floods and Volcanoes change what the land
produces and the Apocalypse threatens to flatten what you built. Lore cards (Storm Wards, Totem
Calls, Relics…) and two awards (Great Tunnel, Island Warden) add Catan-style twists.

- **Start here:** [docs/GAME_GUIDE.md](docs/GAME_GUIDE.md): the complete gameplay, why each rule
  exists, what is built, what is next.
- **Short rulebook:** [docs/GAME_DESIGN_DOCUMENT.md](docs/GAME_DESIGN_DOCUMENT.md).
- **Online play (Quick Match, private rooms) and its Firebase setup:** [docs/ONLINE.md](docs/ONLINE.md).
- **Live:** https://stormisland.vercel.app (Vercel builds every push to `main`).

## Layout

```
One Flutter package at the repo root:

lib/isles/            Pure-Dart rules engine and bot (every rule number in rules.dart)
lib/isles_ui/         Screens: home, the table (board, corner cards, dock), rules sheet, online screens, sounds
lib/online/           Online play: rooms, Quick Match, private rooms (Firebase Firestore; see docs/ONLINE.md)
lib/core/             The app shell and the settings kept on the device
test/                 Engine, screen and online tests
bin/isles_sim.dart    Balance simulator (bot-only matches)
tools/                Art pipeline, sound tools, board screenshots, Firestore rules test
docs/                 GAME_GUIDE.md, GAME_DESIGN_DOCUMENT.md, ONLINE.md
```

The first design (factions, a hidden Salvager, its own WebSocket server) was replaced on Dec 9, 2026
and its code was removed on Dec 12, 2026; it is still in the git history before that date.

## Requirements

- Flutter 3.47+ (includes Dart 3.13+)

## Common commands

```sh
# everything from the repo root
flutter pub get                               # once
flutter test                                  # all tests
dart run bin/isles_sim.dart --games 1000 --players all # balance report

flutter run -d chrome                         # play in the browser (pass & play; any seat can be a bot)
flutter build web                             # static site in build/web
flutter build apk                             # Android (needs the Android SDK licenses accepted)
```

While developing on the web, `?isles=hbbb&seed=3&auto=120` opens a match directly
(`h` = person, `b` = bot) with the bots having played the first 120 moves.

## How the engine works

- `Game(GameConfig(seed: …, names: […]))` builds the island; `validate(action)` explains why a
  move is not allowed; `apply(action)` performs it.
- Every random choice comes from seeded generators, so a match is fully described by its seed,
  names and list of moves: `Game.replay(config, actions)` rebuilds it, and every move is JSON.
  Online play relies on this: every device replays the room's moves.
- Every tunable number lives in `lib/isles/rules.dart`.

## Status

See [docs/GAME_GUIDE.md](docs/GAME_GUIDE.md), sections 5–8.
