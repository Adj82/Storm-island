# Accounts and friends

Players must sign in with Google and pick a username before they can play anything (the
sign-in screen stands in front of the whole game: `SignInGate` in lib/core/app.dart). Online
play still uses the same Firebase user, so rooms work as before.

- **Profile**: a name to show at the table, a unique username (3 to 16 lowercase letters,
  numbers or `_`), the Google photo, and a record of online matches played and won.
- **Friends**: search by username, send a request, accept or decline, remove. Friends show
  as online when their game was open in the last 3 minutes.
- **Invites**: "Play" next to a friend makes a private room and invites them. In a private
  room, "Invite friends" sends the room to any friend. An invite pops up wherever the friend
  is in the game, with a Join button, and stays on their account screen for 30 minutes.
- **Rank**: a title from online wins (Castaway, Deckhand 1, Navigator 3, Captain 7,
  Commodore 15, Admiral 30, Storm Lord 60), with a bar to the next one.
- **Emblem**: show one of 8 emblems instead of the Google photo (tap your picture).
- **Matches**: the last 20 online matches, won or lost, who was there, and the current streak.
- **Played with lately**: signed-in players from those matches, with an Add button.
- **Add-me link**: `?add=username` opens the game and offers to add that player.
- **Settings**: name, username, emblem, sound, the add-me link, sign out, delete the account
  and everything it wrote.

The home screen's top-right button opens it, with a badge for waiting requests and invites.

## How it is stored (free Spark plan, no Cloud Functions)

| Firestore path | What | Who writes it |
| --- | --- | --- |
| `profiles/{uid}` | name, username, photo, played, won, lastSeen | its owner |
| `usernames/{name}` | `{uid}`, so each username has one owner | its owner |
| `friendRequests/{from}_{to}` | a pending request | the sender; either side deletes |
| `users/{uid}/friends/{other}` | `{since}` | both sides at once, when the receiver accepts |
| `users/{uid}/matches/{room}` | won, when, players' names, other players' uids; each counts once | its owner |
| `invites/{from}_{to}` | a room code for a friend | the sender, to friends only |

The rules in `firestore.rules` check all of this, including that guests cannot read or write
any of it, that a friendship can only be written by the person who received the request, that
the names and photo on a request or invite are the sender's real ones, that a profile photo is
a Google one, and that each account holds one username at a time.

A match only counts with its record: the profile's `played`/`won` go up by one only together
with a new `users/{uid}/matches/{room}` (named in the profile's `lastMatch`), and that record
is only allowed for a finished room the player sat in to the end, with `won` matching the
room's winner. Records can only be deleted with the whole account. A modified app could still
fake a whole room to win in, so ranks are hard to fake, not impossible.

Signing in with Google upgrades a guest's account in place (same uid), so a room seat the
guest already had stays theirs. If that Google account already has an account here, the game
switches to it instead.

Code: `lib/account/` (models, store, the `Accounts` state), `lib/isles_ui/account_screen.dart`.
Tests: `test/account/accounts_test.dart`, and the rules in
`tools/firestore_rules_test/accounts.mjs` (`npm test` there runs both rules tests on the
emulator).

## Setting it up (once, in the Firebase console)

1. **Turn on Google sign-in.** Firebase console, project `storm-island-71f3e` >
   Authentication > Sign-in method > Add new provider > Google > Enable. Pick your email as
   the support email, then Save.
2. **Allow the website.** Authentication > Settings > Authorized domains > Add domain:
   `stormisland.vercel.app`. (`localhost` is there already, for `flutter run -d chrome`.)
3. **Deploy the rules**, from the repo folder on your PC:

   ```
   firebase deploy --only firestore:rules
   ```

   Without this step sign-in works but saving a profile fails with "The server refused
   that change."
4. **Android only** (skip if you only use the website). Google sign-in in the app needs your
   PC's signing key registered:
   - In the repo, run `cd android` then `.\gradlew signingReport`, and copy the `SHA1` line of
     the `debug` variant.
   - Firebase console > Project settings > Your apps > the Android app > Add fingerprint,
     paste it, Save.
   - Download `google-services.json` again from the same page and replace
     `android/app/google-services.json` (or run `flutterfire configure` again).

No indexes need creating: every query uses one field.
