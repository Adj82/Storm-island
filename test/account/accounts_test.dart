import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/account/account.dart';
import 'package:stormbound_client/account/account_store.dart';
import 'package:stormbound_client/account/accounts.dart';
import 'package:stormbound_client/core/app.dart';
import 'package:stormbound_client/core/legal.dart';
import 'package:stormbound_client/core/prefs.dart';
import 'package:stormbound_client/isles_ui/account_screen.dart';

const ana = AuthUser(uid: 'ana', guest: false, name: 'Ana Silva', email: 'ana@example.com');
const ben = AuthUser(uid: 'ben', guest: false, name: 'Ben');

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  var clock = 1000000;
  int now() => clock;

  /// Signs [who] in on a fresh [Accounts] over the shared [store] and gives them a profile.
  Future<Accounts> person(MemoryAccountStore store, AuthUser who, String username) async {
    final a = Accounts(
      store.device(googleUser: who),
      clock: now,
      presence: const Duration(hours: 1),
    )..start();
    await a.signInWithGoogle();
    await settle();
    await a.createProfile(name: who.name!, username: username);
    await settle();
    return a;
  }

  test('usernames are checked and suggested', () {
    expect(usernameProblem('ab'), isNotNull);
    expect(usernameProblem('Ana'), isNotNull);
    expect(usernameProblem('ana_silva'), isNull);
    expect(usernameProblem('a' * 17), isNotNull);
    expect(usernameProblem(suggestUsername('Ana Silva!', 42)), isNull);
    expect(usernameProblem(suggestUsername('', 42)), isNull);
    expect(cleanName('  Ana    Silva  '), 'Ana Silva');
  });

  test('signing in, picking a username, renaming', () async {
    final store = MemoryAccountStore(googleUser: ana);
    final a = Accounts(store, clock: now, presence: const Duration(hours: 1))..start();
    await settle();
    expect(a.signedIn, isFalse);
    await a.signInWithGoogle();
    await settle();
    expect(a.signedIn, isTrue);
    expect(a.needsProfile, isTrue);
    await expectLater(a.createProfile(name: 'Ana', username: 'A!'), throwsA(isA<AccountError>()));
    await a.createProfile(name: 'Ana', username: 'Ana_S');
    await settle();
    expect(a.profile!.username, 'ana_s');
    expect(Prefs.name.value, 'Ana');
    await a.rename('Ana the Bold');
    expect(store.profiles['ana']!.name, 'Ana the Bold');
    await a.changeUsername('bold_ana');
    expect(store.usernames.keys, ['bold_ana']);

    // someone else cannot take it
    final b = Accounts(store.device(googleUser: ben), clock: now)..start();
    await b.signInWithGoogle();
    await settle();
    await expectLater(b.createProfile(name: 'Ben', username: 'bold_ana'), throwsA(isA<AccountError>()));
    a.dispose();
    b.dispose();
  });

  test('friend requests, accepting, invites, removing', () async {
    final store = MemoryAccountStore();
    final a = await person(store, ana, 'ana_s');
    final b = await person(store, ben, 'ben_b');

    final found = await a.search('@BE');
    expect(found.map((p) => p.username), ['ben_b']);
    expect(await a.search('ana'), isEmpty, reason: 'you do not find yourself');

    expect(await a.addFriend(found.single), contains('sent'));
    expect(await a.addFriend(found.single), contains('already sent'));
    await settle();
    expect(a.outgoing, hasLength(1));
    expect(b.incoming.single.fromName, 'Ana Silva');
    expect(b.alerts, 1);

    await expectLater(a.accept(b.incoming.single), throwsA(isA<AccountError>()), reason: 'only the receiver accepts');
    await b.accept(b.incoming.single);
    await settle();
    expect(a.friends.map((f) => f.uid), ['ben']);
    expect(b.friends.map((f) => f.uid), ['ana']);
    expect(b.incoming, isEmpty);
    expect(a.outgoing, isEmpty);
    expect(await a.addFriend(found.single), contains('already friends'));

    await a.invite('ben', 'ABC123');
    await settle();
    expect(b.invites.single.room, 'ABC123');
    clock += inviteLifetime.inMilliseconds + 1;
    expect(b.invites, isEmpty, reason: 'old invites are not shown');

    await b.removeFriend('ana');
    await settle();
    expect(a.friends, isEmpty);
    await expectLater(a.invite('ben', 'ABC123'), throwsA(isA<AccountError>()));
    a.dispose();
    b.dispose();
  });

  test('ranks, emblems, people you played with, add-me by username', () async {
    expect(Rank.of(0).title, 'Castaway');
    expect(Rank.of(7).title, 'Captain');
    expect(Rank.of(10).progress(10), closeTo(3 / 8, 1e-9));
    expect(Rank.of(500).next, isNull);

    final store = MemoryAccountStore();
    final a = await person(store, ana, 'ana_s');
    final b = await person(store, ben, 'ben_b');
    await a.setEmblem('volcano');
    expect(store.profiles['ana']!.emblem, 'volcano');
    await expectLater(a.setEmblem('nope'), throwsA(isA<AccountError>()));

    await a.recordMatch('ROOM09', won: false, players: ['Ana', 'Ben'], others: ['ben', 'guest-uid']);
    await settle();
    await settle();
    expect(a.recent.map((p) => p.uid), ['ben'], reason: 'guests have no profile');
    expect(await a.addFriendByUid('ben'), contains('sent'));
    await b.accept(store.requests.values.single);
    await settle();
    expect(a.recent, isEmpty, reason: 'friends are not listed again');

    await expectLater(a.addFriendByUsername('@nobody'), throwsA(isA<AccountError>()));
    expect(await b.addFriendByUsername('@ANA_S'), contains('already friends'));
    a.dispose();
    b.dispose();
  });

  test('asking someone who already asked you makes you friends', () async {
    final store = MemoryAccountStore();
    final a = await person(store, ana, 'ana_s');
    final b = await person(store, ben, 'ben_b');
    await a.addFriend(store.profiles['ben']!);
    expect(await b.addFriend(store.profiles['ana']!), contains('now friends'));
    await settle();
    expect(a.friends.single.uid, 'ben');
    expect(store.requests, isEmpty);
    a.dispose();
    b.dispose();
  });

  test('matches count once; deleting an account removes everything', () async {
    final store = MemoryAccountStore();
    final a = await person(store, ana, 'ana_s');
    final b = await person(store, ben, 'ben_b');
    await a.addFriend(store.profiles['ben']!);
    await settle();
    await b.accept(b.incoming.single);
    await a.recordMatch('ROOM01', won: true, players: ['Ana', 'Ben', 'Bot'], others: ['ana', 'ben']);
    await a.recordMatch('ROOM01', won: true);
    clock += 1000;
    await a.recordMatch('ROOM02', won: false);
    await settle();
    expect(a.profile!.played, 2);
    expect(a.profile!.won, 1);
    expect(a.history.map((m) => m.room), ['ROOM02', 'ROOM01']);
    expect(a.history.last.others, ['ben'], reason: 'you are not someone you played with');

    await a.deleteAccount();
    await settle();
    expect(store.profiles.keys, ['ben']);
    expect(store.usernames.keys, ['ben_b']);
    expect(b.friends, isEmpty);
    expect(a.signedIn, isFalse);
    a.dispose();
    b.dispose();
  });

  test('a refused read shows a problem instead of loading forever', () async {
    final store = MemoryAccountStore(googleUser: ana)..failReads = Exception('[cloud_firestore/permission-denied]');
    final a = Accounts(store, clock: now)..start();
    await a.signInWithGoogle();
    await settle();
    expect(a.problem, contains('rules'));
    store.failReads = null;
    a.retry();
    await settle();
    expect(a.problem, isNull);
    expect(a.needsProfile, isTrue);
    a.dispose();
  });

  testWidgets('the account screen: sign in, pick a username, find and add a friend', (tester) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemoryAccountStore();
    store.profiles['ben'] = Profile(uid: 'ben', name: 'Ben', username: 'ben_b', lastSeen: clock);
    store.usernames['ben_b'] = 'ben';
    store.googleUser = ana;
    final a = Accounts(store, clock: now)..start();

    Prefs.termsAccepted.value = '';
    await tester.pumpWidget(MaterialApp(home: AccountScreen(accounts: a)));
    await tester.pump();
    expect(find.byKey(const Key('googleSignIn')), findsOneWidget);

    // Signing in waits for the Terms and Privacy Policy, which can be read first.
    await tester.tap(find.byKey(const Key('googleSignIn')));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('firstTime')), findsNothing);
    await tester.tap(find.byKey(const Key('readTerms')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('termsSheet')), findsOneWidget);
    expect(find.text('Playing fair'), findsOneWidget);
    Navigator.of(tester.element(find.byKey(const Key('termsSheet')))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('agreeTerms')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('googleSignIn')));
    await tester.pump();
    await tester.pump();
    expect(Prefs.termsAccepted.value, legalVersion);
    expect(find.byKey(const Key('firstTime')), findsOneWidget);
    expect(find.text('Ana Silva'), findsOneWidget);

    await tester.tap(find.byKey(const Key('saveProfile')));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('profileName')), findsOneWidget);
    expect(find.textContaining('No friends yet'), findsOneWidget);
    expect(find.text('CASTAWAY'), findsOneWidget);

    await tester.tap(find.byKey(const Key('tab-find')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const Key('friendSearch')), 'ben');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byKey(const Key('found-ben')), findsOneWidget);
    await tester.tap(find.byKey(const Key('add-ben')));
    await tester.pump();
    await tester.pump();
    expect(store.requests.keys, ['ana_ben']);
    expect(find.text('Requested'), findsOneWidget);
    expect(find.text('SENT REQUESTS'), findsOneWidget);

    // Ben accepts on his device; Ana's list fills in
    await store.acceptRequest(store.requests.values.single, clock);
    await tester.pump();
    await tester.tap(find.byKey(const Key('tab-friends')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('friend-ben')), findsOneWidget);
    expect(find.byKey(const Key('play-ben')), findsOneWidget);

    await tester.tap(find.byKey(const Key('tab-history')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('logged here'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tab-settings')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('signOut')), findsOneWidget);
    expect(find.text('Made by Imaginati'), findsOneWidget);
    expect(find.text('Co-founders: Adhiraj and Dhruv'), findsOneWidget);
    expect(find.text('imaginati.appdev@gmail.com'), findsOneWidget);
    expect(find.text('Adhiraj Jain'), findsOneWidget);
    expect(find.text('Dhruv Tripathi'), findsOneWidget);
    expect(find.text('LinkedIn'), findsNWidgets(2));

    await tester.ensureVisible(find.byKey(const Key('changeEmblem')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('changeEmblem')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const Key('emblem-anchor')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(store.profiles['ana']!.emblem, 'anchor');
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    a.dispose();
  });

  testWidgets('an add-me link offers to add that player', (tester) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemoryAccountStore();
    store.profiles['ben'] = Profile(uid: 'ben', name: 'Ben', username: 'ben_b');
    store.usernames['ben_b'] = 'ben';
    final a = Accounts(store.device(googleUser: ana), clock: now)..start();
    await a.signInWithGoogle();
    await a.createProfile(name: 'Ana', username: 'ana_s');

    await tester.pumpWidget(
      MaterialApp(
        home: AccountScreen(accounts: a, addUsername: 'ben_b'),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('addLink')), findsOneWidget);
    await tester.tap(find.descendant(of: find.byKey(const Key('addLink')), matching: find.text('Add')));
    await tester.pump();
    await tester.pump();
    expect(store.requests.keys, ['ana_ben']);
    expect(find.byKey(const Key('addLink')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    a.dispose();
  });

  testWidgets('nobody plays before signing in and picking a username', (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemoryAccountStore(googleUser: ana);
    final a = Accounts(store, clock: now, presence: const Duration(hours: 1))..start();
    Accounts.current.value = a;
    addTearDown(() => Accounts.current.value = null);
    Prefs.termsAccepted.value = '';

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => SignInGate(child: child!),
        home: const Scaffold(body: Text('THE GAME')),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('THE GAME'), findsNothing);
    expect(find.byKey(const Key('googleSignIn')), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);

    await tester.tap(find.byKey(const Key('agreeTerms')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('googleSignIn')));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('firstTime')), findsOneWidget);
    expect(find.text('THE GAME'), findsNothing, reason: 'a username comes first');

    await tester.tap(find.byKey(const Key('saveProfile')));
    await tester.pump();
    await tester.pump();
    expect(find.text('THE GAME'), findsOneWidget);

    await a.signOut();
    await tester.pump();
    expect(find.byKey(const Key('googleSignIn')), findsOneWidget);
    expect(find.text('THE GAME'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    a.dispose();
  });

  test('a new profile records which Terms the player agreed to, and when', () async {
    Prefs.termsAccepted.value = legalVersion;
    final store = MemoryAccountStore();
    final a = await person(store, ana, 'ana_s');
    expect(store.profiles['ana']!.termsVersion, legalVersion);
    expect(store.profiles['ana']!.termsAt, clock);
    expect(a.needsConsent, isFalse);

    final data = a.myData();
    expect((data['account']! as Map)['email'], 'ana@example.com');
    expect((data['profile']! as Map)['username'], 'ana_s');
    expect((data['profile']! as Map)['termsVersion'], legalVersion);
    a.dispose();
  });

  testWidgets('a player who agreed to older Terms agrees again before playing', (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemoryAccountStore(googleUser: ana);
    store.profiles['ana'] = Profile(
      uid: 'ana',
      name: 'Ana',
      username: 'ana_s',
      lastSeen: clock,
      termsVersion: '2026-01-01',
      termsAt: 5,
    );
    store.usernames['ana_s'] = 'ana';
    final a = Accounts(store, clock: now, presence: const Duration(hours: 1))..start();
    Accounts.current.value = a;
    addTearDown(() => Accounts.current.value = null);
    Prefs.termsAccepted.value = '2026-01-01';
    await a.signInWithGoogle();

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => SignInGate(child: child!),
        home: const Scaffold(body: Text('THE GAME')),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('consentScreen')), findsOneWidget);
    expect(find.text('THE GAME'), findsNothing);
    expect(find.textContaining('18 or older'), findsOneWidget);

    await tester.tap(find.byKey(const Key('consentContinue')));
    await tester.pump();
    expect(find.byKey(const Key('consentScreen')), findsOneWidget, reason: 'not ticked yet');

    await tester.tap(find.byKey(const Key('agreeTerms')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('consentContinue')));
    await tester.pump();
    await tester.pump();
    expect(find.text('THE GAME'), findsOneWidget);
    expect(store.profiles['ana']!.termsVersion, legalVersion);
    expect(store.profiles['ana']!.termsAt, clock);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    a.dispose();
  });

  testWidgets('Your data shows what the game keeps', (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Prefs.termsAccepted.value = legalVersion;
    final store = MemoryAccountStore();
    final a = (await tester.runAsync(() => person(store, ana, 'ana_s')))!;
    await tester.pumpWidget(MaterialApp(home: AccountScreen(accounts: a)));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tab-settings')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('myData')));
    await tester.tap(find.byKey(const Key('myData')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('myDataSheet')), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const Key('myDataSheet')), matching: find.textContaining('ana@example.com')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const Key('myDataSheet')), matching: find.textContaining('"username": "ana_s"')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    a.dispose();
  });
}
