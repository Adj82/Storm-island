# Stormbound Isles: the complete game, where it stands, and what comes next

> Written Dec 10, 2026 for everyone working on the game. Read this first.
> **New names (Dec 16, 2026)**, in the game, the code and these docs: Tunnel → **Passage**, Bunker → **Inn**,
> Stronghold → **Guildhall**, Home → **Home Inn**, Great Tunnel → **Great Passage**, Sappers → **Masons**,
> Apocalypse → **the Reckoning**. Old saved matches still load.
> The short rulebook is [GAME_DESIGN_DOCUMENT.md](GAME_DESIGN_DOCUMENT.md); this guide explains the same rules in
> more depth, says **why** each decision was made, what is already built, and what is still to do.

---

## Contents
1. [The big change](#1-the-big-change)
2. [The game in one minute](#2-the-game-in-one-minute)
3. [Complete gameplay](#3-complete-gameplay)
4. [Why the rules are the way they are](#4-why-the-rules-are-the-way-they-are)
5. [What is built today](#5-what-is-built-today)
6. [What is not built yet](#6-what-is-not-built-yet)
7. [Scope and roadmap](#7-scope-and-roadmap)
8. [Open decisions](#8-open-decisions)
9. [For developers](#9-for-developers)
10. [Balance numbers](#10-balance-numbers)
11. [Glossary](#11-glossary)

---

## 1. The big change

On **Dec 9, 2026 the game was redesigned from scratch.** The earlier design (5 factions, a hidden Salvager
traitor, shared defence projects, a collapse track, 7 disaster types, 12 fixed rounds) was too complex to
understand quickly, so it was dropped. **The new design is now the official game.**

What that means for the code:
- The **new game** lives in new folders: `lib/isles` (rules engine) and `lib/isles_ui` (screens). It is what the app
  opens on.
- The **old game** was removed from the code on Dec 12, 2026, once online play ran on the new rules (it is in
  the git history before that).
- The table screen uses a `Cubit` from `flutter_bloc`.

---

## 2. The game in one minute

3–4 players settle a small island of 19 hex tiles surrounded by sea. Each tile produces one of 5 resources when
its number is rolled. Players connect corners with **Passages**, build **Inns** (1 point) on corners, and upgrade
them to **Guildhalls** (2 points). **First to 10 points wins.**

Rolling a **7** lets you move the **totem** to any other tile and take 1 resource from a rival with a building there.

Every 5 rounds a disaster strikes, always announced one round before:
- a **Flood** swamps the whole coast;
- a **Volcano** erupts on one tile and buries the tiles around it;
- either one **also hits the tile the totem stands on**;
- or, more and more likely as the game goes on, the **Reckoning** flattens buildings.

Floods and Volcanoes don't destroy anything. They change **what tiles produce** for the next 5 rounds: some tiles
go silent, some produce double. The Reckoning is the only thing that destroys buildings, and only your **Home Inn**
and your **Guildhalls** (which drop back to Inns) survive it.

---

## 3. Complete gameplay

### 3.1 The island
- **19 land tiles** in a hexagon: 1 centre tile, a middle ring of 6, and a coast of 12. Sea all around.
- **Terrain and what it produces:**

  | Terrain | Count | Produces |
  |---|---|---|
  | Fields | 4 | Wheat |
  | Forest | 4 | Wood |
  | Fishing grounds | 4 | Fish (anywhere on the island since Dec 13, 2026) |
  | Clay pit | 3 | Clay |
  | Quarry | 3 | Stone |
  | Desert | 1 | nothing |

- **Number tokens** on every tile except the Desert: 2, 3, 3, 4, 4, 5, 5, 6, 6, 8, 8, 9, 9, 10, 10, 11, 11, 12. No 7.
  The dots under a number show how often it comes up (6 and 8 most often, shown in red). **A 6 or 8 is never
  next to another 6 or 8.**
- **Corners** (54) hold buildings; **sides** (72) hold Passages.
- **9 harbours** sit on coast sides (section 3.8).
- **Each match has an island number (seed).** The same number always gives the same island, harbours and dice.

### 3.2 Resources and costs

Since Dec 12, 2026 the costs follow Catan's (Adhiraj): Wood is lumber, Clay brick, Wheat grain, Fish wool and
Stone ore.

| Build | Cost | Points | Limit | Catan's |
|---|---|---|---|---|
| Passage | 1 Wood + 1 Clay | 0 | 15 per player | Road |
| Inn | 1 Wood + 1 Clay + 1 Wheat + 1 Fish | 1 | 5 per player | Settlement |
| Guildhall (upgrades an Inn) | 3 Stone + 2 Wheat | 2 | 4 per player | City |
| Lore card | 1 Stone + 1 Fish + 1 Wheat | – | 34 in the deck | Development card |

### 3.3 Setup
1. Order is a **reversed snake** (Dec 14, 2026, for fairness): with 4 players, 4-3-2-1 then 1-2-3-4. The last seat
   places first, player 1 places twice in a row and then takes the first turn, so nobody gets both the best spot and
   the first turn. In bot games this took player 1's win rate from 38% to 33% with 3 players (25% with 4).
2. Each placement is **one Inn plus one free Passage touching it**.
3. A starting Inn needs a free corner with **no building on any neighbouring corner** (the corner rule).
4. Your **first Inn is your Home Inn** (marked "H"). The Reckoning can never destroy it.
5. Your **second Inn gives you 1 of each resource** on the tiles around it, so you start with up to 3 cards.
6. When everyone has placed both, **round 1** starts with player 1.

### 3.4 A turn
A **round** = every player takes one turn. On your turn:
1. **Roll two dice.** Every tile showing that number produces for everyone (not just you):
   - each **Inn** on its corners gets **1** of its resource;
   - each **Guildhall** gets **2**;
   - all multiplied by the tile's disaster multiplier that round (×0, ×1 or ×2, section 3.9).
   - **A 7 produces nothing.** Instead you must **move the totem** before doing anything else (section 3.12).
2. Then do any of these, in any order, as often as you can afford:
   - **build** a Passage, Inn or Guildhall;
   - send **Expeditions** from your Guildhalls (section 3.7);
   - **buy** a lore card, or **play** one (at most one a turn, section 3.13);
   - **trade** with the bank, a harbour or another player (section 3.8).
3. **End your turn.**

### 3.5 Building rules
- **Passage:** must continue your network: it touches one of your buildings, or one of your Passages **through a
  corner that has no rival building on it** (a rival's building blocks your Passage from passing through).
- **Inn:** on a free corner that **touches one of your Passages**, with **no building on any neighbouring corner**.
- **Guildhall:** upgrades one of **your own Inns** (including your Home Inn, which then stays your home: a Home Guildhall).

### 3.6 Production example
Tile "Forest 8". Asha has an Inn on one of its corners and Ben a Guildhall on another. An 8 is rolled:
- normally Asha gets 1 Wood, Ben 2 Wood;
- if a Flood made the forest **Rich** this round (×2), Asha gets 2 and Ben 4;
- if a Volcano **stopped** it this round (×0), nobody gets anything.

### 3.7 Expeditions
- After rolling, **each Guildhall you own can send one Expedition** that turn (2 Guildhalls = 2 Expeditions).
- Choose **any resource tile next to that Guildhall**. The Expedition brings back **what the tile makes this
  round**: 1 normally, **2 if the tile is rich (×2), nothing if it is stopped (×0)**.
- It does not need the tile's number to be rolled. It is a Guildhall's guaranteed extra income, and the
  reason a Guildhall is worth more than 2 Inns.
- On screen every eligible tile shows "+0", "+1" or "+2" before you choose.

### 3.8 Trading and harbours
- **Bank:** 4 of one resource → 1 of any other.
- **Harbours:** 9 along the coast, evenly spaced, kinds shuffled each match:
  - 4 **general** harbours: **3 → 1** for any resource;
  - 5 **special** harbours, one per resource: **2 → 1** for that resource.
- You use a harbour if **one of your buildings is on either of its 2 corners**. Your best rate is used
  automatically.
- **Disasters never affect harbours.**
- **Player trades:** on your turn, offer any mix of resources to one, several or all other players in exchange for
  any mix of theirs. With several, each is asked in turn (seat order) and the first to accept takes it.
  They accept, decline, or send back a counter-offer (a changed trade); you can then accept, decline or counter
  again, up to 3 counters per trade, after which it must be accepted or declined. You can withdraw an offer while
  they decide. Only the player whose turn it is can start offers, at most 3 a turn (this also stops a player online from
  stretching their turn timer with endless offers). (Bots accept or decline counters, but do not send
  their own.)

### 3.9 Disasters (Flood and Volcano)

**Timing.** An event strikes at the start of every 5th round (5, 10, 15, …) and is **announced at the start of
the round before** (4, 9, 14, …). During the warning round the board outlines every tile that will be hit, so
players can prepare (build elsewhere, trade, pick Expedition targets).

**Which event.** The game first rolls for the Reckoning (section 3.10). If it is not the Reckoning, Flood and
Volcano are 50/50 at first; since Dec 13, 2026 (Adhiraj: "5–6 disasters were all Floods") whichever of the two
has been announced less often in this match comes next, and a tie is a coin toss. So Floods and Volcanoes take
turns, and every match with two or more of them sees both.

**Where it hits:**
- **Flood:** **all 12 coast tiles** at once, because the sea surrounds the island. Fishing grounds can lie anywhere,
  so only the ones on the coast get the Flood's Rich bonus; inland ones are untouched unless the totem stands on
  one (confirmed Dec 16, 2026).
- **Volcano:** erupts on one tile, the **crater**, and hits the crater **plus every land tile touching it** (up to 7
  tiles). All of them are treated the same. Craters are **likelier towards the middle**, like a real volcanic
  island: weight 6 for the centre tile, 3 for each middle-ring tile, 1 for each coast tile. (In practice craters
  land about 17% centre, 50% middle ring, 33% coast.)
- **Plus the totem's tile:** once anyone has rolled a 7, the tile the totem stands on **when the disaster
  strikes** is hit as well, wherever it is (section 3.12). If it is already inside the area, nothing extra happens.
  So a 7 during the warning round can still change the added tile.

**What it does.** Every hit tile follows a **5-round pattern** that multiplies its production, starting the round
it strikes. After 5 rounds the tile is back to normal, just before the next event can arrive.

| Pattern | Round 1 | Round 2 | Round 3 | Round 4 | Round 5 | Total over 5 rounds |
|---|---|---|---|---|---|---|
| **Rich** | ×2 | ×2 | ×1 | ×1 | ×1 | 7 (normal is 5) |
| **Reborn** | ×0 | ×0 | ×2 | ×2 | ×1 | 5, but delayed |
| **Shaken** | ×0 | ×0 | ×1 | ×1 | ×1 | 3 |

**Which pattern each resource gets:**

| Resource | Flood | Volcano | Story |
|---|---|---|---|
| Wheat | Shaken | Reborn | Floods drown crops; volcanic ash makes soil fertile again |
| Wood | Rich | Shaken | Water feeds forests; lava burns them |
| Stone | Shaken | Rich | Floods bury quarries; eruptions throw up new rock |
| Fish | Rich | Shaken | Floods bring fish in; hot water drives them away |
| Clay | Reborn | Shaken | Floods leave fresh clay once the water drains |

Every resource has **one disaster that helps it and one that hurts it**.

**Example.** A Volcano strikes in round 10 on a Fields tile: Wheat is Reborn, so that field makes nothing in rounds
10 and 11, double in rounds 12 and 13, and normal from round 14.

**On screen:** a stopped tile is darkened with "×0", a rich tile has a gold border and "×2", and a strip of 5 small
boxes under the tile shows the pattern with the current round outlined.

### 3.10 The Reckoning

**How likely.** At each announcement:

| Situation | Chance it is the Reckoning |
|---|---|
| The first event of the match (round 5) | 0% |
| For each Flood or Volcano since the last Reckoning | +40% |
| Maximum | 80% |
| The event right after the Reckoning | 5% (back-to-back is rare) |

Without any Reckoning yet: round 5 → 0%, round 10 → 40%, round 15 and later → 80%.
The top bar always shows the current chance and when the next announcement comes.

**What it does.** It hits **buildings, not tiles**:
- every **Guildhall drops to an Inn** and survives (its owner loses 1 point for each);
- every **other Inn is destroyed** and its corner becomes free again, **except Home Inns**;
- **Passages are not touched**, so you can rebuild quickly on your old network.

Points always come from the buildings you have **now**, so destroyed buildings take their points with them.
**The game continues** after the Reckoning.

### 3.11 Winning
- Points: Inn 1, Guildhall 2, each award 2 (section 3.14) and each hidden Ancient Relic 1.
- **Equal turns** (Dec 14, 2026, "everything should be fair"): when anyone reaches 10 points, that round becomes the
  **final round** and is played to its end, so everyone has had the same number of turns. Then the highest score
  wins; on a tie, whoever reached 10 first. If nobody holds 10 any more when the round ends, the game goes on.
- There is no round limit.

### 3.12 The totem (rolling a 7)

Decided Dec 10, 2026.

- When you roll a **7**, nothing is produced. First, **everyone holding more than 7 resource cards discards half**
  (rounded down), in seat order from the roller, choosing which (Catan's rule, Dec 13, 2026).
- You **must move the totem** (to a different tile) before you build, trade or end your turn.
- Put it on **any other land tile** you like, the desert included. It must leave the tile it stands on (Dec 18:
  the table never let a person keep it in place, so the rules and bots now follow the same rule).
- Then **take 1 resource at random** from one rival who has an Inn or Guildhall on a corner of that tile. If
  several rivals are there, **you choose** whom to take from. Rivals with an empty hand can't be picked. If nobody
  can be robbed, the totem just moves.
- The totem **never stops a tile producing.**
- Disasters strike **as usual** (a Flood on the whole coast, a Volcano on its crater by the area-wise odds and the
  tiles around it, section 3.9). The totem **adds one tile**: the tile it stands on when the disaster strikes is
  hit too, with that disaster's pattern. Moving it during the warning round changes which tile is added.
  The Reckoning ignores the totem.
- Before the first 7 there is no totem on the island, so nothing is added.

**Bots** put the totem where adding that tile to the next disaster will hurt rivals' production most and their own least (rivals'
Guildhalls count double), prefer tiles where they can take a resource, and take from the rival with the most
points.

**On screen:** after your 7 every tile lights up ("Totem", or "Totem +1" where you can take a resource); tap one,
and pick a player if more than one could be robbed. The totem is drawn on its tile, and the warning outline
follows it.

### 3.13 Lore cards (development cards)

Added Dec 12, 2026 (Adhiraj): Catan's development cards, with far fewer Totem Calls than Catan has Knights and
the Storm Ward in their place. Since Dec 18, 2026 (Adhiraj: "implement what you think is best" on the
[lore card concepts](https://claude.ai/artifact/ArjqRh743MdCNKCi8eeFMR)) the deck has 34 cards in five
families, and six new cards play with the storm clock. Buy the top card for 1 Stone + 1 Fish + 1 Wheat.

| Card | Family | In the deck | What it does | Catan's |
|---|---|---|---|---|
| Storm Ward | Storm | 7 | Guard one of your buildings, Guildhalls included (a Home Inn needs none: it never falls; a Home Inn raised to a Guildhall can be guarded, since it would crumble). The next Reckoning leaves it as it is: a Guildhall stays a Guildhall, an Inn stands. Play it **before** the Reckoning strikes; it is spent when it strikes. One card guards one building, once. | – |
| Earthshaker | Storm | 2 | **Warning round of a Volcano only:** move the crater to a land tile next to it. Everything it will hit moves with it (the totem's tile is still added). | – |
| Tide Turner | Storm | 2 | **Warning round of a Flood or Volcano only:** pick a resource tile it will hit. When it strikes, that tile gets the Rich pattern (×2, ×2, ×1, ×1, ×1) instead of its own. If the totem moves so the tile is no longer hit, nothing happens. | – |
| Storm Harvest | Storm | 2 | **Warning round of a Flood or Volcano only.** When it strikes, take 1 of each hit tile's resource for every Inn of yours on its corners, 2 for every Guildhall, at most 5 in all. | – |
| Rise from Ash | Storm | 2 | Build an Inn for free where an Inn could go, or on any free ruin (a corner where the Reckoning brought a building down), even with no Passage to it. | – |
| Totem Call | Spirit | 5 | Move the totem as on a 7 and take 1 resource from a rival there. May be played before rolling. | Knight (14) |
| Masons | Earth | 2 | Build 2 Passages for free this turn. | Road Building |
| Secret Passage | Earth | 2 | Build a Passage for free. It may continue your network through a corner with a rival's building, and your Passages may pass that corner from then on. The rival's building still cuts your Great Passage line. | – |
| Bounty | Sea | 2 | Take any 2 resources from the bank. | Year of Plenty |
| Tribute | Sea | 2 | Name a resource: every rival hands you all of it. | Monopoly |
| Hidden Cove | Sea | 2 | Found a 2:1 harbour for a resource you choose on a coast side with no harbour and one of your buildings on a corner. Anyone with a building on its corners can use it, like any harbour. | – |
| Ancient Relic | Relic | 4 | 1 point, hidden from rivals until the end. Never played. The four are named the Ember Crown, the Drowned Bell, the Tide Idol and the Storm Horn, in the order they are drawn. | Victory Point (5) |

- At most **one lore card a turn**, and never one bought that same turn.
- Your lore cards show in your hand; tap one to read it and play it. Cards that need a spot (Storm Ward,
  Earthshaker, Tide Turner, Rise from Ash, Secret Passage, Hidden Cove) light up the places you may tap.
- A card's family shows in the gems at its corners: Storm ember, Spirit teal, Earth clay, Sea blue, Relic gold.
- A guarded building wears a pale shield. A tile a Tide Turner will turn shows a golden sun (2D) or a gold ×2
  (3D) inside the warning outline. A Hidden Cove's pier appears on the 3D board as soon as it is founded.

### 3.14 Awards (like Longest Road and Largest Army)

| Award | Points | Who holds it |
|---|---|---|
| **Great Passage** | 2 | The longest unbroken line of your Passages, at least 5. A rival's building on a corner cuts the line. |
| **Island Warden** | 2 | The most Storm and Spirit lore cards played (Storm Ward, Earthshaker, Tide Turner, Storm Harvest, Rise from Ash, Totem Call), at least 3 (22 such cards in the deck). |

The holder keeps an award on a tie; someone must do strictly better to take it. If the holder drops below the
minimum, or ties with someone after losing the lead, nobody holds it. Awards show on the player's corner card.

---

## 4. Why the rules are the way they are

| Decision | Reason |
|---|---|
| Much simpler than the old design | The old game was too complex to understand quickly |
| A "turn" for disaster timing means a full round | So every player gets the same number of turns between events |
| Floods hit the coast, Volcanoes hit an area | Earlier ideas rolled disaster dice for numbers, but low numbers got hit far more often, and it didn't feel real. Areas feel like real floods and eruptions |
| Patterns last at most 5 rounds | So one disaster's effects never overlap the next one |
| One helping and one hurting disaster per resource | Every disaster is good news for someone; Wood was buffed so it isn't punished by both |
| Announced one round early | Players can react, which makes disasters a planning puzzle rather than pure luck |
| Reckoning never first, rarely twice in a row, rising chance | Tension builds over the match. The steeper +40% curve was chosen so most games actually see it |
| Home Inn survives | In simulations each Reckoning leaves about 2 players with nothing else; without a Home Inn they would be out of the game |
| Guildhalls drop instead of dying | Rewards investing in Guildhalls |
| Expeditions use the tile's current output | Consistent with the patterns, and disasters matter for Guildhalls too |
| Fish anywhere (changed Dec 13, 2026) | Adhiraj wanted fish placed at random like the other terrains |
| Harbours unaffected by disasters | Keeps the rules simple |
| 19 tiles for 3–4 players | The classic island size; a bigger map for 5–6 players will be an extension |
| Victory points, game continues after Reckoning | Simple scoring; the Reckoning is a setback, not an ending |

The map uses the classic 19-hex island layout as a mechanic only. The name, art and look must be our own.

---

## 5. What is built today

### 5.1 Rules engine (`lib/isles`), done
- Every rule in section 3, with all numbers in one file (`lib/isles/rules.dart`).
- Every move is checked before it happens (`validate`) and gives a plain-English reason when refused
  ("You need 1 Clay more.", "Roll the dice first.").
- **Deterministic:** a match = seed + player names + list of moves. Any match can be replayed exactly
  (`Game.replay`), and every move converts to and from JSON. This is what saved games use today, and what online
  play will use.
- A **bot** that can fill any seat: picks good starting spots (dice odds, resource variety, harbours), builds
  toward Guildhalls, avoids building Inns when the Reckoning is announced, uses Expeditions, moves the totem
  on a 7, trades with the bank and harbours, and answers trade offers sensibly. Once a turn, when it is one card short of
  its next build, it offers 1 spare card for the missing one to every rival not about to win (Dec 13). It turns down
  offers from a player within 2 points of winning, and it only uses public information: rivals' hands stay hidden
  from it (a Tribute guesses from what their buildings produce).
- A **balance simulator** (`bin/isles_sim.dart`) that plays thousands of bot games and reports game length, win
  rates by seat, event mix, Reckoning damage, builds, Expeditions and trades.
- **75 tests** across the game, screens, online rooms and accounts (`test/isles`, `test/isles_ui`), including 80 complete bot games that must finish
  and replay identically.

### 5.1b Dec 14, 2026 additions
- **Bot levels** (`BotLevel` in bot.dart): Easy (loose start, no offers, random totem, takes fair swaps), Normal (as
  before), Hard (scarcity-weighted start and harbour planning, never helps a player 2+ points ahead, targets the
  leader with the totem). Against two Normal bots: Easy wins ~14%, Hard ~43% (fair is 33%). Picked in "Play vs bots"
  and pass & play; online bots play Normal.
- **Tutorial** (`lib/isles_ui/tutorial.dart`): a match against two Easy bots on a fixed island; a guide stops the
  play to explain each thing the first time it happens (23 lessons, from the tiles to the final round).
- **Music**: `assets/sounds/isles_music.mp3`, synthesised by `tools/sound/make_music.py` (2.5 min seamless loop);
  separate Music and Sound effects switches.
- **Online quick chat**: 6 emotes and 13 set lines (no free text), shown as a bubble by the speaker's card for 5 s.
  Stored as `say.{uid}` in the room; firestore.rules only let a player set their own (needs a rules deploy).

### 5.2 Pass & play screens (`lib/isles_ui`), done (first version)
- **Home screen (Dec 18):** the 3D board's island seen low over the night sea (`island_scene.dart`), the title
  above it and five ways to play below (Tutorial, Play vs bots, Quick Match, Friends, Pass & play), a saved match
  as a bar over them. Starting a match dives the camera into the island; the match's 3D board then rises from
  the same low view to the table's. Pass & play: 3 or 4 seats, each a **person or bot**, optional island number.
- **Solo against bots** works now: make one seat a person and the rest bots.
- **Hand-over screen:** when the device must go to another person, the screen is covered by "Pass the device to
  Ben" until Ben taps "I am Ben". Hands are hidden between players. Trade offers to another person go through the
  same hand-over, and back again.
- **The board:** tiles with terrain colour, icon, number and odds dots; harbours with their rate; Passages and
  buildings in player colours; Home marked "H" (also on a Home Guildhall); legal spots light up when you are
  building; disaster effects (×0, ×2, 5-box pattern strip); the totem; warning outlines (coast or crater, plus
  the totem's tile) and a crater marker before an event.
- **Corner cards (Dec 12):** the side panel is gone. Each player has a card in one corner of the board (player 1
  top left, then clockwise): points, cards in hand, lore cards, Inns, Guildhalls, longest Passage line and
  awards; the player to move glows. Resources fly as cards from the producing tile to the receiving player's
  corner after a roll (also Expeditions, thefts, Bounty and Tribute).
- **Dock (Dec 12):** along the bottom: your resource cards and lore cards, a hint or the latest event, and your
  moves (Passage, Inn, Guildhall, Lore card, Expedition, Trade, End turn) with costs. The full log is behind
  the scroll button in the top bar.
- **Pacing (Dec 12):** dice tumble for 1.4 s, harvest marks rise more slowly, and bots wait longer between
  moves (about 3 s after a roll, 1.5 s after a build) so everyone can follow the play. Online bots wait 3 s
  after a roll.
- **Top bar (Dec 18):** the round on a bronze plate (gold in the final round), the announced event (or when the
  next announcement comes and the Reckoning chance), then Rulebook, Chronicle and **Settings** as round bronze
  buttons (`_BarButton`).
- **Settings in the match (Dec 18, `match_settings.dart`):** music, sound effects, 3D board, hints, Calm table (no
  flying cards or big announcements), bot speed (Relaxed / Normal / Quick, `Prefs.botSpeed` scales
  `TableCubit.pauseAfter`), and Rulebook, Chronicle, Keyboard shortcuts, Leave, End the match. A panel from the
  right on a wide screen, a tall sheet on a phone.
- **The Chronicle (Dec 18, `chronicle.dart`):** the whole log grouped by round (`Game.logRounds`), newest first,
  each line with a coloured seal for its kind (roll, harvest, build, trade, lore, totem, warning, disaster,
  award, discard, finale), player names in their colours, resources as pictures, and a filter by player. Wide
  screens also show the latest 4 lines beside the island (`ChronicleFeed`); tap it for the whole chronicle.
- **Keyboard (Dec 18):** Space/R roll, 1 2 3 Passage/Inn/Guildhall, X Expedition, T market, E/Enter end turn,
  Esc put a build away, C chronicle, S settings, ? the list.
- **Trades (Dec 18):** an incoming offer is a card with the offerer's seal; your own waiting offer shows with a
  Withdraw button (online too); the market shows offers left this turn and "Ask for what you need" chips that
  fill an offer for a build 1 to 3 cards short.
- **Rules sheet:** built from the rule numbers, so it always matches the code.
- **End screen (Dec 18):** winner first (on a tie, whoever got there first), each player's points broken down
  (Inns, Guildhalls, awards, Relics revealed), See the island, Play again (same players and bot levels, new
  island) or Home.
- **Saving:** the match is saved after every move, in the browser or phone storage, so a refresh doesn't lose it.
- Works on desktop (board full width, cards in its corners, dock below) and phones (two cards above the board,
  two below, dock at the bottom).

---

## 6. What is not built yet

- **Final art** for every piece (the board is rendered; some icons are still Material placeholders; the
  list is in GAME_DESIGN_DOCUMENT section 13).
- **Android build and testing** of the new screens.
- The open game rules in section 8.

---

## 7. Scope and roadmap

### 7.1 In scope for the first full version
- The rules in section 3, plus whatever the open decisions in section 8 add.
- 3–4 players, any seat a bot.
- Pass & play and solo on one device; online with room codes (rebuilt on the new engine).
- Web and Android.
- Our own art.

### 7.2 Planned for later
- A **5–6 player extension** with a bigger island.

### 7.3 Dropped or shelved
- **Dropped:** factions, the hidden Salvager, shared defence projects, the collapse track, the old 7 disasters.
- **Shelved ("not now"):** music, a house-rules panel, an in-game feedback form, server hosting with Docker.

### 7.4 Proposed order of work
1. **Finish the game idea:** settle the open rules (section 8).
2. **Decide how it is played on screen:** for example whether hands stay hidden in pass & play.
3. **Polish solo and pass & play:** a short tutorial (sound and bot trade offers are done).
4. ~~**Online on the new engine**~~ Done Dec 10–11, 2026: Firestore rooms, every device replays the moves with
   the engine (docs/ONLINE.md).
5. ~~**Delete the old game**~~ Done Dec 12, 2026.
6. **Art:** new brief, then replace placeholders.
7. **Android release** and play-tests.

This order is a proposal, not a schedule. Steps 1–2 come first.

---

## 8. Open decisions

1. ~~**What a roll of 7 does.**~~ Decided Dec 10: the totem (section 3.12).
2. ~~**More uses for Wheat and Fish.**~~ Feast and food stores were added Dec 14 and removed Dec 16 (Adhiraj).
3. ~~**Should disasters affect Passages?**~~ Decided Dec 14 (Adhiraj): no.
4. **The 5–6 player map extension.**
5. **How the game is shown on screen**, for example hidden or open hands in pass & play.
6. ~~**First-seat advantage with 3 players.**~~ Fixed Dec 14: reversed setup snake + equal turns (33/32/33%).
7. **The final name** of the game.

---

## 9. For developers

### 9.1 Code map

| Path | What it is |
|---|---|
| `lib/isles/rules.dart` | **Every rule number**: costs, limits, terrain, numbers, patterns, event timing, Reckoning chance, harbours |
| `lib/isles/game.dart` | The engine: island and harbour generation, queries (legal spots, trade rates), `validate`, `apply`, events |
| `lib/isles/actions.dart` | Every move (PlaceInn, PlacePassage, Roll, PlaceTotem, Expedition, BuildPassage, BuildInn, BuildGuildhall, BuyCard, PlayCard, BankTrade, OfferTrade, AnswerOffer, CounterOffer, CancelOffer, EndTurn), with JSON |
| `lib/isles/geometry.dart` | Hexes (axial coordinates), corners (`Vertex` = 3 hexes) and sides (`Edge` = 2 hexes) |
| `lib/isles/bot.dart` | The bot |
| `lib/isles/rng.dart` | The seeded random number generator |
| `lib/isles_ui/table.dart` | `TableCubit`: the match on one device, bot timing, hand-over logic, saving |
| `lib/isles_ui/board.dart` | The board painter and tap handling |
| `lib/isles_ui/table_screen.dart` | The match screen: corner player cards, the dock, flying cards, dialogs |
| `lib/isles_ui/board_fx.dart`, `dice.dart`, `sounds.dart` | Board animations and weather, the dice, sound effects |
| `lib/online/` | Online rooms on Firestore; every device replays the room's moves |
| `lib/isles_ui/start_screen.dart` | The home screen and the `?isles=` test link |
| `lib/isles_ui/island_scene.dart` | The island picture behind the menus, and the home page's dive into it |
| `lib/isles_ui/rules_sheet.dart`, `look.dart` | Rules sheet; colours, icons and small shared widgets |
| `test/isles/`, `test/isles_ui/` | Tests for the new game |
| `bin/isles_sim.dart` | The balance simulator |
| `docs/GAME_DESIGN_DOCUMENT.md` | The short rulebook |

### 9.2 How the engine works
- `Game(GameConfig(seed: …, names: […]))` builds the island. `game.validate(action)` returns why a move is not
  allowed (or `null`); `game.apply(action)` performs it (and throws if it is not allowed).
- `game.actor` is whose move it is (during setup the snake order; during a pending offer, the player who must
  answer).
- `Game` is **mutable**: `apply` changes it in place and records the move in
  `game.history`. To rebuild a match, use `Game.replay(config, actions)`.
- `lib/isles` is **pure Dart** (no Flutter imports), so the server and the simulator can use it.
- To change a rule number, edit `rules.dart`, run the tests and the simulator.

### 9.3 Commands
```sh
flutter pub get
flutter test test/isles test/isles_ui           # the new game's tests
flutter test                                    # everything
dart run bin/isles_sim.dart --games 1000 --players all   # balance report (3 and 4 players)
flutter run -d chrome                           # play it in the browser
```
- In the browser, `?isles=hbbb&seed=3&auto=120` opens a match directly: one letter per seat (`h` = person,
  `b` = bot), and bots play the first 120 moves for everyone, handy for testing later rounds.
- Web builds: do a clean build (`flutter clean && flutter build web`); incremental web builds can drop the font
  list.

### 9.4 Conventions
- Keep every rule number in `rules.dart`, and the rules sheet and documents in step with it.
- Every rule change gets a test; the whole-game tests must still finish and replay identically.
- Moves from the UI go through `TableCubit.act`, which validates them; never change `Game` fields from the UI.

---

## 10. Balance numbers

From `bin/isles_sim.dart`, 1,000 bot games each (Dec 10, 2026, with the totem). Bots only trade with the bank, so games between
people will probably be a little faster.

| | 3 players | 4 players |
|---|---|---|
| Rounds to win (median) | 18 | 14 |
| Middle half of games | 14–23 rounds | 12–17 rounds |
| Games with at least one Reckoning | 70% | 53% |
| Events per game | 3.4 | 2.5 |
| Players left with only their Home Inn, per Reckoning | 1.6 | 1.8 |
| Wins by seat | 38 / 31 / 32% | 28 / 25 / 24 / 23% |
| Passages / Inns / Guildhalls built per game | 16 / 11 / 11 | 22 / 12 / 13 |
| Resources per Expedition | 1.2 | 1.2 |
| Bank trades made at a harbour | 31% | 44% |
| Totem moves per game (with a steal) | 9.8 (99%) | 9.6 (99.7%) |
| Floods and Volcanoes where the totem added a tile | 71% | 79% |

**Dec 12, 2026, with Catan's costs, lore cards and awards** (300 bot games each):

| | 3 players | 4 players |
|---|---|---|
| Rounds to win (median) | 20 | 14 |
| Middle half of games | 14–27 rounds | 12–18 rounds |
| Passages / Inns / Guildhalls built per game | 15 / 11 / 6.5 | 20 / 11 / 7.6 |
| Lore cards bought per game | 7.3 | 8.5 |
| Played per game: Ward / Totem Call / Masons / Bounty / Tribute | 0.8 / 1.8 / 0.5 / 0.8 / 0.5 | 0.6 / 2.1 / 0.5 / 0.9 / 0.6 |
| Great Passage held at the end | 73% | 90% |
| Island Warden held at the end | 28% | 22% |
| Winner's points from awards / Relics | 1.4 / 0.5 | 1.5 / 0.6 |

**Dec 13, 2026, with the hand limit, harbours with 2 bridges and bot trade offers** (1,000 bot games each):

| | 3 players | 4 players |
|---|---|---|
| Rounds to win (median) | 22 | 16 |
| Middle half of games | 16–30 rounds | 12–20 rounds |
| Wins by seat | 37 / 33 / 30% | 29 / 26 / 24 / 22% |
| Offers between bots per game (accepted) | 42 (9%) | 40 (13%) |
| Bank trades per game (at a harbour) | 17 (32%) | 20 (46%) |
| Great Passage / Island Warden held at the end | 77% / 31% | 84% / 25% |

Bots play a Storm Ward only once the Reckoning is announced.

---

## 11. Glossary

| Word | Meaning |
|---|---|
| Round | Every player takes one turn |
| Corner | Where 3 tiles meet; buildings stand here |
| Side | Where 2 tiles meet; Passages run here |
| Home Inn | Your first starting Inn; never destroyed by the Reckoning |
| Expedition | A Guildhall's once-per-turn trip to a neighbouring tile for its current output |
| Harbour | A coast side giving a 3:1 or 2:1 trade rate to buildings on its corners |
| Event | A Flood, Volcano or the Reckoning, every 5 rounds |
| Warning round | The round before an event, when it is announced |
| Pattern | Rich, Reborn or Shaken: a tile's ×0/×1/×2 production over the 5 rounds after a disaster |
| Crater | The tile a Volcano erupts on |
| Totem | Moved by whoever rolls a 7, who robs 1 resource there; Floods and Volcanoes also hit its tile |
| Seed / island number | The number that fixes a match's island, harbours and dice |
