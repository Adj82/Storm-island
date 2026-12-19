/// A match of the new game on one device: solo against bots, or pass & play.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Action;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

import '../core/prefs.dart';
import '../isles/isles.dart';
import '../online/room_session.dart';
import 'art.dart';
import 'board.dart';
import 'board3d.dart';
import 'cards.dart';
import 'chronicle.dart';
import 'dice.dart';
import 'fx.dart' show ForgeButton, MatchBackdrop, Metal;
import 'island_scene.dart';
import 'look.dart';
import 'match_settings.dart';
import 'rules_sheet.dart';
import 'quick_chat.dart';
import 'table.dart';
import 'tutorial.dart';

class TableScreen extends StatelessWidget {
  const TableScreen({
    super.key,
    required this.config,
    required this.seats,
    this.actions = const [],
    this.levels = const [],
    this.save = true,
    this.autoplay = 0,
    this.tutor,
  }) : online = null;

  /// An online match, kept in step with the room by [online].
  const TableScreen.online(RoomSession this.online, {super.key})
    : config = null,
      seats = const [],
      actions = const [],
      levels = const [],
      save = false,
      autoplay = 0,
      tutor = null;

  final RoomSession? online;

  /// What a local match's route returns when it was ended (its save is then dropped).
  static const ended = 'ended';

  final GameConfig? config;
  final List<Seat> seats;
  final List<Action> actions;

  /// How well each bot seat plays.
  final List<BotLevel> levels;

  /// Keep the match in the browser's storage so it survives a refresh.
  final bool save;

  /// For testing: bots play this many moves for everyone first.
  final int autoplay;

  /// The tutorial's guide.
  final Tutor? tutor;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => online != null
          ? TableCubit.online(online!)
          : TableCubit(
              config: config!,
              seats: seats,
              actions: actions,
              levels: levels,
              autoplay: autoplay,
              tutor: tutor,
              onSave: save ? (json) => Prefs.islesMatch.value = json : null,
            ),
      child: const _Table(),
    );
  }
}

class _Table extends StatefulWidget {
  const _Table();

  @override
  State<_Table> createState() => _TableState();
}

/// The table: the island fills the screen, each player's card sits in a corner of it, and the
/// player on the device has their hand and moves in a dock along the bottom. Resources fly
/// from the tiles to the corner of whoever receives them.
class _TableState extends State<_Table> {
  final _stack = GlobalKey();
  final _board = GlobalKey();

  /// The 3D board's report of where each tile is on screen (for the card flights).
  final _view3d = Board3DView();

  /// The whole-screen box the sea fills, and the empty slot between the controls the island
  /// is fitted into.
  final _sea = GlobalKey();
  final _slot = GlobalKey();
  EdgeInsets _inset = EdgeInsets.zero;

  /// Fits the island into the slot the layout left for it, once that slot has been laid out.
  void _measureSlot() {
    final sea = _sea.currentContext?.findRenderObject() as RenderBox?;
    final slot = _slot.currentContext?.findRenderObject() as RenderBox?;
    if (sea == null || slot == null || !sea.hasSize || !slot.hasSize || !mounted) return;
    final tl = sea.globalToLocal(slot.localToGlobal(Offset.zero));
    // the island stands in the sea: it starts below the horizon, never against the sky
    final horizon = MatchBackdrop.horizonIn(sea.size) + sea.size.height * 0.015;
    final inset = EdgeInsets.fromLTRB(
      tl.dx,
      math.max(tl.dy, horizon),
      sea.size.width - tl.dx - slot.size.width,
      sea.size.height - tl.dy - slot.size.height,
    );
    bool near(double a, double b) => (a - b).abs() < 0.5;
    if (near(inset.left, _inset.left) &&
        near(inset.top, _inset.top) &&
        near(inset.right, _inset.right) &&
        near(inset.bottom, _inset.bottom)) {
      return;
    }
    setState(() => _inset = inset);
  }

  final _dice = GlobalKey();
  final _seats = [for (var i = 0; i < Rules.maxPlayers; i++) GlobalKey()];
  final List<_Flight> _flights = [];
  final List<_Callout> _callouts = [];
  final _clock = Stopwatch()..start();
  int _ids = 0;

  /// The match and how many of its moves have been animated.
  late int _seed;
  late int _seen;

  /// The last disaster already announced, to tell when a new one strikes.
  Announcement? _event;

  /// The coming disaster last warned of, to tell when a new warning is given.
  Announcement? _warned;

  /// The final round was already announced.
  bool _final = false;

  @override
  void initState() {
    super.initState();
    Prefs.board3d.addListener(_board3dChanged);
    final g = context.read<TableCubit>().game;
    _seed = g.config.seed;
    _seen = g.history.length;
    _event = g.lastEvent;
    _warned = g.next;
    _final = g.finalRound;
  }

  void _onChange(TableCubit t) {
    final g = t.game;
    final h = g.history;
    if (g.config.seed != _seed || h.length < _seen) {
      _seed = g.config.seed;
      _seen = h.length;
      return;
    }
    final fresh = h.sublist(_seen);
    _seen = h.length;
    if (fresh.isEmpty || fresh.length > 8) return;
    if ((MediaQuery.maybeDisableAnimationsOf(context) ?? false) || Prefs.calm.value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _launch(t, g, fresh);
    });
  }

  static Offset? _centre(GlobalKey k) {
    final box = k.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(box.size.center(Offset.zero));
  }

  /// Starts the cards flying for [actions], just played in [g].
  void _launch(TableCubit t, Game g, List<Action> actions) {
    final stack = _stack.currentContext?.findRenderObject() as RenderBox?;
    if (stack == null || !stack.hasSize) return;
    Offset? local(Offset? global) => global == null ? null : stack.globalToLocal(global);
    Offset? seat(int p) => p < _seats.length ? local(_centre(_seats[p])) : null;
    Offset? onTile(Hex h) {
      final box = _board.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return null;
      if (_view3d.active.value) {
        final at = _view3d.tile(h);
        return at == null ? null : local(box.localToGlobal(at));
      }
      final l = BoardLayout.within(box.size, _inset, angled: IslesArt.instance.ready);
      return local(box.localToGlobal(l.onHex(h, 0, 0)));
    }

    final middle = local(_centre(_dice)) ?? stack.size.center(Offset.zero);
    final out = <_Flight>[];
    void fly(Offset? from, Offset? to, {Resource? r, bool lore = false, required double delay, int? holdFor}) {
      if (from == null || to == null) return;
      final start = _clock.elapsedMicroseconds / 1e6 + delay;
      out.add(_Flight(_ids++, from, to, resource: r, lore: lore, start: start, holdFor: holdFor));
    }

    for (final a in actions) {
      switch (a) {
        case Roll():
          final d = g.dice;
          if (d == null || d.$1 + d.$2 == 7) break;
          var i = 0;
          for (final tile in g.tiles.values) {
            final r = tile.terrain.resource;
            if (tile.number != d.$1 + d.$2 || r == null) continue;
            final m = tile.multiplier(g.round);
            for (final v in tile.hex.corners) {
              final b = g.buildings[v];
              if (b == null) continue;
              for (var k = 0; k < (b.guildhall ? 2 : 1) * m; k++) {
                fly(onTile(tile.hex), seat(b.owner), r: r, delay: 1.5 + i++ * 0.22, holdFor: b.owner);
              }
            }
          }
        case PlaceTotem(:final player, :final from?):
          fly(seat(from), seat(player), delay: 0.9);
        case Expedition(:final player, :final tile):
          final r = g.tiles[tile]!.terrain.resource;
          for (var k = 0; k < g.expeditionYield(tile); k++) {
            fly(onTile(tile), seat(player), r: r, delay: 0.2 + k * 0.22, holdFor: player);
          }
        case BuyCard(:final player):
          fly(middle, seat(player), lore: true, delay: 0.1);
        case PlayCard(:final player, card: DevCard.bounty, :final picks):
          for (final (k, r) in picks.indexed) {
            fly(middle, seat(player), r: r, delay: 0.2 + k * 0.22, holdFor: player);
          }
        case PlayCard(:final player, card: DevCard.tribute, :final picks):
          for (var p = 0; p < g.playerCount; p++) {
            if (p != player) fly(seat(p), seat(player), r: picks.single, delay: 0.2 + p * 0.2);
          }
        default:
      }
    }
    final calls = <_Callout>[];
    final now = _clock.elapsedMicroseconds / 1e6;
    void call(
      String title,
      String sub,
      Color colour, {
      double delay = 0,
      double duration = 2.2,
      bool edges = false,
      bool high = false,
    }) => calls.add(
      _Callout(_ids++, title, sub, colour, start: now + delay, duration: duration, edges: edges, high: high),
    );
    // a 7: shown once the dice have settled, not while they tumble
    final dice = g.dice;
    if (actions.any((a) => a is Roll) && dice != null && dice.$1 + dice.$2 == 7) {
      final who = g.players[g.current].name;
      call(
        '7',
        t.me == g.current ? 'Move the totem' : '$who moves the totem',
        const Color(0xFFFF5A3C),
        delay: 1.45,
        duration: 1.9,
        edges: true,
      );
    }
    if (!identical(g.lastEvent, _event) && g.lastEvent != null) {
      final kind = g.lastEvent!.kind;
      call(
        switch (kind) {
          EventKind.flood => 'FLOOD',
          EventKind.volcano => 'VOLCANO',
          EventKind.reckoning => 'THE RECKONING',
        },
        switch (kind) {
          EventKind.flood => 'The sea rises over the coast',
          EventKind.volcano => 'The crater blows',
          EventKind.reckoning => 'The storm takes the island',
        },
        Look.event(kind),
        // up out of the way and soon gone: the board plays the disaster out underneath
        duration: kind == EventKind.reckoning ? 2.2 : 2.0,
        edges: true,
        high: true,
      );
    }
    _event = g.lastEvent;
    // the Storm cards and the cards that change the island are told to everyone
    for (final a in actions) {
      if (a is! PlayCard) continue;
      final who = g.players[a.player].name;
      final (String, String)? said = switch (a.card) {
        DevCard.earthshaker => ('THE EARTH SHAKES', '$who moves the crater: the marked tiles are hit'),
        DevCard.tideTurner => ('THE TIDE TURNS', '$who blesses a tile: it turns Rich when the storm strikes'),
        DevCard.stormHarvest => ('STORM HARVEST', '$who will gather from the storm'),
        DevCard.riseFromAsh => ('RISE FROM ASH', '$who raises a free Inn'),
        DevCard.secretPassage => ('SECRET PASSAGE', '$who digs past a rival'),
        DevCard.hiddenCove => ('A HIDDEN COVE', '$who founds a ${a.picks.first.label} harbour'),
        _ => null,
      };
      if (said != null) call(said.$1, said.$2, loreHue(a.card), duration: 2.4, edges: true);
    }
    // the crater moved: the shaking above says so, not a second warning
    if (actions.any((a) => a is PlayCard && a.card == DevCard.earthshaker)) _warned = g.next;
    // a new warning: told plainly, after anything that just struck
    if (!identical(g.next, _warned) && g.next != null) {
      final next = g.next!;
      call(
        switch (next.kind) {
          EventKind.flood => 'FLOOD COMING',
          EventKind.volcano => 'VOLCANO COMING',
          EventKind.reckoning => 'THE RECKONING COMES',
        },
        switch (next.kind) {
          EventKind.flood => 'Next round the sea rises over the whole coast and the totem\'s tile',
          EventKind.volcano => 'Next round the crater blows: the marked tiles are hit',
          EventKind.reckoning => 'Next round the storm strikes the buildings',
        },
        Look.event(next.kind),
        delay: calls.isEmpty ? 0.3 : 2.6,
        duration: 3.4,
        edges: true,
      );
    }
    _warned = g.next;
    // someone reached the target: the last round is announced to everyone
    if (g.finalRound && !_final) {
      call(
        'FINAL ROUND',
        '${g.players[g.reached.first].name} reached ${Rules.targetPoints} points · everyone finishes the round',
        const Color(0xFFF2C14E),
        delay: calls.isEmpty ? 0.3 : 2.6,
        duration: 3.2,
        edges: true,
      );
    }
    _final = g.finalRound;
    final turned = actions.any((a) => a is EndTurn) && g.phase == Phase.play && !g.rolled;
    if (turned && t.myMove && !t.mustPass) {
      call(
        'YOUR TURN',
        'Round ${g.round}',
        Look.bronze,
        delay: calls.isNotEmpty ? 2.4 + (calls.length - 1) * 3.0 : 0.15,
      );
    }
    if (out.isEmpty && calls.isEmpty) return;
    setState(() {
      _flights.addAll(out);
      _callouts.addAll(calls);
    });
  }

  void _landed(Set<int> ids) {
    if (!mounted) return;
    setState(() {
      _flights.removeWhere((f) => ids.contains(f.id));
      _callouts.removeWhere((c) => ids.contains(c.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<TableCubit, TableState>(
      listener: (context, s) {
        if (s.message != null) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(s.message!), duration: const Duration(seconds: 3)));
        }
        _onChange(context.read<TableCubit>());
      },
      builder: (context, s) {
        final t = context.read<TableCubit>();
        WidgetsBinding.instance.addPostFrameCallback((_) => _measureSlot());
        return _Incoming(
          _incoming(),
          child: CallbackShortcuts(
            bindings: _keys(context, t),
            child: Focus(
              autofocus: true,
              child: Scaffold(
                body: Stack(
                  children: [
                    // the dusk sea and the volcano far off, then the island in its own water,
                    // under the bars and the players' cards
                    const Positioned.fill(child: MatchBackdrop()),
                    Positioned.fill(
                      child: SizedBox.expand(
                        key: _sea,
                        child: _Board(
                          t,
                          s,
                          boardKey: _board,
                          inset: _inset,
                          view3d: _view3d,
                          interactive: !t.mustPass && !t.game.isOver && t.tutor?.showing == null,
                        ),
                      ),
                    ),
                    SafeArea(
                      child: Stack(
                        key: _stack,
                        children: [
                          Positioned.fill(
                            child: LayoutBuilder(
                              builder: (context, box) {
                                // a phone held sideways gets a layout of its own: players down the
                                // left, the moves down the right, the island between them
                                if (box.maxHeight < 520 && box.maxWidth > box.maxHeight) return _sideways(t, s);
                                final wide = box.maxWidth >= 900 && box.maxWidth >= box.maxHeight * 1.2;
                                return wide ? _wide(t, s) : _narrow(t, s);
                              },
                            ),
                          ),
                          Positioned.fill(child: _FlightLayer(_flights, _callouts, _clock, _landed)),
                          if (t.online != null) Positioned.fill(child: _Bubbles(t, _seats, _stack)),
                          if (t.mustPass) _PassCurtain(t),
                          if (t.game.isOver) _GameOver(t),
                          if (t.tutor?.showing != null) ...[
                            const Positioned.fill(child: ModalBarrier(color: Color(0x66000000), dismissible: false)),
                            Positioned(
                              left: 12,
                              right: 12,
                              top: 64,
                              child: Center(
                                child: CoachCard(
                                  tutor: t.tutor!,
                                  onDone: t.lessonDone,
                                  onSkip: () => t.lessonDone(skipAll: true),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// The match's keyboard shortcuts (see [matchShortcuts]).
  Map<ShortcutActivator, VoidCallback> _keys(BuildContext context, TableCubit t) {
    final g = t.game;
    final me = t.me;
    bool free() => me != null && t.myMove && g.phase == Phase.play && g.offer == null && g.discarding.isEmpty;
    void roll() {
      if (free() && !g.rolled && !g.placingTotem) t.act(Roll(me!));
    }

    void endTurn() {
      if (free() && g.rolled && !g.placingTotem) t.act(EndTurn(me!));
    }

    void tool(Tool k) {
      if (free() && g.rolled && !g.placingTotem) t.setTool(k);
    }

    void trade() {
      if (free() && g.rolled && !g.placingTotem) {
        showDialog<void>(context: context, builder: (_) => _TradeDialog(t, me!));
      }
    }

    return {
      const SingleActivator(LogicalKeyboardKey.space): roll,
      const CharacterActivator('r'): roll,
      const CharacterActivator('e'): endTurn,
      const SingleActivator(LogicalKeyboardKey.enter): endTurn,
      const CharacterActivator('1'): () => tool(Tool.passage),
      const CharacterActivator('2'): () => tool(Tool.inn),
      const CharacterActivator('3'): () => tool(Tool.guildhall),
      const CharacterActivator('x'): () => tool(Tool.expedition),
      const CharacterActivator('t'): trade,
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (t.state.tool != Tool.none) t.setTool(t.state.tool);
      },
      const CharacterActivator('c'): () => showChronicle(context, t),
      const CharacterActivator('s'): () => showMatchSettings(context, t),
      const CharacterActivator('?'): () => showDialog<void>(context: context, builder: (_) => const ShortcutsCard()),
    };
  }

  /// The resource cards still flying to each seat.
  Map<int, Bag> _incoming() {
    final out = <int, Bag>{};
    for (final f in _flights) {
      final p = f.holdFor, r = f.resource;
      if (p == null || r == null) continue;
      final bag = out[p] ??= Bag();
      bag[r] = bag[r] + 1;
    }
    return out;
  }

  Widget _seat(TableCubit t, int p, {required bool compact}) =>
      p < t.game.playerCount ? _hud(_SeatCard(t, p, compact: compact, key: _seats[p])) : const SizedBox();

  /// The 3D board is a page of its own under Flutter's: the controls drawn over it must keep
  /// their clicks from reaching it.
  Widget _hud(Widget child) => PointerInterceptor(intercepting: board3dSupported && Prefs.board3d.value, child: child);

  void _board3dChanged() => setState(() {});

  @override
  void dispose() {
    Prefs.board3d.removeListener(_board3dChanged);
    super.dispose();
  }

  /// A wide screen: the island fills everything between a slim bar and the dock, with the
  /// four players' cards over the sea in its corners.
  Widget _wide(TableCubit t, TableState s) {
    const w = 266.0;
    return Column(
      children: [
        _hud(_TopBar(t)),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: SizedBox(key: _slot)),
              Positioned(
                top: 8,
                left: w + 22,
                child: _hud(_DiceShow(t.game, key: _dice)),
              ),
              Positioned(top: 6, left: 10, width: w, child: _seat(t, 0, compact: false)),
              Positioned(top: 6, right: 10, width: w, child: _seat(t, 1, compact: false)),
              Positioned(bottom: 6, right: 10, width: w, child: _seat(t, 2, compact: false)),
              Positioned(bottom: 6, left: 10, width: w, child: _seat(t, 3, compact: false)),
              Positioned(bottom: 8, left: w + 30, right: w + 30, child: _hud(_Banner(t, s, events: false))),
              Positioned(
                left: 10,
                width: w,
                top: 0,
                bottom: 0,
                child: Center(child: _hud(ChronicleFeed(t.game, onOpen: () => showChronicle(context, t)))),
              ),
            ],
          ),
        ),
        _hud(_Dock(t, s, wide: true)),
      ],
    );
  }

  /// A phone held sideways: every player's card down the left in turn order, the moves
  /// down the right, and the island between them with the hand under it, so the island
  /// keeps most of the short screen.
  Widget _sideways(TableCubit t, TableState s) {
    final w = MediaQuery.sizeOf(context).width;
    final seats = w >= 760 ? 168.0 : 156.0;
    final moves = w >= 760 ? 172.0 : 146.0;
    return Column(
      children: [
        _hud(_TopBar(t)),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: seats,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 0, 6),
                  child: SingleChildScrollView(
                    child: Column(children: [for (var p = 0; p < t.game.playerCount; p++) _seat(t, p, compact: true)]),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: Stack(
                        children: [
                          Positioned.fill(child: SizedBox(key: _slot)),
                          Positioned(top: 0, left: 2, child: _hud(_DiceShow(t.game, size: 28, key: _dice))),
                          Positioned(bottom: 2, left: 4, right: 4, child: _hud(_Banner(t, s))),
                        ],
                      ),
                    ),
                    _hud(
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: _Hand(t, s, card: 40)),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: moves,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 0, 6, 6),
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: SingleChildScrollView(child: _hud(_Moves(t, s, column: true))),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// A phone or a narrow window: two players' cards above the island, two below it, and
  /// the dock at the bottom.
  Widget _narrow(TableCubit t, TableState s) {
    return Column(
      children: [
        _hud(_TopBar(t)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              Expanded(child: _seat(t, 0, compact: true)),
              const SizedBox(width: 6),
              Expanded(child: _seat(t, 1, compact: true)),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: SizedBox(key: _slot)),
              Positioned(top: 2, left: 4, child: _hud(_DiceShow(t.game, size: 30, key: _dice))),
              Positioned(bottom: 2, left: 8, right: 8, child: _hud(_Banner(t, s))),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              Expanded(child: _seat(t, 3, compact: true)),
              const SizedBox(width: 6),
              Expanded(child: _seat(t, 2, compact: true)),
            ],
          ),
        ),
        _hud(_Dock(t, s, wide: false)),
      ],
    );
  }
}

// ---- Cards flying to a player's corner --------------------------------------------------------

class _Flight {
  _Flight(this.id, this.from, this.to, {this.resource, this.lore = false, required this.start, this.holdFor});

  /// The seat whose hand shows this card only once it lands (it is already in the hand in
  /// the engine); null when the count changes at once.
  final int? holdFor;
  final int id;
  final Offset from, to;

  /// The resource on the card; null for a face-down card (a theft) or a lore card.
  final Resource? resource;
  final bool lore;

  /// When it takes off, in seconds on the table's clock.
  final double start;

  static const duration = 1.25;
}

/// A big title over the table for a moment: whose turn it is, a 7, a disaster striking.
class _Callout {
  _Callout(
    this.id,
    this.title,
    this.sub,
    this.colour, {
    required this.start,
    this.duration = 2.0,
    this.edges = false,
    this.high = false,
  });
  final int id;
  final String title, sub;
  final Color colour;
  final double start, duration;

  /// Darkens the screen's edges in [colour] while it shows (a 7, a disaster): never the middle.
  final bool edges;

  /// Smaller, near the top of the screen: a disaster striking, played out on the board below.
  final bool high;
}

/// Every card in flight, drawn on one canvas: separate animated widgets made the browser
/// drop whole frames (the screen flashed black on a roll).
class _FlightLayer extends StatefulWidget {
  const _FlightLayer(this.flights, this.callouts, this.clock, this.onLanded);
  final List<_Flight> flights;
  final List<_Callout> callouts;
  final Stopwatch clock;
  final ValueChanged<Set<int>> onLanded;

  @override
  State<_FlightLayer> createState() => _FlightLayerState();
}

class _FlightLayerState extends State<_FlightLayer> with SingleTickerProviderStateMixin {
  final _now = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker((_) {
    final now = widget.clock.elapsedMicroseconds / 1e6;
    _now.value = now;
    final done = {
      for (final f in widget.flights)
        if (now > f.start + _Flight.duration) f.id,
      for (final c in widget.callouts)
        if (now > c.start + c.duration) c.id,
    };
    if (done.isNotEmpty) widget.onLanded(done);
  });

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_FlightLayer old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final busy = widget.flights.isNotEmpty || widget.callouts.isNotEmpty;
    if (busy && !_ticker.isActive) _ticker.start();
    if (!busy && _ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _now.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      painter: _FlightPainter(List.of(widget.flights), List.of(widget.callouts), _now),
      size: Size.infinite,
    ),
  );
}

class _FlightPainter extends CustomPainter {
  _FlightPainter(this.flights, this.callouts, this.now) : super(repaint: now);
  final List<_Flight> flights;
  final List<_Callout> callouts;
  final ValueNotifier<double> now;

  static const _w = 40.0, _h = 56.0;

  @override
  void paint(Canvas c, Size size) {
    for (final k in callouts) {
      final t = (now.value - k.start) / k.duration;
      if (t > 0 && t < 1) _callout(c, size, k, t);
    }
    for (final f in flights) {
      final t = (now.value - f.start) / _Flight.duration;
      if (t <= 0 || t >= 1) continue;
      final e = Curves.easeInOutCubic.transform(t);
      // an arc: up and over towards the player's corner
      final lift = Offset(0, -math.min(140.0, (f.to - f.from).distance * 0.35));
      final mid = Offset.lerp(f.from, f.to, 0.5)! + lift;
      final p = f.from * ((1 - e) * (1 - e)) + mid * (2 * e * (1 - e)) + f.to * (e * e);
      final scale = t < 0.18 ? 0.5 + t / 0.18 * 0.75 : 1.25 - (t - 0.18) / 0.82 * 0.55;
      final alpha = (t > 0.88 ? (1 - t) / 0.12 : 1.0).clamp(0.0, 1.0);
      c
        ..save()
        ..translate(p.dx, p.dy)
        ..rotate((1 - e) * -0.5)
        ..scale(scale);
      _card(c, f, alpha);
      c.restore();
    }
  }

  void _callout(Canvas c, Size size, _Callout k, double t) {
    final fade = (t < 0.1 ? t / 0.1 : 1.0) * (t > 0.75 ? (1 - t) / 0.25 : 1.0);
    final centre = k.high
        ? Offset(size.width / 2, size.height * 0.15)
        : size.center(Offset.zero) - Offset(0, size.height * 0.06);
    if (k.edges) {
      final rect = Offset.zero & size;
      c.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            radius: 0.85,
            colors: [
              Colors.transparent,
              k.colour.withValues(alpha: 0.0),
              k.colour.withValues(alpha: 0.38 * fade),
            ],
            stops: const [0, 0.55, 1],
          ).createShader(rect),
      );
    }
    // a soft dark ribbon behind the words
    final band = Rect.fromCenter(
      center: centre,
      width: size.width,
      height: k.high ? math.min(150.0, size.height * 0.22) : math.min(210.0, size.height * 0.32),
    );
    c.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: 0.78 * fade),
            Colors.black.withValues(alpha: 0.78 * fade),
            Colors.transparent,
          ],
          stops: const [0, 0.25, 0.75, 1],
        ).createShader(band),
    );
    // the title punches in, then settles and drifts up as it fades
    final punch = t < 0.18 ? 1.6 - 0.6 * Curves.easeOutBack.transform(t / 0.18) : 1.0 + (t - 0.18) * 0.06;
    final big = math.min(84.0, size.shortestSide * 0.16) * (k.title.length <= 2 ? 1.5 : 1.0) * (k.high ? 0.72 : 1.0);
    final title = TextPainter(
      text: TextSpan(
        text: k.title,
        style: TextStyle(
          fontFamily: 'Cinzel',
          fontWeight: FontWeight.w900,
          fontSize: big,
          letterSpacing: k.title.length <= 2 ? 0 : big * 0.08,
          color: Color.lerp(k.colour, Colors.white, 0.25)!.withValues(alpha: fade),
          shadows: [
            Shadow(color: Colors.black.withValues(alpha: fade), blurRadius: 10),
            Shadow(color: k.colour.withValues(alpha: 0.8 * fade), blurRadius: 24),
            Shadow(
              color: Colors.black.withValues(alpha: fade),
              blurRadius: 4,
              offset: const Offset(0, 3),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final up = -t * 10;
    // long titles (THE RECKONING COMES) shrink to fit narrow windows instead of running off the edges
    final fit = math.min(1.0, size.width * 0.92 / title.width);
    c
      ..save()
      ..translate(centre.dx, centre.dy + up)
      ..scale(punch * fit);
    title.paint(c, Offset(-title.width / 2, -title.height * 0.62));
    c.restore();
    if (k.sub.isEmpty) return;
    final sub = TextPainter(
      text: TextSpan(
        text: k.sub,
        style: TextStyle(
          fontFamily: 'Cinzel',
          fontWeight: FontWeight.w700,
          fontSize: math.max(13.0, big * (k.title.length <= 2 ? 0.17 : 0.26)),
          color: Look.parchment.withValues(alpha: fade * ((t - 0.1) / 0.15).clamp(0.0, 1.0)),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width - 24);
    sub.paint(c, centre + Offset(-sub.width / 2, title.height * 0.42 + up));
  }

  void _card(Canvas c, _Flight f, double alpha) {
    final r = f.resource;
    if (r != null) {
      paintCard(
        c,
        Rect.fromCenter(center: Offset.zero, width: _w, height: _h),
        resource: r,
        alpha: alpha,
      );
      return;
    }
    final edge = r != null ? Look.resource(r) : Look.bronze;
    final card = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: _w, height: _h),
      const Radius.circular(7),
    );
    c
      ..drawRRect(
        card.inflate(4),
        Paint()
          ..color = edge.withValues(alpha: 0.45 * alpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      )
      ..drawRRect(
        card,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFF2A2219).withValues(alpha: alpha),
              const Color(0xFF120E0A).withValues(alpha: alpha),
            ],
          ).createShader(card.outerRect),
      )
      ..drawRRect(
        card,
        Paint()
          ..color = edge.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    final sprite = r == null ? null : IslesArt.instance.sprites['res_${r.name}'];
    if (sprite != null) {
      final img = sprite.image;
      c.drawImageRect(
        img,
        Offset.zero & Size(img.width.toDouble(), img.height.toDouble()),
        Rect.fromCenter(center: Offset.zero, width: 38, height: 38),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(255, 255, 255, alpha),
      );
      return;
    }
    final icon = r != null ? Look.resourceIcon(r) : (f.lore ? Icons.auto_stories : Icons.style);
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: 22,
          height: 1,
          color: (r != null ? Look.resource(r) : Look.bronze).withValues(alpha: alpha),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
  }

  @override
  bool shouldRepaint(_FlightPainter old) => !identical(old.flights, flights) || old.flights.length != flights.length;
}

// ---- The dice ----------------------------------------------------------------------------------

/// This turn's dice, large over the sea by the island's top corner.
class _DiceShow extends StatelessWidget {
  const _DiceShow(this.g, {super.key, this.size = 44});
  final Game g;
  final double size;

  @override
  Widget build(BuildContext context) {
    final d = g.dice;
    if (d == null) return const SizedBox(width: 1, height: 1);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
      decoration: BoxDecoration(
        gradient: RadialGradient(colors: [Colors.black.withValues(alpha: 0.55), Colors.transparent]),
        borderRadius: BorderRadius.circular(40),
      ),
      child: RollingDice(d.$1, d.$2, size: size, key: ValueKey((g.round, g.current))),
    );
  }
}

// ---- A player's card in a corner ---------------------------------------------------------------

class _SeatCard extends StatelessWidget {
  const _SeatCard(this.t, this.p, {super.key, required this.compact});
  final TableCubit t;
  final int p;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final g = t.game;
    final colour = Look.player(p);
    final active = !g.isOver && (g.phase == Phase.setup ? g.actor == p : g.current == p || g.offer?.to == p);
    final player = g.players[p];
    final mine = t.me == p || g.isOver;
    // down the side of a phone held sideways: every pixel of width goes to the name
    final slim = compact && isShortScreen(context);
    final relics = player.has(DevCard.relic);
    final shown = mine ? g.points(p) : g.publicPoints(p);
    final status = t.isBot(p)
        ? (t.online == null ? '${t.levelOf(p).label} bot' : null)
        : t.isAway(p)
        ? 'Away · a bot plays'
        : t.online != null && p == t.me
        ? 'You'
        : null;
    final awards = [
      for (final a in Award.values)
        if (g.awards[a] == p) a,
    ];
    final name = Text(
      player.name,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: 'Cinzel',
        fontSize: slim ? 12 : (compact ? 13 : 16),
        fontWeight: FontWeight.w700,
        color: Look.parchment,
      ),
    );
    final points = Tooltip(
      message: mine && relics > 0 ? '$shown points, $relics from hidden Relics' : '$shown points',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star, size: compact ? 14 : 18, color: const Color(0xFFE3B04B)),
          const SizedBox(width: 2),
          Text(
            '$shown',
            style: TextStyle(
              fontFamily: 'Cinzel',
              fontSize: compact ? 16 : 22,
              fontWeight: FontWeight.w800,
              color: Look.parchment,
            ),
          ),
        ],
      ),
    );
    final stats = Wrap(
      spacing: compact ? 6 : 8,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _stat(Icons.style_outlined, player.hand.total - _Incoming.of(context, p).total, 'Resource cards in hand'),
        _stat(Icons.auto_stories_outlined, player.cards.length, 'Lore cards in hand'),
        if (!compact) ...[
          _stat(Icons.cottage_outlined, g.inns(p), 'Inns'),
          _stat(Icons.fort_outlined, g.guildhalls(p), 'Guildhalls'),
          _stat(Icons.route_outlined, g.longestPassage(p), 'Longest line of Passages'),
        ],
        for (final a in awards) _AwardBadge(a, compact: compact),
      ],
    );
    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: EdgeInsets.fromLTRB(compact ? 6 : 10, compact ? 5 : 8, compact ? 8 : 12, compact ? 5 : 8),
      margin: EdgeInsets.symmetric(vertical: compact ? 3 : 0),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(Look.panel, colour, active ? 0.22 : 0.08)!.withValues(alpha: 0.92),
            Look.panel.withValues(alpha: 0.82),
          ],
        ),
        borderRadius: BorderRadius.circular(compact ? 14 : 20),
        border: Border.all(color: active ? colour : Colors.white12, width: active ? 2 : 1),
        boxShadow: [
          if (active) BoxShadow(color: colour.withValues(alpha: 0.45), blurRadius: 18),
          const BoxShadow(color: Colors.black45, blurRadius: 10, offset: Offset(0, 4)),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Sigil(p, player.name, size: slim ? 24 : (compact ? 28 : 46)),
          SizedBox(width: slim ? 5 : (compact ? 6 : 10)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (t.isBot(p))
                      Tooltip(
                        message: t.online == null ? 'A bot (${t.levelOf(p).label})' : 'A bot',
                        child: Padding(
                          padding: EdgeInsets.only(right: slim ? 2 : 4),
                          child: Icon(Icons.smart_toy, size: slim ? 12 : 14, color: Colors.white60),
                        ),
                      )
                    else if (t.isAway(p))
                      const Tooltip(
                        message: 'Away: a bot plays for them until they are back',
                        child: Padding(
                          padding: EdgeInsets.only(right: 4),
                          child: Icon(Icons.wifi_off, size: 14, color: Colors.white60),
                        ),
                      ),
                    Expanded(child: name),
                    points,
                  ],
                ),
                if (status != null && !compact)
                  Text(status, style: const TextStyle(fontSize: 11, color: Colors.white54)),
                const SizedBox(height: 3),
                stats,
                SizedBox(height: compact ? 4 : 6),
                _PointsTrack(shown, colour, compact: compact),
              ],
            ),
          ),
        ],
      ),
    );
    return active ? _Breathe(colour: colour, radius: compact ? 14 : 20, child: card) : card;
  }
}

/// Points toward the target as a row of small gems: lit up to the score, gold past it.
class _PointsTrack extends StatelessWidget {
  const _PointsTrack(this.points, this.colour, {required this.compact});
  final int points;
  final Color colour;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 5.0 : 7.0;
    return Row(
      children: [
        for (var i = 0; i < Rules.targetPoints; i++)
          Expanded(
            child: Container(
              height: size,
              margin: EdgeInsets.only(right: i == Rules.targetPoints - 1 ? 0 : 2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(size / 2),
                gradient: i < points
                    ? LinearGradient(
                        colors: [Color.lerp(colour, Colors.white, 0.35)!, colour],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      )
                    : null,
                color: i < points ? null : Colors.white.withValues(alpha: 0.08),
                boxShadow: [if (i < points) BoxShadow(color: colour.withValues(alpha: 0.5), blurRadius: 4)],
              ),
            ),
          ),
      ],
    );
  }
}

/// A slow glow round [child]: whose turn it is, what to press. It breathes three times when it
/// appears (a new turn, the dice to roll), then holds steady. A glow that kept breathing made the
/// browser redraw the whole table 60 times a second all match long, even with nothing else moving
/// (measured on a laptop: about 11 W more, as much as the lighter 3D board saves).
class _Breathe extends StatefulWidget {
  const _Breathe({required this.child, required this.colour, this.radius = 14});
  final Widget child;
  final Color colour;
  final double radius;

  @override
  State<_Breathe> createState() => _BreatheState();
}

class _BreatheState extends State<_Breathe> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void initState() {
    super.initState();
    _breathe();
  }

  Future<void> _breathe() async {
    try {
      // (on the web a breath can end in the frame that removes this: stop if it's gone)
      for (var i = 0; i < 3; i++) {
        await _c.forward().orCancel;
        if (!mounted) return;
        await _c.reverse().orCancel;
        if (!mounted) return;
      }
      await _c.animateTo(0.5).orCancel; // the steady glow: half a breath
    } on TickerCanceled {
      // gone mid-breath (the turn moved on)
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Prefs.calm.value || (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final k = Curves.easeInOut.transform(_c.value);
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            boxShadow: [
              BoxShadow(
                color: widget.colour.withValues(alpha: 0.18 + 0.3 * k),
                blurRadius: 10 + 16 * k,
                spreadRadius: k * 2,
              ),
            ],
          ),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// Online: speech bubbles by the cards of players who just said something.
class _Bubbles extends StatefulWidget {
  const _Bubbles(this.t, this.seats, this.stack);
  final TableCubit t;
  final List<GlobalKey> seats;
  final GlobalKey stack;

  @override
  State<_Bubbles> createState() => _BubblesState();
}

class _BubblesState extends State<_Bubbles> {
  // bubbles come and go with the clock, not only when the room changes
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stack = widget.stack.currentContext?.findRenderObject() as RenderBox?;
    if (stack == null || !stack.hasSize) return const SizedBox.shrink();
    final t = widget.t;
    final bubbles = <Widget>[];
    for (var p = 0; p < t.game.playerCount && p < widget.seats.length; p++) {
      final id = t.saying(p);
      final box = widget.seats[p].currentContext?.findRenderObject() as RenderBox?;
      if (id == null || box == null || !box.hasSize) continue;
      final rect = stack.globalToLocal(box.localToGlobal(Offset.zero)) & box.size;
      final below = rect.center.dy < stack.size.height / 2;
      bubbles.add(
        Positioned(
          left: rect.left + 12,
          top: below ? rect.bottom + 6 : null,
          bottom: below ? null : stack.size.height - rect.top + 6,
          child: IgnorePointer(
            child: TweenAnimationBuilder<double>(
              key: ValueKey('$p-$id-${t.online?.room?.say[t.online!.room!.seats[p].uid]}'),
              tween: Tween(begin: 0.6, end: 1),
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutBack,
              builder: (context, k, child) => Transform.scale(scale: k, child: child),
              child: ChatBubble(id, colour: Look.player(p)),
            ),
          ),
        ),
      );
    }
    return Stack(children: bubbles);
  }
}

class _AwardBadge extends StatelessWidget {
  const _AwardBadge(this.a, {this.compact = false});
  final Award a;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '${a.label}: ${a.text}. Worth ${Rules.awardPoints} points.',
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 6, vertical: 1),
        decoration: BoxDecoration(
          color: const Color(0xFFE3B04B).withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE3B04B).withValues(alpha: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_awardIcon(a), size: 12, color: const Color(0xFFE3B04B)),
            if (!compact) ...[
              const SizedBox(width: 3),
              Text(a.label, style: const TextStyle(fontSize: 10.5, color: Color(0xFFE3B04B))),
            ],
          ],
        ),
      ),
    );
  }
}

IconData _awardIcon(Award a) => switch (a) {
  Award.passage => Icons.route,
  Award.warden => Icons.shield_moon,
};

// ---- What is going on, over the bottom of the island -------------------------------------------

/// A hint for the player on the device, or else the latest thing that happened.
class _Banner extends StatelessWidget {
  const _Banner(this.t, this.s, {this.events = true});
  final TableCubit t;
  final TableState s;

  /// Show the latest event when there is no hint (off when the chronicle feed shows it).
  final bool events;

  @override
  Widget build(BuildContext context) {
    final g = t.game;
    return ValueListenableBuilder<bool>(
      valueListenable: Prefs.hints,
      builder: (context, hints, _) {
        final hint = hints ? _hint(t, s) : null;
        final last = g.log.isEmpty ? '' : g.log.last;
        if (hint == null && (!events || last.isEmpty)) return const SizedBox.shrink();
        final yours = hint != null && t.myMove;
        final Widget body;
        if (hint != null) {
          body = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                yours ? Icons.touch_app_rounded : Icons.hourglass_top_rounded,
                size: 18,
                color: yours ? Look.ember : Colors.white54,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  hint,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: yours ? const Color(0xFFFFE1B8) : Colors.white70,
                    fontSize: 13.5,
                    fontWeight: yours ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          );
        } else {
          body = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ChronicleSeal(ChronicleKind.of(last), size: 22),
              const SizedBox(width: 8),
              Flexible(
                child: Text.rich(
                  chronicleSpan(last, g, const TextStyle(color: Colors.white, fontSize: 13.5), icon: 17),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );
        }
        return IgnorePointer(
          child: Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a),
                  child: child,
                ),
              ),
              child: Container(
                key: ValueKey(hint ?? last),
                padding: const EdgeInsets.fromLTRB(12, 7, 16, 7),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: yours
                        ? const [Color(0xE63A2210), Color(0xE61C1008)]
                        : [Colors.black.withValues(alpha: 0.62), Colors.black.withValues(alpha: 0.5)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: yours ? Look.ember.withValues(alpha: 0.75) : Colors.white.withValues(alpha: 0.08),
                  ),
                  boxShadow: [if (yours) BoxShadow(color: Look.ember.withValues(alpha: 0.25), blurRadius: 16)],
                ),
                child: body,
              ),
            ),
          ),
        );
      },
    );
  }
}

String? _hint(TableCubit t, TableState s) {
  final g = t.game;
  final me = t.me;
  if (g.isOver) return null;
  if (t.timedOut) {
    return g.actor == me ? 'Time is up: your turn is finished for you.' : 'Time is up for ${g.players[g.actor].name}.';
  }
  if (!t.myMove || me == null) {
    final who = g.players[g.actor].name;
    if (g.discarding.isNotEmpty) return '$who has too many cards and is discarding…';
    return g.offer != null ? '$who is thinking about the offer…' : '$who is playing…';
  }
  if (g.phase == Phase.setup) {
    if (g.setupInn != null) return 'Tap a glowing side next to it for its free Passage.';
    return g.setupStep >= g.playerCount
        ? 'Place your second Inn on a glowing corner. You get 1 of each resource around it.'
        : 'Place your Home Inn on a glowing corner. No Reckoning can destroy it.';
  }
  if (g.discarding.isNotEmpty) {
    return 'A 7 and you hold more than ${Rules.handLimit} cards: discard ${g.discardOwed[me]} of them.';
  }
  if (g.offer case final o?) {
    if (o.to == me) {
      return o.counters == 0
          ? '${g.players[o.from].name} offers you a trade.'
          : '${g.players[o.from].name} sends back a counter-offer.';
    }
    final then = o.waiting.isEmpty ? '' : ', then ${o.waiting.map((p) => g.players[p].name).join(', ')}';
    return 'Waiting for ${g.players[o.to].name} to answer your offer$then.';
  }
  if (g.placingTotem) {
    return 'Tap any tile to move the totem there and take 1 resource from a rival on it. '
        'The next Flood or Volcano also hits the totem\'s tile.';
  }
  if (!g.rolled) {
    final n = g.players[me].hand.total;
    return n > Rules.handLimit
        ? 'Your turn: roll the dice. You hold $n cards, so a 7 makes you discard ${n ~/ 2}.'
        : 'Your turn: roll the dice.';
  }
  return switch (s.tool) {
    Tool.passage =>
      g.freePassages > 0 ? 'Tap a glowing side to build a free Passage.' : 'Tap a glowing side to build a Passage.',
    Tool.inn => 'Tap a glowing corner to build an Inn.',
    Tool.guildhall => 'Tap one of your Inns to raise it into a Guildhall.',
    Tool.expedition => 'Tap a tile: the number shows what it gives this round.',
    Tool.ward => 'Tap one of your buildings to guard it with the Storm Ward.',
    Tool.crater => 'Earthshaker: tap a tile next to the crater to move the Volcano there.',
    Tool.tide => 'Tide Turner: tap a tile the disaster will hit to turn it Rich.',
    Tool.rise => 'Rise from Ash: tap a glowing corner for your free Inn.',
    Tool.secret => 'Secret Passage: tap a glowing side. It may run past a rival\'s building.',
    Tool.cove => 'Hidden Cove: tap a glowing coast side for your ${t.coveKind.label} harbour.',
    Tool.none when g.finalRound =>
      'FINAL ROUND: ${g.players[g.reached.first].name} reached ${Rules.targetPoints} points. '
          'Highest score when the round ends wins.',
    Tool.none =>
      g.freePassages > 0
          ? 'Masons: you have ${g.freePassages} free Passage${g.freePassages == 1 ? '' : 's'} to build.'
          : null,
  };
}

// ---- The dock: the hand and the moves of the player on the device ------------------------------

class _Dock extends StatelessWidget {
  const _Dock(this.t, this.s, {required this.wide});
  final TableCubit t;
  final TableState s;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final hand = _Hand(t, s);
    final moves = _Moves(t, s);
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Look.deepSea.withValues(alpha: 0), Look.deepSea.withValues(alpha: 0.9)],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      child: wide
          // the hint floats over the sea above the dock, so the moves get the whole width
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                hand,
                const SizedBox(width: 16),
                Expanded(
                  child: Align(alignment: Alignment.centerRight, child: moves),
                ),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SingleChildScrollView(scrollDirection: Axis.horizontal, child: hand),
                const SizedBox(height: 6),
                moves,
              ],
            ),
    );
  }
}

/// The resource cards and lore cards of the player on the device.
class _Hand extends StatelessWidget {
  const _Hand(this.t, this.s, {this.card = 58});
  final TableCubit t;
  final TableState s;

  /// How wide each card is drawn.
  final double card;

  @override
  Widget build(BuildContext context) {
    final g = t.game;
    final me = t.me;
    if (me == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          t.shared && !g.isOver
              ? (t.mustPass ? 'Hands are hidden until the device is passed.' : 'Hands are hidden while the bots play.')
              : '',
          style: const TextStyle(color: Colors.white54),
        ),
      );
    }
    final player = g.players[me];
    final incoming = _Incoming.of(context, me);
    final rates = g.phase == Phase.play ? {for (final r in Resource.values) r: g.tradeRate(me, r)} : null;
    final lore = [
      for (final c in DevCard.values)
        if (player.has(c) > 0) c,
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final r in Resource.values)
          _HandCard(
            card: CardFace.resource(
              r,
              width: card,
              count: player.hand[r] - incoming[r],
              corner: rates != null && rates[r]! < Rules.bankRate ? '${rates[r]}:1' : null,
            ),
            tooltip: '${player.hand[r]} ${r.label}${rates == null ? '' : ' · the bank takes ${rates[r]} for 1'}',
          ),
        if (lore.isNotEmpty) const SizedBox(width: 10),
        for (final c in lore)
          _HandCard(
            card: CardFace.lore(
              c,
              width: card,
              count: player.has(c),
              dim: c != DevCard.relic && _loreBlock(g, me, c) != null,
            ),
            tooltip: '${c.label}: ${c.text}',
            onTap: () => showDialog<void>(context: context, builder: (_) => _LoreDialog(t, me, c)),
          ),
      ],
    );
  }
}

class _HandCard extends StatelessWidget {
  const _HandCard({required this.card, required this.tooltip, this.onTap});
  final Widget card;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: GestureDetector(
        onTap: onTap,
        child: MouseRegion(cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click, child: card),
      ),
    ),
  );
}

/// Why [me] cannot play [c] now, or null if they can (its target is picked afterwards).
String? _loreBlock(Game g, int me, DevCard c) {
  if (c == DevCard.relic) return 'An Ancient Relic counts 1 point by itself.';
  if (g.actor != me || g.phase != Phase.play) return 'Lore cards are played on your own turn.';
  return g.validate(PlayCard(me, c), anyTarget: true);
}

/// The board tool that picks where a lore card goes, for the cards that need one.
Tool? _loreTool(DevCard c) => switch (c) {
  DevCard.ward => Tool.ward,
  DevCard.earthshaker => Tool.crater,
  DevCard.tideTurner => Tool.tide,
  DevCard.riseFromAsh => Tool.rise,
  DevCard.secretPassage => Tool.secret,
  DevCard.hiddenCove => Tool.cove,
  _ => null,
};

/// A lore card in close-up: what it does, and playing it.
class _LoreDialog extends StatefulWidget {
  const _LoreDialog(this.t, this.me, this.card);
  final TableCubit t;
  final int me;
  final DevCard card;

  @override
  State<_LoreDialog> createState() => _LoreDialogState();
}

class _LoreDialogState extends State<_LoreDialog> {
  Bag picks = Bag();
  Resource? named;

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final g = t.game;
    final c = widget.card;
    final me = widget.me;
    final block = _loreBlock(g, me, c);
    final List<Resource> chosen = [
      for (final r in Resource.values)
        for (var i = 0; i < picks[r]; i++) r,
    ];
    final ready =
        block == null &&
        switch (c) {
          DevCard.bounty => chosen.length == Rules.bountyTake,
          DevCard.tribute || DevCard.hiddenCove => named != null,
          _ => true,
        };
    void play() {
      final String? error;
      if (_loreTool(c) case final tool?) {
        // the card is played once its spot on the board is tapped
        if (c == DevCard.hiddenCove) t.coveKind = named!;
        Navigator.pop(context);
        if (t.state.tool != tool) t.setTool(tool);
        return;
      }
      switch (c) {
        case DevCard.bounty:
          error = t.act(PlayCard(me, c, picks: chosen));
        case DevCard.tribute:
          error = t.act(PlayCard(me, c, picks: [named!]));
        case DevCard.masons:
          error = t.act(PlayCard(me, c));
          if (error == null && t.state.tool != Tool.passage) t.setTool(Tool.passage);
        default:
          error = t.act(PlayCard(me, c));
      }
      if (error == null) Navigator.pop(context);
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 440),
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
        decoration: Look.card(radius: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('LORE CARD', style: Look.label),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CardFace.lore(c, width: 110),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.label,
                        style: TextStyle(
                          fontFamily: 'Cinzel',
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: loreHue(c),
                        ),
                      ),
                      Text('You hold ${g.players[me].has(c)}', style: const TextStyle(color: Colors.white54)),
                      const SizedBox(height: 10),
                      Text(c.text, style: const TextStyle(color: Colors.white70, height: 1.35)),
                      const SizedBox(height: 8),
                      Text(
                        c == DevCard.relic && g.players[me].relics.isNotEmpty
                            ? 'Yours: ${g.players[me].relics.join(', ')}.'
                            : '${c.family.label} card · ${c.family.text}.',
                        style: TextStyle(color: familyHue(c.family), fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (c == DevCard.bounty && block == null) ...[
              const SizedBox(height: 12),
              Text('Pick ${Rules.bountyTake}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
              BagPicker(
                value: picks,
                onChanged: (b) => setState(() => picks = b.total <= Rules.bountyTake ? b : picks),
              ),
            ],
            if ((c == DevCard.tribute || c == DevCard.hiddenCove) && block == null) ...[
              if (c == DevCard.hiddenCove) ...[
                const SizedBox(height: 12),
                const Text(
                  'The harbour trades 2 of this for 1 of anything',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final r in Resource.values)
                    _ResourceCard(r, selected: named == r, enabled: true, onTap: () => setState(() => named = r)),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(block ?? '', style: const TextStyle(color: Look.ember, fontSize: 12)),
                ),
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
                if (c != DevCard.relic) ...[
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: ready ? play : null,
                    child: Text(switch (c) {
                      DevCard.ward => 'Choose a building',
                      DevCard.earthshaker || DevCard.tideTurner => 'Choose a tile',
                      DevCard.riseFromAsh => 'Choose a corner',
                      DevCard.secretPassage || DevCard.hiddenCove => 'Choose a side',
                      _ => 'Play',
                    }),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The moves open to the player on the device.
class _Moves extends StatelessWidget {
  const _Moves(this.t, this.s, {this.column = false});
  final TableCubit t;
  final TableState s;

  /// One under another, full width (a phone held sideways), instead of a wrapping row.
  final bool column;

  Game get g => t.game;

  @override
  Widget build(BuildContext context) {
    final me = t.me;
    // an offer of mine waits for its answer: it can be withdrawn while they think
    Widget wrap(List<Widget> children) => column
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: children,
          )
        : Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: children,
          );

    if (g.offer case final o? when me != null && o.from == me && !g.isOver && !t.timedOut) {
      return wrap([
        _OfferCard(g, o, mine: true),
        ForgeButton(
          key: const Key('withdrawOffer'),
          metal: Metal.iron,
          icon: Icons.undo_rounded,
          label: 'Withdraw',
          onTap: () => t.act(CancelOffer(me)),
        ),
      ]);
    }
    if (g.isOver || !t.myMove || me == null || g.phase == Phase.setup) return const SizedBox(height: 4);

    if (g.discarding.isNotEmpty) {
      final owed = g.discardOwed[me] ?? 0;
      return wrap([
        _Ticking(
          () => t.discardSecondsLeft,
          (left) => ForgeButton(
            metal: Metal.ember,
            big: true,
            icon: Icons.delete_sweep,
            label: left == null ? 'Discard $owed cards' : 'Discard $owed cards · ${left}s',
            onTap: () => showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) => _DiscardDialog(t, me, owed),
            ),
          ),
        ),
      ]);
    }

    if (g.offer case final o?) {
      if (o.to == me) {
        final left = Rules.maxCounters - o.counters;
        return wrap([
          _OfferCard(g, o),
          Tooltip(
            message: g.validate(AnswerOffer(me, accept: true)) ?? 'Take the trade',
            child: ForgeButton(
              key: const Key('acceptOffer'),
              icon: Icons.handshake_rounded,
              label: 'Accept',
              onTap: g.validate(AnswerOffer(me, accept: true)) == null
                  ? () => t.act(AnswerOffer(me, accept: true))
                  : null,
            ),
          ),
          ForgeButton(
            metal: Metal.iron,
            icon: Icons.close_rounded,
            label: 'Decline',
            onTap: () => t.act(AnswerOffer(me, accept: false)),
          ),
          Tooltip(
            message: 'Send back a changed offer. $left more on this trade.',
            child: ForgeButton(
              metal: Metal.iron,
              icon: Icons.reply_rounded,
              label: o.canCounter ? 'Counter ($left)' : 'No counters left',
              onTap: o.canCounter
                  ? () => showDialog<void>(context: context, builder: (_) => _CounterDialog(t, me, o))
                  : null,
            ),
          ),
        ]);
      }
      return wrap([
        _OfferCard(g, o, mine: true),
        ForgeButton(
          metal: Metal.iron,
          icon: Icons.undo_rounded,
          label: 'Withdraw',
          onTap: () => t.act(CancelOffer(me)),
        ),
      ]);
    }

    if (!g.rolled) {
      return wrap([
        _Breathe(
          colour: Look.ember,
          radius: 12,
          child: ForgeButton(
            metal: Metal.ember,
            big: true,
            key: const Key('roll'),
            icon: Icons.casino_rounded,
            label: 'Roll the dice',
            onTap: g.placingTotem ? null : () => t.act(Roll(me)),
          ),
        ),
      ]);
    }
    if (g.placingTotem) return const SizedBox(height: 4);

    final hand = g.players[me].hand;
    final free = [
      for (final e in g.buildings.entries)
        if (e.value.owner == me && e.value.guildhall && !g.expeditionsUsed.contains(e.key)) e.key,
    ];
    String? blocked(BuildKind k) {
      final (left, spots) = switch (k) {
        BuildKind.passage => (g.passageCount(me) < Rules.maxPassages, g.passageSpots(me).isNotEmpty),
        BuildKind.inn => (g.inns(me) < Rules.maxInns, g.innSpots(me).isNotEmpty),
        BuildKind.guildhall => (
          g.guildhalls(me) < Rules.maxGuildhalls,
          g.buildings.values.any((b) => b.owner == me && !b.guildhall),
        ),
      };
      if (!left) return 'None left';
      if (!spots) return k == BuildKind.inn ? 'No free corner on your Passages' : 'Nowhere to build';
      if (k == BuildKind.passage && g.freePassages > 0) return null;
      if (!hand.covers(Rules.cost(k))) return 'Need ${hand.shortfall(Rules.cost(k))}';
      return null;
    }

    final buyBlock = g.validate(BuyCard(me));
    return wrap([
      for (final (k, tk) in [
        (BuildKind.passage, Tool.passage),
        (BuildKind.inn, Tool.inn),
        (BuildKind.guildhall, Tool.guildhall),
      ])
        _MoveButton(
          icon: Look.buildIcon(k),
          title: k == BuildKind.passage && g.freePassages > 0 ? 'Free Passage ×${g.freePassages}' : Look.buildName(k),
          cost: k == BuildKind.passage && g.freePassages > 0 ? null : Rules.cost(k),
          why: blocked(k),
          selected: s.tool == tk,
          keyHint: '${tk.index}',
          onTap: () => t.setTool(tk),
        ),
      _MoveButton(
        icon: Icons.auto_stories,
        title: 'Lore card',
        cost: Rules.cardCost,
        why: buyBlock,
        selected: false,
        note: '${g.deck.length} left',
        onTap: () => t.act(BuyCard(me)),
      ),
      if (free.isNotEmpty)
        _MoveButton(
          icon: Icons.explore,
          title: 'Expedition ×${free.length}',
          selected: s.tool == Tool.expedition,
          keyHint: 'X',
          onTap: () => t.setTool(Tool.expedition),
        ),
      _MoveButton(
        icon: Icons.swap_horiz,
        title: 'Trade',
        selected: false,
        keyHint: 'T',
        onTap: () => showDialog<void>(context: context, builder: (_) => _TradeDialog(t, me)),
      ),
      Tooltip(
        message: 'Pass the turn on · Key E',
        child: ForgeButton(
          key: const Key('endTurn'),
          metal: Metal.ember,
          icon: Icons.hourglass_bottom_rounded,
          label: 'End turn',
          onTap: () => t.act(EndTurn(me)),
        ),
      ),
    ]);
  }
}

/// A trade on the table, as a card with the offerer's seal: what each side gets.
class _OfferCard extends StatelessWidget {
  const _OfferCard(this.g, this.o, {this.mine = false});
  final Game g;
  final Offer o;

  /// The player on the device made it and waits for the answer.
  final bool mine;

  @override
  Widget build(BuildContext context) {
    const note = TextStyle(color: Colors.white60, fontSize: 12);
    final from = g.players[o.from].name;
    final to = g.players[o.to].name;
    final colour = Look.player(mine ? o.to : o.from);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 7, 16, 7),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(const Color(0xFF1E1813), colour, 0.18)!, const Color(0xF0110D0A)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colour.withValues(alpha: 0.8), width: 1.4),
        boxShadow: [BoxShadow(color: colour.withValues(alpha: 0.3), blurRadius: 16)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Sigil(mine ? o.to : o.from, mine ? to : from, size: 36),
          const SizedBox(width: 10),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                mine
                    ? 'Waiting for $to${o.waiting.isEmpty ? '' : ' (then ${o.waiting.length} more)'}'
                    : o.counters == 0
                    ? '$from offers a trade'
                    : '$from counters',
                style: const TextStyle(fontFamily: 'Cinzel', fontWeight: FontWeight.w700, color: Look.parchment),
              ),
              const SizedBox(height: 3),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(mine ? 'You give ' : 'You get ', style: note),
                  BagChips(o.give, size: 20),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(Icons.swap_horiz_rounded, size: 18, color: Look.bronze),
                  ),
                  Text(mine ? 'You get ' : 'You give ', style: note),
                  BagChips(o.get, size: 20),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MoveButton extends StatefulWidget {
  const _MoveButton({
    required this.icon,
    required this.title,
    required this.selected,
    required this.onTap,
    this.cost,
    this.why,
    this.note,
    this.keyHint,
  });
  final IconData icon;

  /// The key that picks this move, shown on desktop.
  final String? keyHint;
  final String title;
  final Bag? cost;

  /// Why it cannot be used now; null when it can.
  final String? why;
  final String? note;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_MoveButton> createState() => _MoveButtonState();
}

/// A move as a forged iron plaque: a bronze seal with its sign, its name in Cinzel and its
/// price beneath. It warms on hover and glows like embers while chosen.
class _MoveButtonState extends State<_MoveButton> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final on = widget.why == null;
    final chosen = widget.selected;
    final edge = chosen ? Look.ember : Look.bronze.withValues(alpha: on ? (hover ? 0.9 : 0.5) : 0.15);
    final short = isShortScreen(context);
    return Tooltip(
      message: [
        widget.why ?? widget.note ?? widget.title,
        if (widget.keyHint != null) 'Key ${widget.keyHint}',
      ].join(' · '),
      child: MouseRegion(
        cursor: on ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: GestureDetector(
          onTap: on ? widget.onTap : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            transform: Matrix4.translationValues(0, hover && on && !chosen ? -2 : 0, 0),
            padding: short ? const EdgeInsets.fromLTRB(4, 4, 8, 4) : const EdgeInsets.fromLTRB(6, 6, 14, 6),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: chosen
                    ? const [Color(0xFF4A2A14), Color(0xFF26150A)]
                    : on
                    ? const [Color(0xFF332A21), Color(0xFF1A1511)]
                    : const [Color(0xFF1E1A16), Color(0xFF15120F)],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: edge, width: chosen ? 1.6 : 1.1),
              boxShadow: [
                const BoxShadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 3)),
                if (chosen) BoxShadow(color: Look.ember.withValues(alpha: 0.45), blurRadius: 18),
                if (hover && on && !chosen) BoxShadow(color: Look.bronze.withValues(alpha: 0.25), blurRadius: 14),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: short ? 26 : 32,
                  height: short ? 26 : 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      center: const Alignment(-0.3, -0.4),
                      colors: on
                          ? const [Color(0xFFF2D28A), Color(0xFFB0813A), Color(0xFF6E4A1C)]
                          : const [Color(0xFF5A5048), Color(0xFF3A332C), Color(0xFF26211C)],
                    ),
                    boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 2))],
                  ),
                  child: Icon(widget.icon, size: short ? 14 : 17, color: on ? const Color(0xFF2A1A08) : Colors.white30),
                ),
                SizedBox(width: short ? 7 : 9),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Cinzel',
                          fontWeight: FontWeight.w700,
                          fontSize: short ? 12.5 : 14,
                          color: on ? Look.parchment : Colors.white38,
                        ),
                      ),
                      if (widget.cost != null) ...[
                        SizedBox(height: short ? 1 : 2),
                        Opacity(
                          opacity: on ? 1 : 0.45,
                          child: BagChips(widget.cost!, size: short ? 11 : 13),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---- The board, and what a tap on it does -----------------------------------------------------

class _Board extends StatelessWidget {
  const _Board(this.t, this.s, {this.boardKey, this.inset = EdgeInsets.zero, this.view3d, this.interactive = true});
  final TableCubit t;
  final TableState s;
  final Key? boardKey;
  final EdgeInsets inset;

  /// Where the 3D board shows each tile, when the "3D board" setting is on (the default).
  final Board3DView? view3d;

  /// False while a curtain or lesson covers the board.
  final bool interactive;

  Game get g => t.game;

  /// Every Guildhall of [p] that has not sent its Expedition this turn.
  List<Vertex> _freeGuildhalls(int p) => [
    for (final e in g.buildings.entries)
      if (e.value.owner == p && e.value.guildhall && !g.expeditionsUsed.contains(e.key)) e.key,
  ];

  BoardTargets _targets() {
    final p = t.me;
    if (p == null || !t.myMove) return BoardTargets.none;
    if (g.phase == Phase.setup) {
      final placed = g.setupInn;
      if (placed == null) {
        return BoardTargets(
          corners: {
            for (final v in g.allVertices)
              if (g.spotFree(v)) v,
          },
        );
      }
      return BoardTargets(
        sides: {
          for (final e in placed.edges)
            if (g.edgeOnIsland(e) && !g.passages.containsKey(e)) e,
        },
      );
    }
    if (g.offer != null || g.discarding.isNotEmpty) return BoardTargets.none;
    // (a Totem Call may be played before the roll, so the totem can move before it too)
    if (g.placingTotem) {
      return BoardTargets(
        tiles: {
          for (final h in g.tiles.keys)
            if (h != g.totem) h: g.totemVictims(h, p).isEmpty ? '' : BoardTargets.steal,
        },
      );
    }
    if (!g.rolled) return BoardTargets.none;
    return switch (s.tool) {
      Tool.passage => BoardTargets(sides: g.passageSpots(p).toSet()),
      Tool.inn => BoardTargets(corners: g.innSpots(p).toSet()),
      Tool.guildhall => BoardTargets(
        corners: {
          for (final e in g.buildings.entries)
            if (e.value.owner == p && !e.value.guildhall) e.key,
        },
      ),
      Tool.expedition => BoardTargets(
        tiles: {
          for (final v in _freeGuildhalls(p))
            for (final h in g.expeditionTiles(v)) h: '+${g.expeditionYield(h)}',
        },
      ),
      Tool.ward => BoardTargets(
        corners: {
          for (final e in g.buildings.entries)
            if (e.value.owner == p && (!e.value.home || e.value.guildhall) && !e.value.warded) e.key,
        },
      ),
      Tool.crater => BoardTargets(tiles: {for (final h in g.craterMoves()) h: ''}),
      Tool.tide => BoardTargets(tiles: {for (final h in g.turnableTiles()) h: '×2'}),
      Tool.rise => BoardTargets(corners: g.riseSpots(p).toSet()),
      Tool.secret => BoardTargets(sides: g.secretSpots(p).toSet()),
      Tool.cove => BoardTargets(sides: g.coveSides(p).toSet()),
      Tool.none => BoardTargets.none,
    };
  }

  /// Moves the totem to [h]; asks whom to take from when more than one rival is there.
  Future<void> _placeTotem(BuildContext context, int p, Hex h) async {
    final victims = g.totemVictims(h, p);
    if (victims.length <= 1) {
      t.act(PlaceTotem(p, h, from: victims.isEmpty ? null : victims.single));
      return;
    }
    final from = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Take a resource from'),
        children: [
          for (final v in victims)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(v),
              child: Row(
                children: [
                  CircleAvatar(radius: 7, backgroundColor: Look.player(v)),
                  const SizedBox(width: 10),
                  Text('${g.players[v].name} (${g.players[v].hand.total} in hand, ${g.publicPoints(v)} points)'),
                ],
              ),
            ),
        ],
      ),
    );
    if (from != null) t.act(PlaceTotem(p, h, from: from));
  }

  void _corner(int p, Vertex v) {
    if (g.phase == Phase.setup) {
      t.act(PlaceInn(p, v));
    } else if (s.tool == Tool.inn) {
      t.act(BuildInn(p, v));
    } else if (s.tool == Tool.guildhall) {
      t.act(BuildGuildhall(p, v));
    } else if (s.tool == Tool.ward) {
      t.act(PlayCard(p, DevCard.ward, at: v));
    } else if (s.tool == Tool.rise) {
      t.act(PlayCard(p, DevCard.riseFromAsh, at: v));
    }
  }

  void _side(int p, Edge e) {
    if (g.phase == Phase.setup) {
      t.act(PlacePassage(p, e));
    } else if (s.tool == Tool.passage) {
      t.act(BuildPassage(p, e));
    } else if (s.tool == Tool.secret) {
      t.act(PlayCard(p, DevCard.secretPassage, side: e));
    } else if (s.tool == Tool.cove) {
      t.act(PlayCard(p, DevCard.hiddenCove, side: e, picks: [t.coveKind]));
    }
  }

  void _tile(BuildContext context, int p, Hex h) {
    if (g.placingTotem) {
      _placeTotem(context, p, h);
      return;
    }
    if (s.tool == Tool.crater) {
      t.act(PlayCard(p, DevCard.earthshaker, tile: h));
      return;
    }
    if (s.tool == Tool.tide) {
      t.act(PlayCard(p, DevCard.tideTurner, tile: h));
      return;
    }
    final from = _freeGuildhalls(p).where((v) => v.hexes.contains(h));
    if (from.isNotEmpty) t.act(Expedition(p, from.first, h));
  }

  @override
  Widget build(BuildContext context) {
    final p = t.me ?? 0;
    final version = s.version * 10 + s.tool.index;
    final targets = _targets();
    // pinch or scroll to look closer: on a phone the island is small
    Widget flat({Key? key}) => InteractiveViewer(
      maxScale: 3,
      child: ValueListenableBuilder<String>(
        valueListenable: Prefs.numbers,
        builder: (context, numbers, _) => IslesBoard(
          key: key,
          inset: inset,
          game: g,
          version: version,
          targets: targets,
          numbers: numbers,
          hidden: t.mustPass,
          onCorner: (v) => _corner(p, v),
          onSide: (e) => _side(p, e),
          onTile: (h) => _tile(context, p, h),
        ),
      ),
    );
    Widget board;
    if (!board3dSupported || view3d == null) {
      board = flat(key: boardKey);
    } else {
      board = _board3d(flat);
    }
    return MatchSounds(game: g, version: version, hidden: t.mustPass, child: board);
  }

  Widget _board3d(Widget Function({Key? key}) flat) {
    final p = t.me ?? 0;
    final version = s.version * 10 + s.tool.index;
    final targets = _targets();
    // the sound setting too: the 3D board makes its own sea and wind
    return ListenableBuilder(
      listenable: Listenable.merge([Prefs.board3d, Prefs.sound, Prefs.batterySaver, Prefs.numbers]),
      builder: (context, _) {
        if (!Prefs.board3d.value) return flat(key: boardKey);
        // the 3D board has its own camera: no InteractiveViewer round it
        return Board3D(
          key: boardKey,
          game: g,
          version: version,
          targets: targets,
          player: p,
          view: view3d,
          interactive: interactive,
          // the pass & play curtain hides the board entirely: it can stop drawing
          hidden: t.mustPass,
          sound: Prefs.sound.value,
          saver: Prefs.batterySaver.value,
          numbers: Prefs.numbers.value,
          onCorner: (v) => _corner(p, v),
          onSide: (e) => _side(p, e),
          onTile: (h) => _tile(context, p, h),
          onFallback: (why) => ScaffoldMessenger.maybeOf(
            context,
          )?.showSnackBar(SnackBar(content: Text('Showing the 2D board: $why.'), duration: const Duration(seconds: 4))),
          fallback: flat(),
        );
      },
    );
  }
}

/// Asks, then ends the match: online (host only) for everyone, on this device by dropping the save.
Future<void> endMatch(BuildContext context, TableCubit t) async {
  final online = t.online;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('End the match?'),
      content: Text(
        online != null
            ? 'The match ends for everyone at the table. Nobody wins.'
            : 'The match is thrown away and cannot be continued.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep playing')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB3402A), foregroundColor: Look.parchment),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('End match'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  if (online != null) {
    try {
      await online.endMatch();
    } on Object catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not end the match: $e')));
      }
    }
    return;
  }
  Prefs.islesMatch.value = '';
  Navigator.of(context).pop(TableScreen.ended);
}

// ---- The bar above the board -------------------------------------------------------------------

class _TopBar extends StatelessWidget {
  const _TopBar(this.t);
  final TableCubit t;

  @override
  Widget build(BuildContext context) {
    final g = t.game;
    final phone = MediaQuery.sizeOf(context).width < 600;
    final short = isShortScreen(context);
    return Container(
      padding: short ? const EdgeInsets.fromLTRB(4, 2, 6, 2) : const EdgeInsets.fromLTRB(6, 4, 8, 4),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black.withValues(alpha: 0.55), Colors.black.withValues(alpha: 0)],
        ),
      ),
      child: Row(
        children: [
          _BarButton(
            tooltip: t.online != null ? 'Leave the match' : 'Leave (the match is saved)',
            icon: Icons.arrow_back_rounded,
            onTap: () => Navigator.of(context).maybePop(),
          ),
          SizedBox(width: short ? 4 : 8),
          _RoundPlate(g),
          SizedBox(width: short ? 6 : 10),
          if (t.online != null && !g.isOver) _TurnTimer(t),
          Expanded(child: _EventChip(g)),
          if (t.online != null && t.me != null)
            _BarButton(
              key: const Key('chat'),
              tooltip: 'Quick chat',
              icon: Icons.chat_bubble_outline_rounded,
              onTap: () => showModalBottomSheet<void>(
                context: context,
                backgroundColor: Look.panel,
                builder: (sheet) => ChatPicker(
                  onPick: (id) {
                    Navigator.pop(sheet);
                    t.say(id);
                  },
                ),
              ),
            ),
          if (!phone)
            _BarButton(
              key: const Key('rules'),
              tooltip: 'Rulebook',
              icon: Icons.menu_book_rounded,
              onTap: () => showRulesSheet(context),
            ),
          _BarButton(
            key: const Key('chronicle'),
            tooltip: 'The Chronicle: what happened (C)',
            icon: Icons.history_edu_rounded,
            onTap: () => showChronicle(context, t),
          ),
          _BarButton(
            key: const Key('settings'),
            tooltip: 'Settings (S)',
            icon: Icons.settings_rounded,
            glow: true,
            onTap: () => showMatchSettings(context, t),
          ),
        ],
      ),
    );
  }
}

/// The round, on a small bronze-edged plate; during the final round it burns gold.
class _RoundPlate extends StatelessWidget {
  const _RoundPlate(this.g);
  final Game g;

  @override
  Widget build(BuildContext context) {
    final gold = g.finalRound;
    final text = g.phase == Phase.setup ? 'Setting up' : 'Round ${g.round}';
    final short = isShortScreen(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      padding: short ? const EdgeInsets.fromLTRB(9, 3, 11, 3) : const EdgeInsets.fromLTRB(12, 5, 14, 5),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: gold ? const [Color(0xFF5A4214), Color(0xFF2A1E08)] : const [Color(0xFF2E261E), Color(0xFF17120E)],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: (gold ? const Color(0xFFF2C14E) : Look.bronze).withValues(alpha: 0.7)),
        boxShadow: [
          const BoxShadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 3)),
          if (gold) BoxShadow(color: const Color(0xFFF2C14E).withValues(alpha: 0.35), blurRadius: 16),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            gold ? Icons.flag_rounded : Icons.wb_twilight_rounded,
            size: 16,
            color: gold ? const Color(0xFFF2C14E) : Look.bronze,
          ),
          const SizedBox(width: 7),
          Text(
            text,
            style: TextStyle(
              fontFamily: 'Cinzel',
              fontSize: short ? 14 : 16,
              fontWeight: FontWeight.w700,
              color: Look.parchment,
            ),
          ),
        ],
      ),
    );
  }
}

/// A round bronze-rimmed button for the top bar.
class _BarButton extends StatefulWidget {
  const _BarButton({super.key, required this.tooltip, required this.icon, required this.onTap, this.glow = false});
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool glow;

  @override
  State<_BarButton> createState() => _BarButtonState();
}

class _BarButtonState extends State<_BarButton> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final d = isShortScreen(context) ? 34.0 : 40.0;
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => hover = true),
          onExit: (_) => setState(() => hover = false),
          child: GestureDetector(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: d,
              height: d,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  center: const Alignment(-0.3, -0.5),
                  colors: hover
                      ? const [Color(0xFF4A3B28), Color(0xFF1E1812)]
                      : const [Color(0xFF332A20), Color(0xFF15110D)],
                ),
                border: Border.all(color: Look.bronze.withValues(alpha: hover ? 0.95 : (widget.glow ? 0.7 : 0.45))),
                boxShadow: [
                  const BoxShadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 2)),
                  if (hover || widget.glow)
                    BoxShadow(color: Look.bronze.withValues(alpha: hover ? 0.4 : 0.15), blurRadius: 12),
                ],
              ),
              child: Icon(widget.icon, size: d / 2, color: hover ? Look.parchment : const Color(0xFFE2C48E)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the chronicle beside the table; it keeps up with the match while open.
void showChronicle(BuildContext context, TableCubit t) => showSidePanel(
  context,
  builder: (_, close) => BlocProvider.value(
    value: t,
    child: BlocBuilder<TableCubit, TableState>(builder: (_, _) => ChroniclePanel(t.game, onClose: close)),
  ),
);

/// Opens the in-match settings.
void showMatchSettings(BuildContext context, TableCubit t) {
  final g = t.game;
  final canEnd = !g.isOver && (t.online == null || (t.online!.isHost && !t.online!.endedEarly));
  final keyboard = switch (Theme.of(context).platform) {
    TargetPlatform.android || TargetPlatform.iOS || TargetPlatform.fuchsia => MediaQuery.sizeOf(context).width >= 900,
    _ => true,
  };
  showSidePanel(
    context,
    builder: (_, close) => MatchSettings(
      close: close,
      actions: MatchActions(
        rules: () => showRulesSheet(context),
        chronicle: () => showChronicle(context, t),
        leave: () => Navigator.of(context).maybePop(),
        endMatch: canEnd ? () => endMatch(context, t) : null,
        shortcuts: keyboard ? () => showDialog<void>(context: context, builder: (_) => const ShortcutsCard()) : null,
        hasBots: t.online == null && [for (var i = 0; i < g.playerCount; i++) t.isBot(i)].any((b) => b),
      ),
    ),
  );
}

/// Online: how long the player to move has left before a bot moves for them.
class _TurnTimer extends StatefulWidget {
  const _TurnTimer(this.t);
  final TableCubit t;

  @override
  State<_TurnTimer> createState() => _TurnTimerState();
}

class _TurnTimerState extends State<_TurnTimer> {
  late final Timer _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final left = t.secondsLeft;
    final mine = t.myMove;
    final low = left <= 15;
    return Tooltip(
      message: 'When time runs out, a bot makes the move.',
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: (low ? Colors.redAccent : Colors.white).withValues(alpha: mine ? 0.25 : 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.timer, size: 15, color: low ? Colors.redAccent : Colors.white70),
            const SizedBox(width: 4),
            Text(
              '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}',
              style: TextStyle(fontWeight: FontWeight.w700, color: low ? Colors.redAccent : Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

/// What disaster is coming, and when.
class _EventChip extends StatelessWidget {
  const _EventChip(this.g);
  final Game g;

  @override
  Widget build(BuildContext context) {
    if (g.finalRound) {
      const gold = Color(0xFFF2C14E);
      final who = g.players[g.reached.first].name;
      return Align(
        alignment: Alignment.centerLeft,
        child: Tooltip(
          message:
              '$who reached ${Rules.targetPoints} points. Everyone finishes this round, so all players get '
              'the same number of turns. Highest score then wins; on a tie, whoever got there first.',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xCC2A2010),
              border: Border.all(color: gold, width: 1.5),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.flag_rounded, size: 18, color: gold),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Final round: $who reached ${Rules.targetPoints}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: gold, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final next = g.next;
    if (next != null) {
      final colour = Look.event(next.kind);
      String name(Hex h) => '${g.tiles[h]!.terrain.label} ${g.tiles[h]!.number ?? ''}'.trim();
      final totem = g.totem;
      final plusTotem = totem != null && !next.tiles.contains(totem) ? ' + the totem\'s ${name(totem)}' : '';
      final where = switch (next.kind) {
        EventKind.flood => 'the whole coast$plusTotem',
        EventKind.volcano => 'the ${name(next.crater!)} and around it$plusTotem',
        EventKind.reckoning => 'every building',
      };
      return LayoutBuilder(
        builder: (context, box) => box.maxWidth < 72
            // no room on a narrow bar: just the disaster's sign, its words on hover or long press
            ? Tooltip(
                message: '${next.kind.label} next round: $where',
                child: Icon(Look.eventIcon(next.kind), size: 20, color: colour),
              )
            : _chip(next, colour, where),
      );
    }
    return _quiet();
  }

  Widget _chip(Announcement next, Color colour, String where) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.18),
        border: Border.all(color: colour),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Look.eventIcon(next.kind), size: 18, color: colour),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '${next.kind.label} next round: $where',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colour, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _quiet() {
    final String text;
    if (g.phase == Phase.setup) {
      text = 'Disasters begin in round ${Rules.eventEvery}, with a warning the round before';
    } else {
      var warn = g.round;
      while (!Rules.isWarningRound(warn)) {
        warn++;
      }
      final chance = Rules.reckoningChance(eventsSinceReckoning: g.eventsSinceReckoning, hadReckoning: g.hadReckoning);
      text = 'Next disaster announced in round $warn · Reckoning chance $chance%';
    }
    return Text(
      text,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: Colors.white60),
    );
  }
}

/// Sending a changed offer back: it starts from the offer as it stands, seen from this side.
class _CounterDialog extends StatefulWidget {
  const _CounterDialog(this.t, this.me, this.offer);
  final TableCubit t;
  final int me;
  final Offer offer;

  @override
  State<_CounterDialog> createState() => _CounterDialogState();
}

class _CounterDialogState extends State<_CounterDialog> {
  late Bag give = widget.offer.get.copy();
  late Bag get = widget.offer.give.copy();

  @override
  Widget build(BuildContext context) {
    final g = widget.t.game;
    final o = widget.offer;
    final them = g.players[o.from].name;
    final hand = g.players[widget.me].hand;
    final counter = CounterOffer(widget.me, give, get);
    final error = g.validate(counter);
    final left = Rules.maxCounters - o.counters - 1;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
        decoration: Look.card(radius: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('COUNTER-OFFER', style: Look.label),
            const SizedBox(height: 4),
            Text(
              'Send $them a changed offer',
              style: const TextStyle(fontFamily: 'Cinzel', fontSize: 18, fontWeight: FontWeight.w700),
            ),
            Text(
              left > 0
                  ? 'They can accept, decline or counter again ($left more counter${left == 1 ? '' : 's'} on this trade).'
                  : 'This is the last counter on this trade: they can only accept or decline it.',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 14),
            const Text('You give', style: TextStyle(color: Colors.white54, fontSize: 12)),
            BagPicker(value: give, max: hand, onChanged: (b) => setState(() => give = b)),
            const SizedBox(height: 8),
            const Text('You get', style: TextStyle(color: Colors.white54, fontSize: 12)),
            BagPicker(value: get, onChanged: (b) => setState(() => get = b)),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(error ?? '', style: const TextStyle(color: Look.ember, fontSize: 12)),
                ),
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: error == null
                      ? () {
                          if (widget.t.act(counter) == null) Navigator.pop(context);
                        }
                      : null,
                  child: Text('Send to $them'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---- Trading ---------------------------------------------------------------------------------

/// Picking the cards to give up when a 7 is rolled and the hand is over the limit.
class _DiscardDialog extends StatefulWidget {
  const _DiscardDialog(this.t, this.me, this.owed);
  final TableCubit t;
  final int me, owed;

  @override
  State<_DiscardDialog> createState() => _DiscardDialogState();
}

class _DiscardDialogState extends State<_DiscardDialog> {
  Bag pick = Bag();

  /// Ticks the clock shown, and closes the window if time ran out and the cards were picked.
  late final Timer _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
    if (!mounted) return;
    if (widget.t.game.discarding.firstOrNull != widget.me) {
      Navigator.of(context).maybePop();
    } else {
      setState(() {});
    }
  });

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hand = widget.t.game.players[widget.me].hand;
    final left = widget.t.discardSecondsLeft;
    final short = widget.owed - pick.total;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 440),
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
        decoration: Look.card(radius: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('THE STORM TAKES ITS SHARE', style: Look.label),
            const SizedBox(height: 8),
            Text(
              'A 7 was rolled and you hold ${hand.total} cards, more than ${Rules.handLimit}. '
              'Give up ${widget.owed} of them.',
              style: const TextStyle(color: Colors.white70, height: 1.35),
            ),
            const SizedBox(height: 12),
            BagPicker(
              value: pick,
              max: hand,
              onChanged: (b) => setState(() => pick = b.total <= widget.owed ? b : pick),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    short == 0 ? 'Ready.' : 'Pick $short more.',
                    style: TextStyle(color: short == 0 ? Look.bronze : Colors.white54, fontSize: 12),
                  ),
                ),
                if (left != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(
                      '$left s, then at random',
                      style: TextStyle(color: left <= 10 ? Colors.redAccent : Colors.white54, fontSize: 12),
                    ),
                  ),
                FilledButton(
                  onPressed: short == 0
                      ? () {
                          if (widget.t.act(Discard(widget.me, pick)) == null) Navigator.pop(context);
                        }
                      : null,
                  child: const Text('Discard'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TradeDialog extends StatefulWidget {
  const _TradeDialog(this.t, this.me);
  final TableCubit t;
  final int me;

  @override
  State<_TradeDialog> createState() => _TradeDialogState();
}

class _TradeDialogState extends State<_TradeDialog> {
  Resource? give;
  Resource? get;

  /// Who the offer goes to: everyone at first; tap a player to leave them out. They are asked
  /// in turn, and the first to accept takes it.
  late final Set<int> to = {
    for (var i = 0; i < widget.t.game.playerCount; i++)
      if (i != widget.me) i,
  };
  Bag offer = Bag();
  Bag ask = Bag();

  Game get g => widget.t.game;

  static const _heading = TextStyle(
    fontFamily: 'Cinzel',
    fontSize: 17,
    fontWeight: FontWeight.w700,
    color: Look.parchment,
  );
  static const _note = TextStyle(color: Colors.white54, fontSize: 12);

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    final hand = g.players[me].hand;
    final canBank = give != null && get != null && give != get;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: Look.card(radius: 16),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(child: Text('THE MARKET', style: Look.label)),
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              Row(
                children: [
                  const Text('Your hand', style: _note),
                  const SizedBox(width: 10),
                  Expanded(child: BagChips(hand)),
                ],
              ),
              const SizedBox(height: 14),
              const Text('With the bank', style: _heading),
              const Text('Harbours you have a building on give a better rate.', style: _note),
              const SizedBox(height: 10),
              _row('Give', [
                for (final r in Resource.values)
                  _ResourceCard(
                    r,
                    badge: '${g.tradeRate(me, r)}:1',
                    selected: give == r,
                    enabled: hand[r] >= g.tradeRate(me, r),
                    onTap: () => setState(() => give = r),
                  ),
              ]),
              const SizedBox(height: 8),
              _row('Get', [
                for (final r in Resource.values)
                  _ResourceCard(r, selected: get == r, enabled: r != give, onTap: () => setState(() => get = r)),
              ]),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (canBank) ...[
                    Text('${g.tradeRate(me, give!)}', style: _heading),
                    const SizedBox(width: 4),
                    ResourceIcon(give!, size: 22),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Icon(Icons.arrow_forward, size: 18, color: Look.bronze),
                    ),
                    const Text('1', style: _heading),
                    const SizedBox(width: 4),
                    ResourceIcon(get!, size: 22),
                  ] else
                    const Text('Pick what to give and what to get.', style: _note),
                  const Spacer(),
                  FilledButton(
                    onPressed: canBank
                        ? () {
                            if (widget.t.act(BankTrade(me, give!, get!)) == null) setState(() => give = get = null);
                          }
                        : null,
                    child: const Text('Trade with the bank'),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Divider(color: Look.bronzeDark, height: 1),
              ),
              const Text('Offer to a player', style: _heading),
              const SizedBox(height: 10),
              Text(
                'Pick one or more. Each is asked in turn; the first to accept takes it. '
                '${_offersLeft == 1 ? '1 offer' : '$_offersLeft offers'} left this turn.',
                style: _note,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < g.playerCount; i++)
                    if (i != me) _playerChoice(i),
                  _everyoneChoice(),
                ],
              ),
              if (_wants(hand) case final wants when wants.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Ask for what you need:', style: _note),
                    for (final (name, cost) in wants)
                      ActionChip(
                        key: Key('want-$name'),
                        visualDensity: VisualDensity.compact,
                        backgroundColor: Look.bronze.withValues(alpha: 0.1),
                        side: BorderSide(color: Look.bronze.withValues(alpha: 0.5)),
                        avatar: const Icon(Icons.auto_fix_high_rounded, size: 16, color: Look.bronze),
                        label: Text('$name (missing ${hand.shortfall(cost)})'),
                        onPressed: () {
                          final (give, want) = _fill(hand, cost);
                          setState(() {
                            offer = give;
                            ask = want;
                          });
                        },
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              const Text('You give', style: _note),
              BagPicker(value: offer, max: hand, onChanged: (b) => setState(() => offer = b)),
              const SizedBox(height: 8),
              const Text('You get', style: _note),
              BagPicker(value: ask, onChanged: (b) => setState(() => ask = b)),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: (offer.isEmpty && ask.isEmpty) || to.isEmpty || _offersLeft <= 0
                      ? null
                      : () {
                          final order = _order;
                          final a = OfferTrade(me, order.first, offer, ask, also: order.skip(1).toList());
                          if (widget.t.act(a) == null) Navigator.pop(context);
                        },
                  child: Text(switch (to.length) {
                    _ when _offersLeft <= 0 => 'No offers left this turn',
                    0 => 'Pick a player',
                    1 => 'Offer to ${g.players[to.single].name}',
                    _ when to.length == g.playerCount - 1 => 'Offer to everyone',
                    _ => 'Offer to ${to.length} players',
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int get _offersLeft => Rules.offersPerTurn - g.offersMade;

  /// What the player is 1 to 3 cards short of, smallest gap first, to ask the table for.
  List<(String, Bag)> _wants(Bag hand) {
    final me = widget.me;
    final all = [
      if (g.passageSpots(me).isNotEmpty && g.passageCount(me) < Rules.maxPassages)
        ('Passage', Rules.cost(BuildKind.passage)),
      if (g.innSpots(me).isNotEmpty && g.inns(me) < Rules.maxInns) ('Inn', Rules.cost(BuildKind.inn)),
      if (g.guildhalls(me) < Rules.maxGuildhalls && g.buildings.values.any((b) => b.owner == me && !b.guildhall))
        ('Guildhall', Rules.cost(BuildKind.guildhall)),
      if (g.deck.isNotEmpty) ('Lore card', Rules.cardCost),
    ];
    return [
      for (final w in all)
        if (hand.shortfall(w.$2).total case final n when n >= 1 && n <= 3) w,
    ]..sort((a, b) => hand.shortfall(a.$2).total.compareTo(hand.shortfall(b.$2).total));
  }

  /// An offer for [cost]'s missing cards: as many spare cards (beyond [cost]) in return,
  /// taken from what the hand holds most of.
  (Bag, Bag) _fill(Bag hand, Bag cost) {
    final ask = hand.shortfall(cost);
    final spare = Bag({
      for (final r in Resource.values)
        if (hand[r] > cost[r]) r: hand[r] - cost[r],
    });
    final give = Bag();
    for (var i = 0; i < ask.total && spare.total > 0; i++) {
      final r = Resource.values.reduce((a, b) => spare[b] > spare[a] ? b : a);
      spare[r] = spare[r] - 1;
      give[r] = give[r] + 1;
    }
    return (give, ask);
  }

  Widget _row(String label, List<Widget> cards) => Row(
    children: [
      SizedBox(width: 40, child: Text(label, style: _note)),
      Expanded(child: Wrap(spacing: 6, runSpacing: 6, children: cards)),
    ],
  );

  /// The chosen players in seat order after [widget.me]: who is asked first.
  List<int> get _order => [
    for (var k = 1; k < g.playerCount; k++)
      if (to.contains((widget.me + k) % g.playerCount)) (widget.me + k) % g.playerCount,
  ];

  Widget _everyoneChoice() {
    final all = to.length == g.playerCount - 1;
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: () => setState(() {
        to.clear();
        if (!all) {
          for (var i = 0; i < g.playerCount; i++) {
            if (i != widget.me) to.add(i);
          }
        }
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
        decoration: BoxDecoration(
          color: all ? Look.bronze.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: all ? Look.bronze : Colors.white12),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.groups, size: 20, color: Look.bronze),
            SizedBox(width: 6),
            Text('Everyone'),
          ],
        ),
      ),
    );
  }

  Widget _playerChoice(int i) {
    final chosen = to.contains(i);
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: () => setState(() => chosen ? to.remove(i) : to.add(i)),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
        decoration: BoxDecoration(
          color: chosen ? Look.bronze.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: chosen ? Look.bronze : Colors.white12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Sigil(i, g.players[i].name, size: 28),
            const SizedBox(width: 8),
            Text(g.players[i].name),
            const SizedBox(width: 6),
            Text('${g.players[i].hand.total} cards', style: _note),
          ],
        ),
      ),
    );
  }
}

/// One resource to choose in the market: its picture, its name and (for giving) the rate.
class _ResourceCard extends StatelessWidget {
  const _ResourceCard(this.r, {required this.selected, required this.enabled, required this.onTap, this.badge});
  final Resource r;
  final bool selected, enabled;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: enabled ? onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 70,
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: selected ? Look.bronze.withValues(alpha: 0.16) : Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? Look.bronze : Colors.white12, width: selected ? 1.6 : 1),
            boxShadow: [if (selected) BoxShadow(color: Look.bronze.withValues(alpha: 0.3), blurRadius: 12)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ResourceIcon(r, size: 32),
              const SizedBox(height: 2),
              Text(r.label, style: const TextStyle(fontSize: 11, color: Colors.white70)),
              if (badge != null)
                Text(
                  badge!,
                  style: const TextStyle(fontFamily: 'Cinzel', fontSize: 12, color: Look.bronze),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- The chronicle -------------------------------------------------------------------------

Widget _stat(IconData icon, int n, [String? tooltip]) {
  final w = Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: Colors.white54),
      const SizedBox(width: 3),
      Text(
        '$n',
        style: const TextStyle(fontSize: 13, color: Colors.white, fontWeight: FontWeight.w600),
      ),
    ],
  );
  return tooltip == null
      ? Padding(padding: const EdgeInsets.only(left: 8), child: w)
      : Tooltip(message: tooltip, child: w);
}

// ---- Overlays --------------------------------------------------------------------------------

class _PassCurtain extends StatelessWidget {
  const _PassCurtain(this.t);
  final TableCubit t;

  @override
  Widget build(BuildContext context) {
    final g = t.game;
    final p = g.actor;
    final name = g.players[p].name;
    final why = switch (g.phase) {
      Phase.setup => 'Time to place your Inn.',
      _ when g.offer?.to == p && g.offer!.counters > 0 =>
        '${g.players[g.offer!.from].name} sends back a counter-offer.',
      _ when g.offer?.to == p => '${g.players[g.offer!.from].name} offers you a trade.',
      _ when g.offer?.from == p => 'Your offer has been answered.',
      _ => 'It is your turn.',
    };
    // Fully opaque: the hand on the panel behind must not show through.
    return Positioned.fill(
      child: DecoratedBox(
        decoration: const BoxDecoration(color: Look.deepSea),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(opacity: 0.35, child: IslandPicture()),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(radius: 0.9, colors: [Color(0x9904070A), Color(0xF204070A)]),
              ),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Sigil(p, name, size: 84),
                    const SizedBox(height: 22),
                    const Text('PASS THE DEVICE TO', style: Look.label),
                    const SizedBox(height: 6),
                    Text(
                      name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Cinzel',
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                        color: Look.parchment,
                        shadows: [Shadow(color: Colors.black, blurRadius: 12)],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(why, style: const TextStyle(color: Colors.white70, fontSize: 16)),
                    const SizedBox(height: 28),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Color.lerp(Look.player(p), Colors.black, 0.35),
                        side: const BorderSide(color: Look.bronze),
                        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 18),
                      ),
                      onPressed: t.takeDevice,
                      child: Text(
                        'I am $name',
                        style: const TextStyle(fontFamily: 'Cinzel', fontSize: 18, color: Look.parchment),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GameOver extends StatefulWidget {
  const _GameOver(this.t);
  final TableCubit t;

  @override
  State<_GameOver> createState() => _GameOverState();
}

class _GameOverState extends State<_GameOver> {
  static const _ranks = ['I', 'II', 'III', 'IV', 'V', 'VI'];

  /// The panel is folded away so the final island can be looked at.
  bool _peek = false;

  TableCubit get t => widget.t;

  @override
  Widget build(BuildContext context) {
    final g = t.game;
    final w = g.winner!;
    // the winner first (on a tie they got there first), then by points
    final order = [for (var i = 0; i < g.playerCount; i++) i]
      ..sort(
        (a, b) => a == w
            ? -1
            : b == w
            ? 1
            : g.points(b).compareTo(g.points(a)),
      );
    if (_peek) {
      return Positioned(
        right: 16,
        bottom: 16,
        child: ForgeButton(
          icon: Icons.emoji_events_rounded,
          label: 'Show the results',
          onTap: () => setState(() => _peek = false),
        ),
      );
    }
    final won = t.me == w;
    return Positioned.fill(
      child: Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            radius: 1.1,
            colors: [
              Color.lerp(Colors.black, Look.player(w), 0.16)!.withValues(alpha: 0.72),
              Colors.black.withValues(alpha: 0.88),
            ],
          ),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutBack,
            builder: (context, k, child) => Opacity(
              opacity: k.clamp(0, 1),
              child: Transform.scale(scale: 0.9 + 0.1 * k, child: child),
            ),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 500),
              padding: const EdgeInsets.fromLTRB(26, 28, 26, 22),
              decoration: Look.card(radius: 22, glow: 0.16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(
                        Icons.emoji_events_rounded,
                        size: 120,
                        color: const Color(0xFFF2C14E).withValues(alpha: 0.14),
                      ),
                      Sigil(w, g.players[w].name, size: 80),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(won ? 'YOU HAVE WON THE ISLAND' : 'THE ISLAND IS WON', style: Look.label),
                  const SizedBox(height: 4),
                  Text(
                    g.players[w].name,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Cinzel',
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                      color: Look.parchment,
                      shadows: [Shadow(color: Look.player(w).withValues(alpha: 0.7), blurRadius: 22)],
                    ),
                  ),
                  Text('with ${g.points(w)} points in round ${g.round}', style: const TextStyle(color: Colors.white54)),
                  const SizedBox(height: 18),
                  const Divider(color: Look.bronzeDark, height: 1),
                  const SizedBox(height: 10),
                  for (final (i, p) in order.indexed) _row(g, i, p),
                  const SizedBox(height: 22),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      ForgeButton(
                        metal: Metal.iron,
                        icon: Icons.home_rounded,
                        label: 'Home',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      ForgeButton(
                        metal: Metal.iron,
                        icon: Icons.landscape_rounded,
                        label: 'See the island',
                        onTap: () => setState(() => _peek = true),
                      ),
                      if (t.online == null)
                        ForgeButton(
                          key: const Key('playAgain'),
                          icon: Icons.replay_rounded,
                          label: 'Play again',
                          onTap: () => Navigator.of(context).pushReplacement(
                            MaterialPageRoute<void>(
                              builder: (_) => TableScreen(
                                config: GameConfig(
                                  seed: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
                                  names: g.config.names,
                                ),
                                seats: t.seats,
                                levels: t.levels,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// One player's place and where their points came from.
  Widget _row(Game g, int rank, int p) {
    final relics = g.players[p].has(DevCard.relic);
    final held = [
      for (final a in Award.values)
        if (g.awards[a] == p) a.label,
    ];
    final inns = g.inns(p), halls = g.guildhalls(p);
    final parts = [
      if (inns > 0) '$inns Inn${inns == 1 ? '' : 's'}',
      if (halls > 0) '$halls Guildhall${halls == 1 ? '' : 's'} (${halls * Rules.guildhallPoints})',
      for (final a in held) '$a (${Rules.awardPoints})',
      if (relics > 0) '$relics Ancient Relic${relics == 1 ? '' : 's'}',
    ];
    final first = rank == 0;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
      decoration: BoxDecoration(
        color: first ? const Color(0xFFF2C14E).withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: first ? const Color(0xFFF2C14E).withValues(alpha: 0.5) : Colors.white10),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              _ranks[rank],
              style: TextStyle(
                fontFamily: 'Cinzel',
                fontWeight: FontWeight.w700,
                color: first ? const Color(0xFFF2C14E) : Colors.white38,
              ),
            ),
          ),
          Sigil(p, g.players[p].name, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  g.players[p].name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, color: Look.parchment),
                ),
                Text(
                  parts.isEmpty ? 'No buildings left' : parts.join(' · '),
                  style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '${g.points(p)}',
            style: TextStyle(
              fontFamily: 'Cinzel',
              fontWeight: FontWeight.w800,
              fontSize: 22,
              color: first ? const Color(0xFFF2C14E) : Look.parchment,
            ),
          ),
        ],
      ),
    );
  }
}

/// Rebuilds every half second with [read]'s value: a countdown.
class _Ticking extends StatefulWidget {
  const _Ticking(this.read, this.build);
  final int? Function() read;
  final Widget Function(int? value) build;

  @override
  State<_Ticking> createState() => _TickingState();
}

class _TickingState extends State<_Ticking> {
  late final Timer _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.build(widget.read());
}

/// The cards still in flight to each seat: the hand and the seat's card count them only
/// once they land, so a count never jumps up before its card arrives.
class _Incoming extends InheritedWidget {
  const _Incoming(this.bySeat, {required super.child});
  final Map<int, Bag> bySeat;

  static Bag of(BuildContext context, int seat) =>
      context.dependOnInheritedWidgetOfExactType<_Incoming>()?.bySeat[seat] ?? Bag();

  @override
  bool updateShouldNotify(_Incoming old) {
    if (old.bySeat.length != bySeat.length) return true;
    for (final MapEntry(key: p, value: b) in bySeat.entries) {
      final o = old.bySeat[p];
      if (o == null) return true;
      for (final r in Resource.values) {
        if (o[r] != b[r]) return true;
      }
    }
    return false;
  }
}
