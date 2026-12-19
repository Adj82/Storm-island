# Data protection (India's DPDP Act)

Stormbound Isles is run by Imaginati from India, so the Digital Personal Data Protection Act,
2023 (DPDP Act) and the DPDP Rules, 2025 apply. The Rules were notified on 13 November 2025.
Most duties (notice, consent, security, breach reporting, retention, children, rights) apply
from **13 May 2027**. This note says how the game meets them and what the team must do by
hand. It is not legal advice; have a lawyer read the Terms and Privacy Policy before launch.

## What the game does

| Duty | How |
| --- | --- |
| Notice before consent (Rule 3) | `lib/core/legal.dart`, shown in the app and at `/privacy.html`: each kind of data and its purpose, rights, how to withdraw, how to complain to the Data Protection Board. |
| Consent, clear and recorded | Sign-in is disabled until "I am 18 or older and agree…" is ticked. The profile stores `termsVersion` and `termsAt`. When `legalVersion` changes, signed-in players see the consent screen again before playing. |
| Withdraw as easily as given | Settings, Delete account (also `/delete-account.html`). |
| Right to a summary of data | Settings, Your data: everything stored about the player, copyable. |
| Correction | Settings: name, username, picture. |
| Children (Section 9, Rule 10) | 18+ only. No parental-consent flow exists, so teens must not be let in. If an account is reported as a child's, delete it. |
| Security (Rule 6) | HTTPS, Google sign-in only, Firestore rules (tested in `tools/firestore_rules_test`). |
| Retention (Rule 8) | Accounts: until deleted. Rooms: `expireAt` = created + 400 days, deleted by a Firestore TTL policy (set up below). |
| Contact (Rule 9) | imaginati.appdev@gmail.com, named in the Privacy Policy. |

## Set up once (Adhiraj)

1. Deploy the rules: `firebase deploy --only firestore:rules`.
2. Turn on deletion of old rooms: Firebase console, Firestore, **Time-to-live (TTL)**,
   Create policy, collection group `rooms`, field `expireAt`. Or:
   `gcloud firestore fields ttls update expireAt --collection-group=rooms --enable-ttl --project=storm-island-71f3e`.
   TTL is free on the Spark plan. Rooms made before this change have no `expireAt` and are
   never deleted by it; delete those by hand after a year if you want.
3. Keep Firebase's own logs. Authentication and Firestore usage logs in Google Cloud are kept
   by Google; do not shorten them below one year.

## Grievances and rights requests

Promised in the policy: reply within 7 days, settle within 30 days (the law allows up to 90).

1. Requests come to imaginati.appdev@gmail.com. Check it is the owner: it must come from the
   Google account's email, with the username. Look the user up in Firebase Authentication
   by email.
2. Access: ask them to use Settings, Your data, or send the same information.
   "Who we shared it with": Google Firebase and Vercel, as processors only.
3. Correction: fix the profile in the Firestore console if they cannot.
4. Deletion: delete `profiles/{uid}`, `usernames/{name}`, `users/{uid}` and its
   subcollections, their `friendRequests` and `invites`, then the user in Authentication.
5. Nomination: keep their nominee's name and contact in a private note; act on the
   nominee's request only with proof (for example a death certificate).
6. Keep a short log of each request: date, what was asked, what was done, date closed.

## If there is a breach

A breach is any unauthorised access to, change of, or loss of player data (for example a
rules mistake that let strangers read profiles, or a leaked admin credential).

1. Contain it: fix and deploy the rules, revoke the credential, turn off the feature.
2. **Tell affected players without delay**, in plain words: what happened, when, how big, what
   it may mean for them, what we did, what they can do, and the contact email.
   (Email from imaginati.appdev@gmail.com; also a notice in the game if many are affected.)
3. **Tell the Data Protection Board of India without delay**, with the same description, and
   send a **detailed report within 72 hours** of learning of it: facts, cause, how it was
   found, the people affected, what was done, and how players were told.
   Check the Board's current reporting address on https://www.meity.gov.in at the time.
4. Write down the timeline as you go; the report needs it.

## Not done yet

- The notice is in English only. The Rules ask for it to be readable on its own and the Act
  allows asking for it in any of the 22 scheduled languages; add translations if you get
  players asking for them.
- Data stays with Google (Firebase). The project's Firestore location decides where it is
  stored; the Act allows transfers abroad unless the government restricts a country.
