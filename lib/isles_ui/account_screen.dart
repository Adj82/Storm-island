/// The account screen: sign in with Google, pick a username, see your record, and find,
/// add and invite friends.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../account/account.dart';
import '../account/accounts.dart';
import '../account/firestore_account_store.dart';
import '../core/legal.dart';
import '../core/prefs.dart';
import 'crest.dart';
import 'fx.dart';
import 'legal.dart';
import 'look.dart';
import 'online_play.dart';

/// A player's picture: their Google photo where there is one, else their initial on bronze.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.photo = '', this.emblem = '', this.size = 40, this.online});
  final String name;
  final String photo;

  /// One of [emblemIds], drawn instead of the photo; empty for the photo.
  final String emblem;
  final double size;

  /// Draws a presence dot when not null.
  final bool? online;

  @override
  Widget build(BuildContext context) {
    final initial = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [Color(0xFF6B5130), Color(0xFF2A1F12)]),
      ),
      child: Text(
        name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
        style: TextStyle(
          fontFamily: 'Cinzel',
          fontWeight: FontWeight.w800,
          fontSize: size * 0.45,
          color: Look.parchment,
        ),
      ),
    );
    final face = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Look.bronze.withValues(alpha: 0.8), width: size > 50 ? 2.5 : 1.5),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: ClipOval(
        child: emblem.isNotEmpty
            ? _Emblem(emblem, size)
            : photo.isEmpty
            ? initial
            : Image.network(photo, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => initial),
      ),
    );
    if (online == null) return face;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        face,
        Positioned(
          right: -1,
          bottom: -1,
          child: Container(
            width: size * 0.3,
            height: size * 0.3,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: online! ? const Color(0xFF7BC67B) : const Color(0xFF5B544B),
              border: Border.all(color: const Color(0xFF120E0B), width: 2),
            ),
          ),
        ),
      ],
    );
  }
}

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, this.accounts, this.addUsername, this.gate = false});

  /// For tests: accounts on an in-memory store instead of Firebase.
  final Accounts? accounts;

  /// From an add-me link (`?add=username`): offer to add this player.
  final String? addUsername;

  /// Shown in front of the game until the player signs in: no back button, no guest play.
  final bool gate;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  Accounts? accounts;
  String? problem;
  bool busy = false;

  /// The Terms and Privacy Policy box on the sign-in screen (ticked if this device agreed to
  /// the current version before).
  bool agreed = Prefs.termsAccepted.value == legalVersion;
  _Tab tab = _Tab.friends;
  bool _linkDone = false;

  final search = TextEditingController();
  Timer? _searchWait;
  List<Profile> found = const [];
  bool searching = false;

  // The first-time form.
  final nameField = TextEditingController();
  final usernameField = TextEditingController();
  String? formProblem;

  @override
  void initState() {
    super.initState();
    final given = widget.accounts ?? Accounts.current.value;
    if (given != null) {
      _attach(given);
    } else {
      unawaited(_boot());
    }
  }

  Future<void> _boot() async {
    if (problem != null) setState(() => problem = null);
    final why = await bootAccounts();
    if (!mounted) return;
    if (why != null) {
      setState(() => problem = why);
    } else {
      _attach(Accounts.current.value!);
    }
  }

  void _attach(Accounts a) {
    setState(() => accounts = a);
    a.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    final a = accounts!;
    if (a.needsProfile && nameField.text.isEmpty) {
      nameField.text = cleanName(a.user?.name ?? Prefs.name.value);
      usernameField.text = a.suggestedUsername();
    }
    setState(() {});
  }

  @override
  void dispose() {
    accounts?.removeListener(_changed);
    _searchWait?.cancel();
    search.dispose();
    nameField.dispose();
    usernameField.dispose();
    super.dispose();
  }

  void _say(String text) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(Future<Object?> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final said = await action();
      if (said is String && mounted) _say(said);
    } on AccountError catch (e) {
      if (mounted) _say(e.message);
    } on Object catch (e) {
      if (mounted) _say('Something went wrong: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _searchChanged(String text) {
    _searchWait?.cancel();
    _searchWait = Timer(const Duration(milliseconds: 350), () async {
      final a = accounts;
      if (a == null) return;
      setState(() => searching = true);
      try {
        final r = await a.search(text);
        if (mounted && search.text == text) setState(() => found = r);
      } on Object catch (e) {
        if (mounted) _say(e is AccountError ? e.message : 'Search failed: $e');
      } finally {
        if (mounted) setState(() => searching = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final a = accounts;
    final Widget body;
    if (problem != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _message(Icons.cloud_off_rounded, 'Could not reach the game server', problem!),
          const SizedBox(height: 16),
          Center(
            child: FilledButton.icon(
              onPressed: _boot,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ),
        ],
      );
    } else if (a == null || !a.authKnown) {
      body = const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (!a.signedIn) {
      body = _signedOut(a);
    } else if (a.problem != null && a.profile == null) {
      body = Column(
        key: const Key('accountProblem'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _message(Icons.cloud_off_rounded, 'Your account did not load', a.problem!),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            children: [
              FilledButton.icon(
                onPressed: a.retry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try again'),
              ),
              TextButton.icon(
                onPressed: busy ? null : () => _run(a.signOut),
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Sign out'),
              ),
            ],
          ),
        ],
      );
    } else if (!a.profileLoaded) {
      body = const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (a.needsProfile) {
      body = _firstTime(a);
    } else {
      body = _signedIn(a);
    }
    return Scaffold(
      backgroundColor: Look.deepSea,
      body: Stack(
        children: [
          const Positioned.fill(child: StormBackdrop()),
          const Positioned.fill(child: ColoredBox(color: Color(0x8804070A))),
          SafeArea(
            child: Stack(
              children: [
                Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 56, 18, 28),
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: body),
                  ),
                ),
                if (!widget.gate)
                  Align(
                    alignment: Alignment.topLeft,
                    child: IconButton(
                      tooltip: 'Back',
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _message(IconData icon, String title, String text) => Panel(
    padding: const EdgeInsets.all(28),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 48, color: Look.bronze),
        const SizedBox(height: 12),
        Text(title, textAlign: TextAlign.center, style: _title),
        const SizedBox(height: 8),
        Text(text, textAlign: TextAlign.center, style: _soft),
      ],
    ),
  );

  static const _title = TextStyle(
    fontFamily: 'Cinzel',
    fontSize: 22,
    fontWeight: FontWeight.w700,
    color: Look.parchment,
  );
  static final _soft = TextStyle(color: Look.parchment.withValues(alpha: 0.62), height: 1.45);

  // ---- Signed out -------------------------------------------------------------------------------

  Widget _signedOut(Accounts a) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: StormCrest(size: 120)),
        const SizedBox(height: 18),
        const Text(
          'Stormbound Isles',
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'Cinzel', fontSize: 30, fontWeight: FontWeight.w700, color: Look.parchment),
        ),
        const SizedBox(height: 6),
        Text(
          'SIGN IN TO SET SAIL',
          textAlign: TextAlign.center,
          style: Look.label.copyWith(fontSize: 13, letterSpacing: 4),
        ),
        const SizedBox(height: 18),
        Text(
          'Your account keeps your name, your rank and record, and your friends, '
          'on every device you play on.',
          textAlign: TextAlign.center,
          style: _soft,
        ),
        const SizedBox(height: 22),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: AgreeToTerms(agreed: agreed, onChanged: (v) => setState(() => agreed = v)),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: ForgeButton(
            key: const Key('googleSignIn'),
            label: busy ? 'Signing in…' : 'Sign in with Google',
            icon: Icons.account_circle_rounded,
            big: true,
            // signing in is only possible once the Terms and Privacy Policy are agreed to
            onTap: busy || !agreed
                ? null
                : () {
                    Prefs.termsAccepted.value = legalVersion;
                    _run(a.signInWithGoogle);
                  },
          ),
        ),
        if (!agreed) ...[
          const SizedBox(height: 8),
          Text(
            'Tick the box to agree before you sign in.',
            textAlign: TextAlign.center,
            style: _soft.copyWith(fontSize: 12.5),
          ),
        ],
        const SizedBox(height: 26),
        Text(madeBy, textAlign: TextAlign.center, style: Look.label.copyWith(fontSize: 11, letterSpacing: 3)),
      ],
    );
  }

  // ---- First sign-in ----------------------------------------------------------------------------

  Widget _firstTime(Accounts a) {
    if (nameField.text.isEmpty && usernameField.text.isEmpty) {
      nameField.text = cleanName(a.user?.name ?? Prefs.name.value);
      usernameField.text = a.suggestedUsername();
    }
    Future<void> save() async {
      setState(() => formProblem = null);
      try {
        await a.createProfile(name: nameField.text, username: usernameField.text);
      } on AccountError catch (e) {
        if (mounted) setState(() => formProblem = e.message);
      }
    }

    return Panel(
      key: const Key('firstTime'),
      accent: Look.bronze,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Avatar(name: nameField.text, photo: a.user?.photo ?? '', size: 72),
          ),
          const SizedBox(height: 14),
          const Text('Welcome aboard, captain', textAlign: TextAlign.center, style: _title),
          const SizedBox(height: 6),
          Text('Choose how others see you. You can change both later.', textAlign: TextAlign.center, style: _soft),
          const SizedBox(height: 20),
          _field(nameField, 'Name at the table', Icons.sailing, maxLength: 20),
          const SizedBox(height: 12),
          _field(usernameField, 'Username (friends search for this)', Icons.alternate_email_rounded, maxLength: 16),
          if (formProblem != null) ...[
            const SizedBox(height: 10),
            Text(
              formProblem!,
              key: const Key('formProblem'),
              style: const TextStyle(color: Color(0xFFE0806A)),
            ),
          ],
          const SizedBox(height: 18),
          ForgeButton(
            key: const Key('saveProfile'),
            label: 'Set sail',
            icon: Icons.check_rounded,
            onTap: () => _run(save),
          ),
          const SizedBox(height: 6),
          TextButton(onPressed: () => _run(a.signOut), child: const Text('Use a different account')),
        ],
      ),
    );
  }

  Widget _field(TextEditingController c, String hint, IconData icon, {int? maxLength, Key? key}) => TextField(
    key: key,
    controller: c,
    maxLength: maxLength,
    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    decoration: InputDecoration(
      counterText: '',
      labelText: hint,
      filled: true,
      fillColor: Colors.black38,
      prefixIcon: Icon(icon, color: Look.bronze),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );

  // ---- Signed in --------------------------------------------------------------------------------

  Widget _signedIn(Accounts a) {
    final p = a.profile!;
    final rank = p.rank;
    final next = rank.next;
    final rate = p.played == 0 ? '–' : '${(100 * p.won / p.played).round()}%';
    final requests = a.incoming.length + a.invites.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.addUsername != null && !_linkDone && widget.addUsername != p.username) ...[
          _linkBanner(a, widget.addUsername!),
          const SizedBox(height: 18),
        ],
        // Who you are
        Row(
          children: [
            Tooltip(
              message: 'Change your emblem',
              child: InkWell(
                key: const Key('changeEmblem'),
                customBorder: const CircleBorder(),
                onTap: () => _pickEmblem(a),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Avatar(name: p.name, photo: p.photo, emblem: p.emblem, size: 84),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Look.panel,
                          border: Border.all(color: Look.bronze.withValues(alpha: 0.7)),
                        ),
                        child: const Icon(Icons.brush_rounded, size: 14, color: Look.bronze),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    key: const Key('profileName'),
                    overflow: TextOverflow.ellipsis,
                    style: _title.copyWith(fontSize: 26),
                  ),
                  InkWell(
                    onTap: () => _copy('@${p.username}', 'Username copied'),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '@${p.username}',
                          style: TextStyle(color: Look.bronze.withValues(alpha: 0.9), fontSize: 15),
                        ),
                        const SizedBox(width: 6),
                        Icon(Icons.copy_rounded, size: 13, color: Look.bronze.withValues(alpha: 0.6)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  _rankBar(p, rank, next),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            _Stat('Matches', '${p.played}'),
            _Stat('Wins', '${p.won}'),
            _Stat('Win rate', rate),
            _Stat('Friends', '${a.friends.length}'),
          ],
        ),
        const SizedBox(height: 22),
        // the sections
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            _TabChip(
              key: const Key('tab-friends'),
              icon: Icons.groups_rounded,
              label: 'Friends',
              count: requests,
              on: tab == _Tab.friends,
              onTap: () => setState(() => tab = _Tab.friends),
            ),
            _TabChip(
              key: const Key('tab-find'),
              icon: Icons.person_search_rounded,
              label: 'Find players',
              on: tab == _Tab.find,
              onTap: () => setState(() => tab = _Tab.find),
            ),
            _TabChip(
              key: const Key('tab-history'),
              icon: Icons.history_edu_rounded,
              label: 'Matches',
              on: tab == _Tab.history,
              onTap: () => setState(() => tab = _Tab.history),
            ),
            _TabChip(
              key: const Key('tab-settings'),
              icon: Icons.tune_rounded,
              label: 'Settings',
              on: tab == _Tab.settings,
              onTap: () => setState(() => tab = _Tab.settings),
            ),
          ],
        ),
        const SizedBox(height: 18),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: KeyedSubtree(
            key: ValueKey(tab),
            child: switch (tab) {
              _Tab.friends => _friendsTab(a),
              _Tab.find => _findTab(a),
              _Tab.history => _historyTab(a),
              _Tab.settings => _settingsTab(a),
            },
          ),
        ),
      ],
    );
  }

  Widget _rankBar(Profile p, Rank rank, Rank? next) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Icon(Icons.military_tech_rounded, size: 18, color: Look.ember),
          const SizedBox(width: 4),
          Text(
            rank.title.toUpperCase(),
            key: const Key('rank'),
            style: Look.label.copyWith(fontSize: 12, letterSpacing: 2, color: Look.ember),
          ),
        ],
      ),
      const SizedBox(height: 5),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: rank.progress(p.won),
          minHeight: 5,
          backgroundColor: Colors.white10,
          color: Look.bronze,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        next == null ? 'The highest title on the seas' : '${next.wins - p.won} more online wins to ${next.title}',
        style: _soft.copyWith(fontSize: 12),
      ),
    ],
  );

  Widget _linkBanner(Accounts a, String username) => Panel(
    key: const Key('addLink'),
    accent: Look.ember,
    padding: const EdgeInsets.all(14),
    child: Row(
      children: [
        const Icon(Icons.person_add_alt_1_rounded, color: Look.ember),
        const SizedBox(width: 12),
        Expanded(child: Text('Add @$username as a friend?', style: const TextStyle(fontSize: 15.5))),
        FilledButton(
          onPressed: busy
              ? null
              : () => _run(() async {
                  final said = await a.addFriendByUsername(username);
                  if (mounted) setState(() => _linkDone = true);
                  return said;
                }),
          child: const Text('Add'),
        ),
        IconButton(onPressed: () => setState(() => _linkDone = true), icon: const Icon(Icons.close_rounded)),
      ],
    ),
  );

  Widget _empty(IconData icon, String text, [List<Widget> actions = const []]) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Column(
      children: [
        Icon(icon, size: 40, color: Look.bronze.withValues(alpha: 0.5)),
        const SizedBox(height: 8),
        Text(text, textAlign: TextAlign.center, style: _soft),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.center, children: actions),
        ],
      ],
    ),
  );

  // ---- Friends tab ----------------------------------------------------------------------------

  Widget _friendsTab(Accounts a) {
    final t = a.now();
    final invites = a.invites;
    final online = a.friends.where((f) => f.onlineAt(t)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (invites.isNotEmpty) ...[
          const SectionLabel('INVITES'),
          const SizedBox(height: 10),
          for (final i in invites)
            _Row(
              key: Key('invite-${i.from}'),
              leading: const Icon(Icons.mail_rounded, color: Look.ember, size: 30),
              title: '${i.fromName} invites you',
              subtitle: 'Room ${i.room} · ${_ago(t - i.createdAt)}',
              actions: [
                FilledButton(
                  onPressed: () {
                    unawaited(a.dismissInvite(i));
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => OnlinePlayScreen(go: OnlineGo.join, code: i.room),
                      ),
                    );
                  },
                  child: const Text('Join'),
                ),
                IconButton(
                  tooltip: 'Dismiss',
                  onPressed: () => _run(() => a.dismissInvite(i)),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          const SizedBox(height: 22),
        ],
        if (a.incoming.isNotEmpty) ...[
          const SectionLabel('FRIEND REQUESTS'),
          const SizedBox(height: 10),
          for (final r in a.incoming)
            _Row(
              key: Key('request-${r.from}'),
              leading: Avatar(name: r.fromName, photo: r.fromPhoto),
              title: r.fromName,
              subtitle: '@${r.fromUsername} wants to be friends',
              actions: [
                FilledButton(
                  key: Key('accept-${r.from}'),
                  onPressed: busy
                      ? null
                      : () => _run(() async {
                          await a.accept(r);
                          return 'You and ${r.fromName} are now friends.';
                        }),
                  child: const Text('Accept'),
                ),
                IconButton(
                  tooltip: 'Decline',
                  onPressed: () => _run(() => a.dismiss(r)),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          const SizedBox(height: 22),
        ],
        SectionLabel('FRIENDS · $online ONLINE'),
        const SizedBox(height: 10),
        if (a.friends.isEmpty)
          _empty(Icons.diversity_3_rounded, 'No friends yet. Find players by username, or send your add-me link.', [
            FilledButton.icon(
              onPressed: () => setState(() => tab = _Tab.find),
              icon: const Icon(Icons.person_search_rounded, size: 18),
              label: const Text('Find players'),
            ),
            OutlinedButton.icon(
              onPressed: () => _copyAddLink(a),
              icon: const Icon(Icons.link_rounded, size: 18),
              label: const Text('Copy add-me link'),
            ),
          ]),
        for (final f in a.friends)
          _Row(
            key: Key('friend-${f.uid}'),
            leading: Avatar(name: f.name, photo: f.photo, emblem: f.emblem, online: f.onlineAt(t)),
            title: f.name,
            subtitle:
                '@${f.username} · ${f.onlineAt(t) ? 'online' : _ago(t - f.lastSeen)} · ${f.rank.title} · ${f.won} wins',
            actions: [
              OutlinedButton.icon(
                key: Key('play-${f.uid}'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => OnlinePlayScreen(go: OnlineGo.create, invite: [f.uid]),
                  ),
                ),
                icon: const Icon(Icons.sports_esports_rounded, size: 18),
                label: const Text('Play'),
              ),
              PopupMenuButton<String>(
                tooltip: 'More',
                onSelected: (_) => _confirmRemove(a, f),
                itemBuilder: (_) => const [PopupMenuItem(value: 'remove', child: Text('Remove friend'))],
              ),
            ],
          ),
        if (a.friends.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Center(
              child: TextButton.icon(
                key: const Key('playAll'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => OnlinePlayScreen(
                      go: OnlineGo.create,
                      invite: [for (final f in a.friends.where((f) => f.onlineAt(t)).take(3)) f.uid],
                    ),
                  ),
                ),
                icon: const Icon(Icons.campaign_rounded),
                label: Text(online == 0 ? 'Open a room for friends' : 'Open a room and invite everyone online'),
              ),
            ),
          ),
      ],
    );
  }

  // ---- Find tab -------------------------------------------------------------------------------

  Widget _findTab(Accounts a) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('friendSearch'),
          controller: search,
          onChanged: _searchChanged,
          decoration: InputDecoration(
            hintText: 'Search by username',
            filled: true,
            fillColor: Colors.black38,
            prefixIcon: const Icon(Icons.person_search_rounded, color: Look.bronze),
            suffixIcon: searching
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : null,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        const SizedBox(height: 8),
        if (search.text.trim().length >= 2 && !searching && found.isEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('Nobody by that username.', style: _soft),
          ),
        for (final f in found)
          _Row(
            key: Key('found-${f.uid}'),
            leading: Avatar(name: f.name, photo: f.photo, emblem: f.emblem),
            title: f.name,
            subtitle: '@${f.username} · ${f.rank.title}',
            actions: [_addButton(a, f)],
          ),
        const SizedBox(height: 8),
        Center(
          child: TextButton.icon(
            key: const Key('copyAddLink'),
            onPressed: () => _copyAddLink(a),
            icon: const Icon(Icons.link_rounded),
            label: Text(kIsWeb ? 'Copy my add-me link' : 'Copy my username'),
          ),
        ),
        const SizedBox(height: 18),
        const SectionLabel('PLAYED WITH LATELY'),
        const SizedBox(height: 10),
        if (a.recent.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('Signed-in players from your online matches show up here.', style: _soft),
          ),
        for (final f in a.recent)
          _Row(
            key: Key('recent-${f.uid}'),
            leading: Avatar(name: f.name, photo: f.photo, emblem: f.emblem),
            title: f.name,
            subtitle: '@${f.username} · ${f.rank.title}',
            actions: [_addButton(a, f)],
          ),
        if (a.outgoing.isNotEmpty) ...[
          const SizedBox(height: 22),
          const SectionLabel('SENT REQUESTS'),
          const SizedBox(height: 10),
          for (final r in a.outgoing)
            _Row(
              leading: const Icon(Icons.schedule_send_rounded, color: Colors.white38, size: 28),
              title: r.toName,
              subtitle: '@${r.toUsername} · waiting',
              actions: [TextButton(onPressed: () => _run(() => a.dismiss(r)), child: const Text('Cancel'))],
            ),
        ],
      ],
    );
  }

  // ---- Matches tab ----------------------------------------------------------------------------

  Widget _historyTab(Accounts a) {
    final t = a.now();
    final h = a.history;
    if (h.isEmpty) {
      return _empty(
        Icons.history_edu_rounded,
        'Your online matches will be logged here.\nPlay one to start your record.',
      );
    }
    final wins = h.where((m) => m.won).length;
    var streak = 0;
    for (final m in h) {
      if (!m.won) break;
      streak++;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Last ${h.length}: $wins won${streak >= 2 ? ' · on a $streak-win streak' : ''}',
          style: _soft,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        for (final m in h)
          _Row(
            key: Key('match-${m.room}'),
            leading: Icon(
              m.won ? Icons.emoji_events_rounded : Icons.flag_outlined,
              color: m.won ? const Color(0xFFE2C27F) : Colors.white38,
              size: 30,
            ),
            title: m.won ? 'Won' : 'Lost',
            subtitle: [if (m.players.isNotEmpty) m.players.join(', '), _ago(t - m.at)].join(' · '),
          ),
      ],
    );
  }

  // ---- Settings tab ---------------------------------------------------------------------------

  Widget _settingsTab(Accounts a) {
    final p = a.profile!;
    Widget setting(IconData icon, String title, String value, VoidCallback onTap, {Key? key}) => _Row(
      key: key,
      leading: Icon(icon, color: Look.bronze, size: 26),
      title: title,
      subtitle: value,
      actions: [TextButton(onPressed: onTap, child: const Text('Change'))],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('PROFILE'),
        const SizedBox(height: 10),
        setting(Icons.sailing, 'Name at the table', p.name, () => _editName(a), key: const Key('setName')),
        setting(Icons.alternate_email_rounded, 'Username', '@${p.username}', () => _editUsername(a)),
        setting(
          Icons.shield_rounded,
          'Emblem',
          p.emblem.isEmpty ? (p.photo.isEmpty ? 'Your initial' : 'Your Google photo') : _emblemName(p.emblem),
          () => _pickEmblem(a),
        ),
        const SizedBox(height: 22),
        const SectionLabel('GAME'),
        const SizedBox(height: 10),
        ValueListenableBuilder<bool>(
          valueListenable: Prefs.sound,
          builder: (context, on, _) => _Row(
            leading: Icon(on ? Icons.volume_up_rounded : Icons.volume_off_rounded, color: Look.bronze, size: 26),
            title: 'Sound effects',
            subtitle: on ? 'On' : 'Off',
            actions: [Switch(value: on, onChanged: (v) => Prefs.sound.value = v)],
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: Prefs.music,
          builder: (context, on, _) => _Row(
            leading: Icon(on ? Icons.music_note_rounded : Icons.music_off_rounded, color: Look.bronze, size: 26),
            title: 'Music',
            subtitle: on ? 'On during matches' : 'Off',
            actions: [Switch(value: on, onChanged: (v) => Prefs.music.value = v)],
          ),
        ),
        _Row(
          leading: const Icon(Icons.link_rounded, color: Look.bronze, size: 26),
          title: kIsWeb ? 'Add-me link' : 'Username to share',
          subtitle: 'Friends open it to add you in one tap',
          actions: [TextButton(onPressed: () => _copyAddLink(a), child: const Text('Copy'))],
        ),
        const SizedBox(height: 22),
        const SectionLabel('ABOUT'),
        const SizedBox(height: 10),
        _Row(
          key: const Key('aboutStudio'),
          leading: const Icon(Icons.auto_awesome_rounded, color: Look.bronze, size: 26),
          title: 'Made by $studio',
          subtitle: 'Co-founders: $foundersLine',
        ),
        for (final (i, m) in team.indexed)
          _Row(
            key: Key('founder-$i'),
            leading: const Icon(Icons.person_rounded, color: Look.bronze, size: 26),
            title: m.name,
            subtitle: m.role,
            actions: [TextButton(onPressed: () => _open(m.linkedIn), child: const Text('LinkedIn'))],
          ),
        _Row(
          key: const Key('contact'),
          leading: const Icon(Icons.mail_rounded, color: Look.bronze, size: 26),
          title: 'Questions, support and reports',
          subtitle: contactEmail,
          actions: [
            TextButton(onPressed: () => _copy(contactEmail, 'Email copied: $contactEmail'), child: const Text('Copy')),
          ],
        ),
        _Row(
          leading: const Icon(Icons.gavel_rounded, color: Look.bronze, size: 26),
          title: 'Terms and Conditions',
          subtitle: 'Updated $legalDate',
          actions: [TextButton(onPressed: () => showLegal(context, LegalPage.terms), child: const Text('Read'))],
        ),
        _Row(
          leading: const Icon(Icons.privacy_tip_rounded, color: Look.bronze, size: 26),
          title: 'Privacy Policy',
          subtitle: 'What we keep and how to delete it',
          actions: [TextButton(onPressed: () => showLegal(context, LegalPage.privacy), child: const Text('Read'))],
        ),
        const SizedBox(height: 22),
        const SectionLabel('ACCOUNT'),
        const SizedBox(height: 10),
        if (a.user?.email != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Signed in with Google as ${a.user!.email}', style: _soft.copyWith(fontSize: 13)),
          ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          children: [
            TextButton.icon(
              key: const Key('myData'),
              onPressed: () => showMyData(context, a),
              icon: const Icon(Icons.folder_shared_rounded),
              label: const Text('Your data'),
            ),
            TextButton.icon(
              key: const Key('signOut'),
              onPressed: busy ? null : () => _run(a.signOut),
              icon: const Icon(Icons.logout_rounded),
              label: const Text('Sign out'),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: const Color(0xFFE0806A)),
              onPressed: busy ? null : () => _confirmDelete(a),
              icon: const Icon(Icons.delete_forever_rounded),
              label: const Text('Delete account'),
            ),
          ],
        ),
      ],
    );
  }

  /// Opens [url] in the browser (a new tab on the web).
  Future<void> _open(String url) async {
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
    } on Object catch (e) {
      debugPrint('Could not open $url: $e');
    }
    if (!ok && mounted) _copy(url, 'Link copied: $url');
  }

  void _copy(String text, String said) {
    Clipboard.setData(ClipboardData(text: text));
    _say(said);
  }

  void _copyAddLink(Accounts a) {
    final u = a.profile!.username;
    if (!kIsWeb) return _copy('@$u', 'Username copied: @$u');
    final link = Uri.base.replace(queryParameters: {'add': u}, fragment: '').toString().replaceAll('#', '');
    _copy(link, 'Add-me link copied');
  }

  static String _emblemName(String id) => id.isEmpty ? 'Photo' : '${id[0].toUpperCase()}${id.substring(1)}';

  Future<void> _pickEmblem(Accounts a) async {
    final p = a.profile!;
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Look.panel,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionLabel('YOUR EMBLEM'),
              const SizedBox(height: 16),
              Wrap(
                spacing: 14,
                runSpacing: 14,
                alignment: WrapAlignment.center,
                children: [
                  for (final id in ['', ...emblemIds])
                    InkWell(
                      key: Key('emblem-$id'),
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.pop(context, id),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: p.emblem == id ? Look.ember : Colors.transparent, width: 2),
                            ),
                            child: Avatar(name: p.name, photo: p.photo, emblem: id, size: 56),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            id.isEmpty ? (p.photo.isEmpty ? 'Initial' : 'Photo') : _emblemName(id),
                            style: const TextStyle(fontSize: 12, color: Colors.white60),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && picked != p.emblem) await _run(() => a.setEmblem(picked));
  }

  Widget _addButton(Accounts a, Profile f) {
    if (a.isFriend(f.uid)) return const Chip(label: Text('Friends'));
    if (a.requested(f.uid)) return const Chip(label: Text('Requested'));
    final theirs = a.requestFrom(f.uid);
    return FilledButton.icon(
      key: Key('add-${f.uid}'),
      onPressed: busy ? null : () => _run(() => a.addFriend(f)),
      icon: Icon(theirs != null ? Icons.how_to_reg_rounded : Icons.person_add_alt_1_rounded, size: 18),
      label: Text(theirs != null ? 'Accept' : 'Add'),
    );
  }

  static String _ago(int ms) {
    if (ms <= 0) return 'offline';
    final d = Duration(milliseconds: ms);
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    if (d.inHours < 24) return '${d.inHours}h ago';
    if (d.inDays < 365) return '${d.inDays}d ago';
    return 'offline';
  }

  Future<String?> _ask(String title, String initial, {required int maxLength, String? help}) async {
    final c = TextEditingController(text: initial);
    final v = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Look.panel,
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: maxLength,
          onSubmitted: (t) => Navigator.pop(context, t),
          decoration: InputDecoration(border: const OutlineInputBorder(), helperText: help),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    return v;
  }

  Future<void> _editName(Accounts a) async {
    final v = await _ask('Your name at the table', a.profile!.name, maxLength: 20);
    if (v != null) await _run(() => a.rename(v));
  }

  Future<void> _editUsername(Accounts a) async {
    final v = await _ask('Your username', a.profile!.username, maxLength: 16, help: 'Lowercase letters, numbers and _');
    if (v != null) await _run(() => a.changeUsername(v));
  }

  Future<void> _confirmRemove(Accounts a, Profile f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${f.name}?'),
        content: const Text('You can add each other again later.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok == true) await _run(() => a.removeFriend(f.uid));
  }

  Future<void> _confirmDelete(Accounts a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'Your profile, username, record and friends are removed for good. '
          'Google may ask you to sign in once more to confirm.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB2503C)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _run(() async {
        await a.deleteAccount();
        return 'Your account was deleted.';
      });
    }
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontFamily: 'Cinzel',
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: Color(0xFFE2C27F),
          ),
        ),
        const SizedBox(height: 2),
        Text(label.toUpperCase(), style: Look.label.copyWith(fontSize: 10, letterSpacing: 1.6, color: Colors.white54)),
      ],
    ),
  );
}

/// One person (or invite) in a list: picture, two lines, and buttons on the right.
class _Row extends StatelessWidget {
  const _Row({super.key, required this.leading, required this.title, required this.subtitle, this.actions = const []});
  final Widget leading;
  final String title, subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(14),
      color: const Color(0xCC14100C),
      border: Border.all(color: Look.bronze.withValues(alpha: 0.14)),
    ),
    child: Row(
      children: [
        leading,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, color: Look.parchment),
              ),
              Text(
                subtitle,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white54, fontSize: 12.5),
              ),
            ],
          ),
        ),
        ...actions,
      ],
    ),
  );
}

/// The account button on the home screen: your picture and name, with a count of friend
/// requests and invites waiting.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key, required this.wide, required this.onTap});
  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Accounts?>(
    valueListenable: Accounts.current,
    builder: (context, accounts, _) => ListenableBuilder(
      listenable: Listenable.merge([accounts, Prefs.name]),
      builder: (context, _) {
        final a = accounts;
        final p = a?.profile;
        final signedIn = a != null && a.signedIn && p != null;
        final guestName = Prefs.name.value.trim();
        final label = signedIn ? p.name : (wide ? 'Sign in' : 'Sign in');
        final alerts = a?.alerts ?? 0;
        return Tooltip(
          message: signedIn
              ? 'Your account and friends'
              : 'Sign in, or set a guest name${guestName.isEmpty ? '' : ' ($guestName)'}',
          child: InkWell(
            key: const Key('accountButton'),
            borderRadius: BorderRadius.circular(24),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Badge(
                    isLabelVisible: alerts > 0,
                    backgroundColor: Look.ember,
                    label: Text('$alerts'),
                    child: signedIn
                        ? Avatar(name: p.name, photo: p.photo, emblem: p.emblem, size: 30)
                        : const Icon(Icons.account_circle_rounded, size: 26, color: Look.bronze),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 160 : 72),
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Look.parchment.withValues(alpha: 0.85), fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

enum _Tab { friends, find, history, settings }

/// An emblem: a symbol on a coloured, lit disc.
class _Emblem extends StatelessWidget {
  const _Emblem(this.id, this.size);
  final String id;
  final double size;

  static const _looks = <String, (IconData, Color)>{
    'anchor': (Icons.anchor, Color(0xFF2F7FE0)),
    'volcano': (Icons.volcano, Color(0xFFD8372B)),
    'wave': (Icons.tsunami, Color(0xFF2AA198)),
    'bolt': (Icons.bolt, Color(0xFFE3A21A)),
    'castle': (Icons.castle, Color(0xFF8A6A3A)),
    'ship': (Icons.sailing, Color(0xFF5B7DB1)),
    'compass': (Icons.explore, Color(0xFF7BA05B)),
    'flame': (Icons.local_fire_department, Color(0xFFE0703A)),
  };

  @override
  Widget build(BuildContext context) {
    final (icon, colour) = _looks[id] ?? (Icons.help_outline, Look.bronze);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(-0.3, -0.4),
          colors: [Color.lerp(colour, Colors.white, 0.15)!, Color.lerp(colour, Colors.black, 0.65)!],
        ),
      ),
      child: Icon(
        icon,
        size: size * 0.56,
        color: Look.parchment,
        shadows: const [Shadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 1))],
      ),
    );
  }
}

/// One of the account sections, as a pill; [count] shows a badge.
class _TabChip extends StatelessWidget {
  const _TabChip({
    super.key,
    required this.icon,
    required this.label,
    required this.on,
    required this.onTap,
    this.count = 0,
  });
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;
  final int count;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(22),
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: on ? Look.bronze.withValues(alpha: 0.18) : const Color(0x99110D0A),
        border: Border.all(color: on ? Look.bronze : Look.bronze.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: on ? Look.bronze : Colors.white54),
          const SizedBox(width: 7),
          Text(
            label,
            style: TextStyle(fontWeight: FontWeight.w600, color: on ? Look.parchment : Colors.white60),
          ),
          if (count > 0) ...[
            const SizedBox(width: 7),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(color: Look.ember, borderRadius: BorderRadius.circular(9)),
              child: Text(
                '$count',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.black),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
