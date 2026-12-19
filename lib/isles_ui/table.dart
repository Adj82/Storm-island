/// The table for one match on one device: the rules engine, which seats are bots,
/// and whose eyes are on the screen (pass & play hides hands between players).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../core/prefs.dart';
import '../isles/isles.dart';
import '../online/room.dart';
import '../online/room_session.dart';
import 'quick_chat.dart';
import 'tutorial.dart';

/// Who plays a seat: a person on this device, a bot, or (online) a person on another device.
enum Seat { human, bot, remote }

/// What a tap on the board does.
enum Tool {
  none,
  passage,
  inn,
  guildhall,
  expedition,
  ward,

  /// Earthshaker: tap the Volcano's new crater.
  crater,

  /// Tide Turner: tap the tile to turn Rich.
  tide,

  /// Rise from Ash: tap the corner for the free Inn.
  rise,

  /// Secret Passage: tap the side.
  secret,

  /// Hidden Cove: tap the coast side (its resource is [TableCubit.coveKind]).
  cove,
}

class TableState {
  const TableState({required this.version, this.tool = Tool.none, this.message});

  /// Goes up with every change, so screens know to redraw.
  final int version;
  final Tool tool;

  /// Why the last move was refused, shown once.
  final String? message;
}

/// A saved match: everything needed to rebuild it exactly.
class SavedTable {
  const SavedTable(this.config, this.seats, this.actions, {this.levels = const []});

  static SavedTable? tryParse(String text) {
    if (text.isEmpty) return null;
    try {
      final j = jsonDecode(text) as Map<String, dynamic>;
      if (j['v'] != 1) return null;
      final saved = SavedTable(
        GameConfig.fromJson((j['config'] as Map).cast<String, dynamic>()),
        [for (final s in j['seats'] as List<dynamic>) Seat.values.byName(s as String)],
        [for (final a in j['actions'] as List<dynamic>) Action.fromJson((a as Map).cast<String, dynamic>())],
        levels: [for (final l in j['levels'] as List<dynamic>? ?? const []) BotLevel.values.byName(l as String)],
      );
      Game.replay(saved.config, saved.actions); // still valid under today's rules?
      return saved;
    } on Object {
      return null;
    }
  }

  final GameConfig config;
  final List<Seat> seats;
  final List<Action> actions;

  /// How well each bot seat plays (Normal where missing).
  final List<BotLevel> levels;

  BotLevel levelOf(int seat) => seat < levels.length ? levels[seat] : BotLevel.normal;

  String encode() => jsonEncode({
    'v': 1,
    'config': config.toJson(),
    'seats': [for (final s in seats) s.name],
    if (levels.isNotEmpty) 'levels': [for (final l in levels) l.name],
    'actions': [for (final a in actions) a.toJson()],
  });
}

class TableCubit extends Cubit<TableState> {
  TableCubit({
    required GameConfig config,
    required List<Seat> seats,
    List<Action> actions = const [],
    this.levels = const [],
    this.botDelay = const Duration(milliseconds: 700),
    this.onSave,
    this.tutor,
    int autoplay = 0,
  }) : _local = Game.replay(config, actions),
       _seats = seats,
       online = null,
       super(const TableState(version: 0)) {
    // For testing: let bots play every seat for a while first.
    for (var i = 0; i < autoplay && !game.isOver; i++) {
      game.apply((_helpers[game.actor] ??= Bot(game.actor)).decide(game));
    }
    if (humans.length == 1) viewer = humans.single;
    _afterChange();
  }

  /// An online match: the room's session keeps the game in step with the other devices,
  /// and moves go to the room instead of straight to the engine.
  TableCubit.online(RoomSession this.online)
    : _local = null,
      _seats = const [],
      levels = const [],
      botDelay = Duration.zero,
      onSave = null,
      tutor = null,
      super(const TableState(version: 0)) {
    viewer = online!.mySeat;
    _seenVersion = online!.version;
    online!.addListener(_onRoom);
    // Redraw the moment the turn timer runs out, so the moves lock at once.
    _clock = Timer.periodic(const Duration(milliseconds: 500), (_) {
      final out = timedOut;
      if (out != _wasTimedOut) {
        _wasTimedOut = out;
        _emit();
      }
    });
  }

  Timer? _clock;
  bool _wasTimedOut = false;

  /// Online: the player to move ran out of time, and a bot is finishing their turn.
  bool get timedOut {
    final o = online;
    final r = o?.room;
    if (o == null || r == null || r.status != RoomStatus.playing || game.isOver) return false;
    return o.secondsLeft() == 0;
  }

  final RoomSession? online;
  final Game? _local;
  final List<Seat> _seats;
  int _seenVersion = 0;
  bool _sending = false;

  Game get game => online?.game ?? _local!;

  List<Seat> get seats {
    final o = online;
    if (o == null) return _seats;
    final room = o.room!;
    return [
      for (var i = 0; i < room.seats.length; i++)
        room.seats[i].bot
            ? Seat.bot
            : i == o.mySeat
            ? Seat.human
            : Seat.remote,
    ];
  }

  /// Online: the person in [p] has not been seen for a while, so a bot plays for them.
  bool isAway(int p) {
    final o = online;
    return o != null && o.room!.isAway(p, o.service.now());
  }

  Duration botDelay;

  /// The tutorial's guide, if this is the tutorial. The table waits while it explains.
  final Tutor? tutor;

  /// The guide is explaining something: bots wait and the board is covered.
  bool get teaching => tutor?.holding ?? false;

  /// The person has read the lesson on screen: play goes on.
  void lessonDone({bool skipAll = false}) {
    if (skipAll) {
      tutor?.skipAll();
    } else {
      tutor?.done();
    }
    _afterChange();
  }

  /// How well each bot seat plays, by seat (Normal where missing). Online bots play Normal.
  final List<BotLevel> levels;

  BotLevel levelOf(int seat) => seat < levels.length ? levels[seat] : BotLevel.normal;

  /// Called with the match as JSON after every move (and with '' once it is over).
  final void Function(String json)? onSave;

  late final Map<int, Bot> _bots = {
    for (var i = 0; i < seats.length; i++)
      if (seats[i] == Seat.bot) i: Bot(i, level: levelOf(i)),
  };
  final Map<int, Bot> _helpers = {};
  Timer? _botTimer;

  List<int> get humans => [
    for (var i = 0; i < seats.length; i++)
      if (seats[i] == Seat.human) i,
  ];
  bool isBot(int p) => seats[p] == Seat.bot;

  /// More than one person shares the device, so hands are hidden between them.
  bool get shared => humans.length > 1;

  /// The human currently holding the device.
  int? viewer;

  /// The device must be handed to the human whose move it is before they can see anything private.
  bool get mustPass => shared && !game.isOver && !isBot(game.actor) && viewer != game.actor;

  /// Whose hand and buttons the screen shows: the human to act, once they hold the device.
  /// In a solo game it is always that one human; at the end everyone's hand is open.
  int? get me {
    if (!shared) return viewer;
    if (mustPass) return null;
    return isBot(game.actor) ? null : game.actor;
  }

  /// True when [me] may act now.
  bool get myMove => me != null && me == game.actor && !game.isOver && !timedOut;

  void takeDevice() {
    viewer = game.actor;
    _armDiscard();
    _emit();
  }

  /// How long a person has to pick their discards after a 7; then they are picked at random.
  static const discardTime = Duration(seconds: 30);

  Timer? _discardTimer;
  int? _discardWho;
  DateTime? _discardDue;

  /// Seconds left to discard, or null when the player on the device has nothing to discard.
  int? get discardSecondsLeft {
    if (game.discarding.isEmpty || me != game.discarding.first) return null;
    if (online != null) return secondsLeft;
    final due = _discardDue;
    if (due == null) return null;
    return (due.difference(DateTime.now()).inMilliseconds / 1000).ceil().clamp(0, 999);
  }

  /// Local play: starts the discard clock once the person who must discard has the device.
  void _armDiscard() {
    if (online != null) return;
    final who = game.discarding.firstOrNull;
    if (game.isOver || who == null || isBot(who) || mustPass) {
      if (who == null) {
        _discardTimer?.cancel();
        _discardDue = null;
      }
      return;
    }
    if (_discardDue != null) return; // already running for them
    _discardDue = DateTime.now().add(discardTime);
    _discardTimer = Timer(discardTime, () {
      if (isClosed || game.discarding.firstOrNull != who) return;
      game.apply(Bot.randomDiscard(game, who));
      _discardDue = null;
      _afterChange();
    });
  }

  /// The resource of the Hidden Cove being founded (see [Tool.cove]).
  Resource coveKind = Resource.wheat;

  void setTool(Tool t) => emit(TableState(version: state.version, tool: state.tool == t ? Tool.none : t));

  /// Plays [a] for the human on the device; returns why it was refused, if it was.
  String? act(Action a) {
    final error = game.validate(a);
    if (error != null) {
      emit(TableState(version: state.version + 1, tool: state.tool, message: error));
      return error;
    }
    if (online != null) {
      _send(a);
      return null;
    }
    game.apply(a);
    _afterChange();
    return null;
  }

  /// Online: the move goes to the room; the board updates when the room does.
  Future<void> _send(Action a) async {
    if (_sending) return;
    _sending = true;
    final error = await online!.play(a);
    _sending = false;
    if (isClosed) return;
    if (error != null) {
      emit(TableState(version: state.version + 1, tool: state.tool, message: error));
    } else if (a is BuildPassage || a is BuildInn || a is BuildGuildhall || a is Expedition) {
      // Keep the chosen tool after a build, so several can be placed in a row.
      emit(TableState(version: state.version + 1, tool: state.tool));
    } else if (a is! Roll && a is! EndTurn) {
      emit(TableState(version: state.version + 1));
    }
  }

  /// Online: what [seat] said last that is still on show, if anything.
  String? saying(int seat) {
    final o = online;
    final r = o?.room;
    if (o == null || r == null || seat >= r.seats.length || r.seats[seat].bot) return null;
    final said = QuickChat.parse(r.say[r.seats[seat].uid]);
    if (said == null) return null;
    final age = o.service.now() - said.$2;
    return age >= -2000 && age < QuickChat.shownFor.inMilliseconds ? said.$1 : null;
  }

  int _lastSaid = 0;

  /// Online: says a quick-chat line or emote to the table (at most one every 2 seconds).
  void say(String id) {
    final o = online;
    if (o == null) return;
    final t = DateTime.now().millisecondsSinceEpoch;
    if (t - _lastSaid < 2000) return;
    _lastSaid = t;
    o.service.say(o.code, id).catchError((Object e) {
      if (!isClosed) emit(TableState(version: state.version + 1, message: 'Could not send: $e'));
    });
  }

  /// Seconds left for the player to move (online only).
  int get secondsLeft => online?.secondsLeft() ?? 0;

  void _onRoom() {
    final o = online!;
    if (isClosed) return;
    // A new move, or anything else in the room (someone away, the timer): redraw.
    final moved = o.version != _seenVersion;
    _seenVersion = o.version;
    if (moved && state.tool != Tool.none && !myMove) {
      emit(TableState(version: state.version + 1));
    } else {
      _emit();
    }
  }

  void _afterChange() {
    onSave?.call(game.isOver ? '' : SavedTable(game.config, seats, game.history, levels: levels).encode());
    // a new person to discard gets a fresh clock
    if (_discardWho != game.discarding.firstOrNull) {
      _discardWho = game.discarding.firstOrNull;
      _discardTimer?.cancel();
      _discardDue = null;
    }
    _armDiscard();
    _botTimer?.cancel();
    tutor?.update(game, viewer ?? 0, () {
      if (!isClosed) _afterChange();
    });
    if (!teaching && !game.isOver && isBot(game.actor)) {
      _botTimer = Timer(pauseAfter(game.history.lastOrNull), _botMove);
    }
    _emit();
  }

  /// How long a bot waits after [last] before its next move, so people can follow the play:
  /// longest after a roll (the dice tumble, then the harvest flies to each player).
  Duration pauseAfter(Action? last) {
    final pause =
        botDelay *
        switch (Prefs.botSpeed.value) {
          'relaxed' => 1.5,
          'quick' => 0.45,
          _ => 1.0,
        } *
        switch (last) {
          Roll() => 4.2,
          PlaceTotem() || PlayCard() || BuyCard() => 2.6,
          BuildPassage() || BuildInn() || BuildGuildhall() || Expedition() || BankTrade() => 2.2,
          EndTurn() || PlacePassage() => 1.8,
          _ => 1.5,
        };
    // a disaster plays out over the island first (whatever the bots' speed)
    final struck = botDelay > Duration.zero ? game.justStruck : null;
    final disaster = struck == null ? Duration.zero : disasterPause(struck.kind);
    return pause > disaster ? pause : disaster;
  }

  void _botMove() {
    if (isClosed || game.isOver || !isBot(game.actor) || teaching) return;
    final bot = _bots[game.actor] ??= Bot(game.actor, level: levelOf(game.actor));
    // A bot move the rules refuse must never freeze the table: fall back to the least it can do.
    var a = bot.decide(game);
    if (game.validate(a) != null) a = bot.finish(game);
    if (game.validate(a) != null) return;
    game.apply(a);
    _afterChange();
  }

  void _emit() {
    if (!isClosed) emit(TableState(version: state.version + 1));
  }

  @override
  Future<void> close() {
    online?.removeListener(_onRoom);
    _botTimer?.cancel();
    _discardTimer?.cancel();
    _clock?.cancel();
    tutor?.dispose();
    return super.close();
  }
}
