/// The 3D board in a match: the board page (tools/art/board3d) embedded and driven by the game.
///
/// It takes the same inputs as [IslesBoard]. The game stays the only source of truth: on every
/// change it sends the board the whole visible state ([board3dState]), what may be clicked
/// ([board3dTargets]) and the animations to play ([board3dEvents]); the board answers clicks with
/// the game's own coordinates, which go through the same callbacks as the 2D board's taps.
///
/// The 2D board ([fallback]) shows while the island loads, and takes over for good when the 3D
/// board can't run here: no WebGL 2, a model that fails to load, a frame rate too low even at the
/// lowest quality, or a page that never answers.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../isles/isles.dart';
import 'board.dart' show BoardTargets;
import 'board3d/frame.dart';
import 'board3d_messages.dart';
import 'board_fx.dart';

/// Whether this build can show the 3D board at all (the web app, for now).
const board3dSupported = BoardFrame.supported;

/// What the rest of the table needs from the 3D board: whether it is showing, and where each tile
/// is on screen (for the cards that fly from a tile to a seat).
class Board3DView {
  /// The 3D board is drawn and playable (not loading, not fallen back to 2D).
  final active = ValueNotifier<bool>(false);
  final Map<Hex, Offset> _tiles = {};

  /// [h]'s centre in the board widget's own coordinates, as the board last reported it.
  Offset? tile(Hex h) => _tiles[h];
}

class Board3D extends StatefulWidget {
  const Board3D({
    super.key,
    required this.game,
    required this.version,
    required this.fallback,
    this.targets = BoardTargets.none,
    this.player = 0,
    this.onCorner,
    this.onSide,
    this.onTile,
    this.view,
    this.interactive = true,
    this.sound = true,
    this.onFallback,
  });

  final Game game;

  /// Changes whenever [game] does, so the board is sent the new state.
  final int version;
  final BoardTargets targets;

  /// Whose colour the targets are marked in.
  final int player;
  final ValueChanged<Vertex>? onCorner;
  final ValueChanged<Edge>? onSide;
  final ValueChanged<Hex>? onTile;

  /// The 2D board, shown while the island loads and whenever the 3D board can't run.
  final Widget fallback;
  final Board3DView? view;

  /// False while something covers the board that its clicks must not reach (a curtain, a lesson).
  final bool interactive;

  /// The board's own sounds: the sea, the wind, thunder.
  final bool sound;

  /// Told once when the 3D board gives way to the 2D board, with the reason.
  final ValueChanged<String>? onFallback;

  @override
  State<Board3D> createState() => _Board3DState();
}

class _Board3DState extends State<Board3D> {
  late final BoardFrame _frame = BoardFrame(_onMessage);
  late BoardSnapshot _snap;
  int _seed = 0;
  bool _hello = false, _ready = false, _failed = false;
  Timer? _helloTimer;

  @override
  void initState() {
    super.initState();
    _snap = BoardSnapshot.of(widget.game);
    _seed = widget.game.config.seed;
    // a page that never answers (not in this build, or blocked): the 2D board stays
    _helloTimer = Timer(const Duration(seconds: 20), () {
      if (!_hello) _fail('the 3D board did not load');
    });
  }

  @override
  void dispose() {
    _helloTimer?.cancel();
    widget.view?.active.value = false;
    _frame.dispose();
    super.dispose();
  }

  Map<String, Object?> get _settings => {
    'quality': 'auto',
    'sound': widget.sound,
    'motion': !(MediaQuery.maybeDisableAnimationsOf(context) ?? false),
  };

  void _sendAll() {
    final g = widget.game;
    _frame.send('init', {
      ...board3dInit(g),
      'state': board3dState(g),
      'targets': board3dTargets(widget.targets, widget.player),
      'settings': _settings,
    });
    _snap = BoardSnapshot.of(g);
  }

  @override
  void didUpdateWidget(Board3D old) {
    super.didUpdateWidget(old);
    if (!_hello || _failed) return;
    final g = widget.game;
    // a new match (a rematch, another room): a new island. The same match rebuilt from its
    // actions (an online resync) only needs the new state.
    if (g.config.seed != _seed) {
      _seed = g.config.seed;
      _sendAll();
      return;
    }
    if (widget.version != old.version) {
      _frame.send('state', board3dState(g));
      final events = board3dEvents(_snap, g);
      if (events.isNotEmpty) _frame.send('events', events);
      _snap = BoardSnapshot.of(g);
    }
    if (widget.targets != old.targets || widget.player != old.player || widget.version != old.version) {
      _frame.send('targets', board3dTargets(widget.targets, widget.player));
    }
    if (widget.sound != old.sound) _frame.send('settings', _settings);
  }

  void _onMessage(String type, Object? data) {
    if (!mounted || _failed) return;
    switch (type) {
      case 'hello':
        _hello = true;
        _helloTimer?.cancel();
        _sendAll();
      case 'ready':
        if (!_ready) setState(() => _ready = true);
        _frame.setVisible(true);
        widget.view?.active.value = true;
      case 'corner':
        if (data is List) widget.onCorner?.call(Vertex.fromJson(data));
      case 'side':
        if (data is List) widget.onSide?.call(Edge.fromJson(data));
      case 'tile':
        if (data is List) widget.onTile?.call(Hex.fromJson(data));
      case 'view':
        final tiles = (data as Map?)?['tiles'];
        if (tiles is List) {
          final v = widget.view;
          if (v == null) return;
          v._tiles.clear();
          for (final t in tiles.cast<Map<String, dynamic>>()) {
            v._tiles[Hex.fromJson(t['hex'] as List)] = Offset((t['x'] as num).toDouble(), (t['y'] as num).toDouble());
          }
        }
      case 'slow':
        _fail('the 3D board runs too slowly on this device');
      case 'error':
        final reason = (data as Map?)?['reason'];
        _fail(reason == 'webgl2' ? 'this browser has no WebGL 2' : 'the 3D board could not load ($reason)');
      default: // progress, hover: not used yet
    }
  }

  void _fail(String reason) {
    if (_failed || !mounted) return;
    widget.view?.active.value = false;
    setState(() => _failed = true);
    widget.onFallback?.call(reason);
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.fallback;
    // a dialog, sheet or menu over the table: the iframe must not take its clicks
    final covered = !(ModalRoute.isCurrentOf(context) ?? true);
    _frame.setInteractive(widget.interactive && !covered);
    return Stack(
      fit: StackFit.expand,
      children: [
        _frame.view(),
        if (!_ready) widget.fallback,
      ],
    );
  }
}
