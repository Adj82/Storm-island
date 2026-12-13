# Online play (Firebase)

The new game can be played online: **Quick Match** seats you with random players, and a
**private room** gives you a 6-letter code that friends type in to join. Everyone plays on
their own device (browser or Android).

It runs on Firebase's free **Spark** plan: Cloud Firestore keeps the rooms, and players
sign in anonymously, or with Google for an account and friends (see ACCOUNTS.md). There is no game server and no Cloud
Functions.

## How it works

- A room is one Firestore document, `rooms/{CODE}`. It holds the seats, the match's seed and
  its list of moves. Every device replays the match from those with the rules engine
  (`lib/isles`), so all devices show the same board.
- A move is sent in a Firestore transaction. The sending device first checks it with the
  engine. Every device skips a move the engine refuses, the same way, so they all stay in step.
- `firestore.rules` guards what the engine can't: who may sit where, that you only move for
  your own seat, that the move list only grows, and that only the host runs a private room.
- **Turn timer:** 90 seconds per turn, and 90 seconds to answer a trade offer. When time runs
  out, a bot makes that move.
- **Disconnects:** devices report in every 60 s during a match. Someone not seen for 3 minutes
  is played by a bot until they come back. Reopening the app offers "Back to your match".
  Leaving with the back button hands the seat to a bot for good.
- **Bots:** in a private room, the host can add bots to empty seats. In Quick Match the game
  starts when 4 players are in, or with 3 after 45 seconds. Anyone still waiting after
  60 seconds gets bots in the empty seats.
- One device at the table does the background work (bot moves, timeouts, starting a Quick
  Match): the first player who is still connected. If that device goes quiet, the others
  take over.

Trade-off of the free plan: everything happens on the players' devices, so someone who builds
a modified app could see the seed (and so future dice) or other players' hands. A Blaze-plan
version with Cloud Functions would close that gap later if needed.

## One-time setup (about 10 minutes)

You need Node.js (for the Firebase CLI) and Flutter. Do all of this on your PC. Never paste
keys or passwords into chat.

1. **Create the project.** Go to <https://console.firebase.google.com>, click *Create a project*
   and name it (e.g. `stormbound-isles`). Google Analytics is optional. Stay on the free
   Spark plan.
2. **Turn on anonymous sign-in:** *Build → Authentication → Get started → Sign-in method →
   Anonymous → Enable → Save*.
3. **Create the database:** *Build → Firestore Database → Create database*. Pick a location
   near your players, then choose **production mode**. The rules below replace the default ones.
4. **Install the tools** (once per PC):
   ```sh
   npm install -g firebase-tools
   dart pub global activate flutterfire_cli
   firebase login
   ```
5. **Connect the app to the project.** From `C:\Storm-island`:
   ```sh
   flutter pub get
   flutterfire configure
   ```
   Pick your project, and tick **android** and **web**. This overwrites
   `lib/firebase_options.dart` (until then the app says online play is not set up) and adds
   `android/app/google-services.json`. Neither holds a secret. Firebase web settings are
   meant to ship inside the app, and the security rules are what protect the data.
6. **Publish the security rules:**
   ```sh
   firebase use --add          # pick the project; saves it in .firebaserc
   firebase deploy --only firestore:rules
   ```
7. **Try it:** `flutter run -d chrome`, then press **Play online**. Open a second browser window
   (or a phone) to join the room's code.

### Putting the web version online (optional, free)

```sh
flutter build web
firebase deploy --only hosting
```

The game is then at `https://<project-id>.web.app`, so friends need nothing installed. An
invite link (`...web.app/?room=ABC123`) opens straight into that room.

## Free-plan limits

The Spark plan allows 50,000 reads and 20,000 writes per day. A 4-player match is about 300
writes (one per move, plus a few heartbeats), so roughly **60 matches a day** fit for free.
The Firebase console shows usage under *Firestore → Usage*.

## Files

```
lib/online/room.dart            a room: seats, moves, timers, Quick Match timing (pure Dart)
lib/online/online_service.dart  create/join/Quick Match/leave/add bot/start, moves, bots and timeouts
lib/online/room_session.dart    one device's live view of a room (keeps the match replayed)
lib/online/store.dart           storage interface + in-memory version for tests
lib/online/firestore_store.dart the Firestore version, and Firebase start-up
lib/isles_ui/online_play.dart   the Play online menu, the waiting room, then the table
firestore.rules                 security rules (deploy with the Firebase CLI)
test/online/                    room logic and screen tests (no network needed)
tools/firestore_rules_test/     checks the rules in the Firestore emulator (needs Java):
                                  dart run tools/firestore_rules_test/make_fixtures.dart
                                  cd tools/firestore_rules_test && npm install && npm test
```
