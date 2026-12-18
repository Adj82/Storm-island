# Stormbound Isles: Game Design Document

> Version 2.1 · Dec 16, 2026 (new names: Passage, Inn, Guildhall, Home Inn, the Reckoning; Fishing grounds
> anywhere) · Version 2.0 · Dec 10, 2026 · **This replaces the earlier design completely** (factions, the Salvager, the
> collapse track and the seven disasters are gone). The old version is still in the git history.
> Every number here is a starting value. They all live in one file, `lib/isles/rules.dart`, so balancing means
> editing that file and re-running the simulator.

---

## Contents
1. [Overview](#1-overview)
2. [The island](#2-the-island)
3. [Resources](#3-resources)
4. [Buildings](#4-buildings)
5. [Setup](#5-setup)
6. [A turn](#6-a-turn)
7. [Expeditions](#7-expeditions)
8. [Trading and harbours](#8-trading-and-harbours)
9. [Disasters](#9-disasters)
10. [The Reckoning](#10-the-reckoning)
11. [Winning](#11-winning)
12. [Balance: what the simulator shows](#12-balance-what-the-simulator-shows)
13. [What the art needs to show](#13-what-the-art-needs-to-show)
14. [Code map](#14-code-map)
15. [Open decisions](#15-open-decisions)

---

## 1. Overview

| | |
|---|---|
| **Genre** | Build-and-trade board game on a hex island, with disasters that reshape production |
| **Players** | 3–4 (any seat can be a bot). A larger map for 5–6 is planned as an extension |
| **Length** | About 13 rounds with 4 players and 18 with 3 (median of bot games) |
| **Platform** | Flutter: the web and Android first |
| **Modes** | Pass & play on one device (built). Solo against bots works through pass & play. Online comes later |

**The idea in one line:** build Inns and Guildhalls on a small island, while Floods and Volcanoes change what
the land produces and the Reckoning threatens to flatten everything you built.

---

## 2. The island

- **19 land tiles** in a hexagon: a centre tile, a middle ring of 6 and a coast of 12. Sea surrounds it.
- **Terrain:** 4 Fields, 4 Forest, 4 Fishing grounds, 3 Clay pits, 3 Quarries and 1 Desert.
- **Every terrain is shuffled anywhere**, Fishing grounds included (they were coast-only until Dec 13, 2026).
  A Flood only hits the coast (and the totem's tile), so inland Fishing grounds usually miss its Rich bonus.
- **Numbers:** each tile except the Desert gets one number: 2, 3, 3, 4, 4, 5, 5, 6, 6, 8, 8, 9, 9, 10, 10, 11, 11, 12.
  There is no 7. The busiest numbers, **6 and 8, are never next to each other.**
- **Corners** are where Inns and Guildhalls stand (54 of them). **Sides** are where Passages run (72 of them).
- **Harbours:** 9 on the coast (see section 8).
- **Same number, same island:** every match has a seed, so the same seed builds the same island, harbours and
  dice. A whole match can be replayed exactly from its seed and its list of moves.

---

## 3. Resources

| Resource | Comes from | Used for |
|---|---|---|
| Wheat | Fields | Guildhall |
| Wood | Forest | Passage, Inn |
| Stone | Quarry | Inn, Guildhall |
| Fish | Fishing grounds | Guildhall |
| Clay | Clay pit | Passage, Inn, Guildhall |

The Desert produces nothing. (Wheat and Fish are only used for Guildhalls so far: see section 15.)

---

## 4. Buildings

| Building | Cost | Points | Limit per player | Where |
|---|---|---|---|---|
| **Passage** | 1 Wood, 1 Clay | 0 | 15 | A side that continues your network: it touches your building, or your Passage through a corner that no rival building blocks |
| **Inn** | 2 Wood, 1 Clay, 1 Stone | 1 | 5 | A free corner touching your Passage, with no building on any neighbouring corner |
| **Guildhall** | 2 Stone, 1 Clay, 1 Wheat, 1 Fish | 2 | 4 | Upgrades one of your Inns |

- **Production:** when a tile's number is rolled, every Inn on its corners gets 1 of its resource and every
  Guildhall gets 2 (times the tile's disaster multiplier, section 9).
- **Home Inn:** your first starting Inn is your **Home Inn**. The Reckoning never destroys it. A Home Inn can be
  upgraded to a Guildhall; it stays your home (a Home Guildhall).

---

## 5. Setup

1. Players place in **snake order**: 1, 2, 3, 4, then 4, 3, 2, 1.
2. Each placement is **an Inn and a free Passage** touching it. The Inn follows the normal corner rule (no
   building on a neighbouring corner) but needs no Passage.
3. Your **first** Inn is your Home Inn. Your **second** gives you 1 of each resource on the tiles around it.
4. Round 1 starts with player 1.

---

## 6. A turn

A **round** is one turn for every player. On your turn:

1. **Roll** two dice. Every tile with that number produces (section 4). **A 7 produces nothing**; instead you move the totem
   (section 9.2) and take 1 random resource from a rival of your choice with a building on its tile. The totem
   never blocks production.
2. Then, in any order and as often as you can afford:
   - build Passages, Inns and Guildhalls;
   - send an Expedition from each of your Guildhalls (section 7);
   - trade with the bank or a harbour, or offer a trade to another player (section 8).
3. **End your turn.** You win the moment you reach 10 points (section 11).

---

## 7. Expeditions

- After rolling, **each of your Guildhalls may send one Expedition** per turn (2 Guildhalls = 2 Expeditions).
- Pick **any resource tile next to that Guildhall**. The Expedition brings back what that tile makes **right now**:
  - 1 normally;
  - 2 while a disaster makes it **rich** (×2);
  - nothing while a disaster has **stopped** it (×0).
- The screen shows "+0", "+1" or "+2" on each tile before you choose.

---

## 8. Trading and harbours

- **The bank:** 4 of one resource for 1 of any other.
- **Harbours:** 9 along the coast, spread evenly, with their kinds shuffled each match:
  - 4 **general harbours: 3:1** for any resource;
  - 5 **special harbours: 2:1**, one for each resource.
- You can use a harbour if **one of your buildings stands on either corner** of its side.
- **Disasters never affect harbours.**
- **Player trades:** on your turn you can offer any trade to one other player. They accept, decline, or send back
  a **counter-offer** (a changed trade, which replaces yours); you then accept, decline or counter in turn. A trade
  can be countered **3 times in all**, after which it must be accepted or declined. Whoever is waiting for an answer
  can withdraw. Only the player whose turn it is starts offers, and only the two players in the trade take part.

---

## 9. Disasters

### 9.1 When
- An event strikes at the start of **every 5th round** (rounds 5, 10, 15…).
- It is **announced one round early** (rounds 4, 9, 14…): everyone sees what is coming and which tiles it will hit.
- The event is a **Flood**, a **Volcano** or the **Reckoning** (section 10). When it isn't the Reckoning,
  Flood and Volcano are equally likely.

### 9.2 Where
- **The totem.** Whoever rolls a 7 must put the totem on any land tile and take 1 random resource from a rival
  (their choice if several) with a building on that tile. A Flood or Volcano strikes its usual tiles (below)
  **plus the tile the totem stands on when it strikes**. The totem never stops a tile producing.
- **Flood:** the **whole coast**, all 12 outer tiles at once. Inland Fishing grounds are not flooded (unless the
  totem stands on one), so they miss the Flood's Rich bonus.
- **Volcano:** erupts on one tile (the **crater**) and hits the crater and **every land tile around it** (up to 7
  tiles). Every hit tile is treated the same, the crater included. Craters are likelier towards the middle:
  weights 6 for the centre tile, 3 for each middle tile, 1 for each coast tile.

### 9.3 What it does: 5-round patterns
A hit tile's production is multiplied, round by round, for the 5 rounds after the strike, then returns to normal
before the next event can come.

| Pattern | Round 1 | 2 | 3 | 4 | 5 |
|---|---|---|---|---|---|
| **Rich** | ×2 | ×2 | ×1 | ×1 | ×1 |
| **Reborn** | ×0 | ×0 | ×2 | ×2 | ×1 |
| **Shaken** | ×0 | ×0 | ×1 | ×1 | ×1 |

Each resource has one disaster that helps it and one that hurts it:

| Resource | Flood | Volcano |
|---|---|---|
| Wheat | Shaken | Reborn |
| Wood | Rich | Shaken |
| Stone | Shaken | Rich |
| Fish | Rich | Shaken |
| Clay | Reborn | Shaken |

---

## 10. The Reckoning

### 10.1 How likely
At each announcement the game rolls for the Reckoning first:

| Situation | Chance |
|---|---|
| The very first event of the match | 0% |
| Each Flood or Volcano since the last Reckoning | +40% |
| Highest possible | 80% |
| Right after the Reckoning | 5% |

So with no Reckoning yet: round 5 is 0%, round 10 is 40%, round 15 onwards is 80%.

### 10.2 What it does
It hits **buildings, not tiles**:
- every **Guildhall drops to an Inn** (and survives);
- every **other Inn is destroyed** and its corner is empty again, **except Home Inns**;
- **Passages are untouched.**

Points come from the buildings you have now, so destroyed buildings lose their points. **The game goes on.**

---

## 11. Winning

- **10 points wins at once**, the moment a build reaches it (Inn 1 point, Guildhall 2).
- There is no round limit.

---

## 12. Balance: what the simulator shows

`dart run bin/isles_sim.dart --games 1000 --players all` plays bot-only matches. Latest results (Dec 10, 1,000
games each; bots only trade with the bank, so real games will be a little faster):

| | 3 players | 4 players |
|---|---|---|
| Rounds to win (median) | 18 | 14 |
| Games with at least one Reckoning | 70% | 53% |
| Players left with only their Home Inn, per Reckoning | 1.6 | 1.8 |
| Wins by seat | 38 / 31 / 32% | 28 / 25 / 24 / 23% |
| Guildhalls built per game | 11 | 13 |
| Resources per Expedition | 1.2 | 1.2 |
| Bank trades made at a harbour | 31% | 44% |

Things being watched: the first seat is strong with 3 players (fine for now), and Guildhalls are built about as
often as Inns.

---

## 13. What the art needs to show

The board, its pieces and the home page's island come from the 3D board (`tools/art/board3d`); the 2D board's
pictures are photographs of it (`tools/art/board2d_from_3d.py`). What the game draws:

- **6 tiles:** Fields, Forest, Quarry, Fishing grounds, Clay pit, Desert.
- **5 resource icons:** Wheat, Wood, Stone, Fish, Clay.
- **Number tokens** 2–12 (no 7), with 6 and 8 standing out.
- **Buildings in 4 player colours:** Inn, Home Inn (marked), Guildhall, Home Guildhall, Passage.
- **Harbours:** a general 3:1 harbour and a 2:1 harbour for each resource.
- **The totem**, standing on a tile.
- **Disasters:** Flood, Volcano (with a crater marker) and Reckoning icons; a "warning" look for tiles about to be
  hit; a "stopped" (×0) and a "rich" (×2) look for tiles under a pattern.
- **Sea** around the island.

The layout is a classic 19-hex island; the look must be our own.

---

## 14. Code map

| Path | What it is |
|---|---|
| `lib/isles/rules.dart` | Every rule number: costs, limits, terrain, patterns, event timing, Reckoning chance, harbours |
| `lib/isles/game.dart` | The rules engine: the island, `validate` and `apply` for every move, events |
| `lib/isles/actions.dart` | Every move a player can make, with JSON for saving and online play |
| `lib/isles/bot.dart` | A simple bot for empty seats and the simulator |
| `lib/isles/geometry.dart` | Hexes, corners and sides |
| `lib/isles_ui/` | The new screens: home, pass & play table, board, rules sheet |
| `test/isles/`, `test/isles_ui/` | Tests for the engine and the screens |
| `bin/isles_sim.dart` | The balance simulator |

The old game's code was removed on Dec 12, 2026; online play runs on the new engine (`lib/online`).

For testing, `?isles=hhbb&seed=3&auto=100` in the address opens a match directly (h = person, b = bot), with bots
playing the first 100 moves for everyone.

---

## 15. Open decisions

1. ~~**What a roll of 7 does.**~~ Decided Dec 10: the totem (section 9.2).
2. **More uses for Wheat and Fish.** Today only the Guildhall needs them.
3. **Should disasters affect Passages?**
4. **A 5–6 player map extension.**
5. **How the game is played on screen:** for example whether hands are hidden in pass & play. To decide after the
   game idea is settled.
6. **The first seat with 3 players** wins about 38% of bot games (33% would be fair). Fine for now.
7. **The game's final name.**
