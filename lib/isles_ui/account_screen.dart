/// The account screen: sign in with Google, pick a username, see your record, and find,
/// add and invite friends.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../account/account.dart';
import '../account/accounts.dart';
import '../account/firestore_account_store.dart';
import '../core/prefs.dart';
import 'fx.dart';
import 'look.dart';
import 'online_play.dart';

/// A player's picture: their Google photo where there is one, else their initial on bronze.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.photo = '', this.size = 40, this.online});
  final String name;
  final String photo;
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
        child: photo.isEmpty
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
  const AccountScreen({super.key, this.accounts});

  /// For tests: accounts on an in-memory store instead of Firebase.
  final Accounts? accounts;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  Accounts? accounts;
  String? problem;
  bool busy = false;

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
      body = _message(Icons.cloud_off_rounded, 'Accounts are not available', problem!);
    } else if (a == null) {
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
        Text('YOUR ACCOUNT', textAlign: TextAlign.center, style: Look.label.copyWith(fontSize: 15, letterSpacing: 5)),
        const SizedBox(height: 22),
        const Icon(Icons.shield_moon_rounded, size: 64, color: Look.bronze),
        const SizedBox(height: 14),
        const Text(
          'Sign in to keep your name,\nyour record and your friends',
          textAlign: TextAlign.center,
          style: _title,
        ),
        const SizedBox(height: 12),
        Text(
          'Pick a username friends can find you by, see who is online, and invite them '
          'straight into your private room. Playing as a guest still works without it.',
          textAlign: TextAlign.center,
          style: _soft,
        ),
        const SizedBox(height: 28),
        Center(
          child: ForgeButton(
            key: const Key('googleSignIn'),
            label: busy ? 'Signing in…' : 'Sign in with Google',
            icon: Icons.account_circle_rounded,
            big: true,
            onTap: busy ? null : () => _run(a.signInWithGoogle),
          ),
        ),
        const SizedBox(height: 26),
        const _Divider('or play as a guest'),
        const SizedBox(height: 14),
        _GuestName(onSaved: () => setState(() {})),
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
    final t = a.now();
    final invites = a.invites;
    final rate = p.played == 0 ? '–' : '${(100 * p.won / p.played).round()}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Who you are
        Row(
          children: [
            Avatar(name: p.name, photo: p.photo, size: 76),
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
                  const SizedBox(height: 2),
                  Text('@${p.username}', style: TextStyle(color: Look.bronze.withValues(alpha: 0.9), fontSize: 15)),
                  if (a.user?.email != null)
                    Text(a.user!.email!, overflow: TextOverflow.ellipsis, style: _soft.copyWith(fontSize: 12.5)),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_rounded, color: Look.bronze),
              onSelected: (v) => v == 'name' ? _editName(a) : _editUsername(a),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'name', child: Text('Change name')),
                PopupMenuItem(value: 'username', child: Text('Change username')),
              ],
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
        if (invites.isNotEmpty) ...[
          const SizedBox(height: 28),
          const SectionLabel('INVITES'),
          const SizedBox(height: 10),
          for (final i in invites)
            _Row(
              key: Key('invite-${i.from}'),
              leading: const Icon(Icons.mail_rounded, color: Look.ember, size: 30),
              title: '${i.fromName} invites you',
              subtitle: 'Room ${i.room}',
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
        ],
        if (a.incoming.isNotEmpty) ...[
          const SizedBox(height: 28),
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
        ],
        const SizedBox(height: 28),
        SectionLabel('FRIENDS · ${a.friends.where((f) => f.onlineAt(t)).length} ONLINE'),
        const SizedBox(height: 10),
        if (a.friends.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('No friends yet. Find someone by their username below.', style: _soft),
          ),
        for (final f in a.friends)
          _Row(
            key: Key('friend-${f.uid}'),
            leading: Avatar(name: f.name, photo: f.photo, online: f.onlineAt(t)),
            title: f.name,
            subtitle: '@${f.username} · ${f.onlineAt(t) ? 'online' : _ago(t - f.lastSeen)} · ${f.won}/${f.played} wins',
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
        const SizedBox(height: 28),
        const SectionLabel('ADD A FRIEND'),
        const SizedBox(height: 10),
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
            leading: Avatar(name: f.name, photo: f.photo),
            title: f.name,
            subtitle: '@${f.username}',
            actions: [_addButton(a, f)],
          ),
        if (a.outgoing.isNotEmpty) ...[
          const SizedBox(height: 28),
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
        const SizedBox(height: 36),
        const _Divider('account'),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          children: [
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

class _Divider extends StatelessWidget {
  const _Divider(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final line = Expanded(child: Container(height: 1, color: Look.bronze.withValues(alpha: 0.2)));
    return Row(
      children: [
        line,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(text.toUpperCase(), style: Look.label.copyWith(fontSize: 11, color: Colors.white38)),
        ),
        line,
      ],
    );
  }
}

/// The guest's name, kept on this device only.
class _GuestName extends StatefulWidget {
  const _GuestName({required this.onSaved});
  final VoidCallback onSaved;

  @override
  State<_GuestName> createState() => _GuestNameState();
}

class _GuestNameState extends State<_GuestName> {
  late final c = TextEditingController(text: Prefs.name.value);

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _save() {
    Prefs.name.value = cleanName(c.text);
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Name saved on this device.')));
    widget.onSaved();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: TextField(
          key: const Key('guestName'),
          controller: c,
          maxLength: 20,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(
            counterText: '',
            labelText: 'Guest name',
            filled: true,
            fillColor: Colors.black38,
            prefixIcon: const Icon(Icons.sailing, color: Look.bronze),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
      const SizedBox(width: 10),
      OutlinedButton(onPressed: _save, child: const Text('Save')),
    ],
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
                        ? Avatar(name: p.name, photo: p.photo, size: 30)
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
