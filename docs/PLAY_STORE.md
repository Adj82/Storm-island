# Publishing on Google Play

What is ready in the repo, and the steps only the owner can take. The game's Play id is
`com.stormbound.isles` (it can never change once published).

## In the repo

- Release builds are signed with the upload key named in `android/key.properties` (never
  committed). Without that file a release build quietly falls back to the debug key (Flutter
  hides Gradle's warning), and Google Play refuses debug-signed bundles. Check the signer
  before uploading: `keytool -printcert -jarfile build\app\outputs\bundle\release\app-release.aab`
  must not say "CN=Android Debug".
- Target SDK 36 (Android 16), as Google Play requires since 31 August 2026. Minimum Android 7.
- No plain-text (HTTP) connections. Permissions: internet and network state, plus what the
  Google sign-in library adds (biometric prompt, Google services).
- Privacy policy and Terms: `web/privacy.html` and `web/terms.html`, served at
  https://stormisland.vercel.app/privacy.html and /terms.html. They are made from
  `lib/core/legal.dart` (the same text the app shows) by `dart run tools/legal/make_pages.dart`.
  Players tick "I agree" before they can sign in. Contact: imaginati.appdev@gmail.com (use it as
  the Play Console contact email too).
- Account deletion: in the app (account → Settings → Delete account), and the web page
  `web/delete-account.html` at https://stormisland.vercel.app/delete-account.html.
- Version: `version:` in `pubspec.yaml` (`0.1.0+1` = name 0.1.0, code 1). Raise the number
  after `+` for every upload.

## 1. Make the upload key (once, on your PC)

```bat
keytool -genkey -v -keystore %USERPROFILE%\upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Back up the `.jks` file and its password somewhere safe (a password manager). If you lose
them you need Google's help to reset the upload key. Never commit them or paste them in chat.

Then create `android/key.properties` (it is in `.gitignore`):

```properties
storePassword=<the password you chose>
keyPassword=<the password you chose>
keyAlias=upload
storeFile=C:/Users/<you>/upload-keystore.jks
```

## 2. Build the bundle

```bat
flutter build appbundle --release
```

The file is `build\app\outputs\bundle\release\app-release.aab`.

## 3. Google sign-in on Play installs

Google Play re-signs the app with its own key, so Firebase must know both fingerprints:

1. Upload key: `keytool -list -v -keystore %USERPROFILE%\upload-keystore.jks -alias upload`
   gives SHA-1 and SHA-256.
2. After the first upload: Play Console → your app → *Test and release → App integrity → App
   signing* shows the app signing key's SHA-1 and SHA-256.
3. Firebase console → Project settings → the Android app → *Add fingerprint* for all four.
4. Download `google-services.json` again into `android/app/` and commit it.

## 4. Firebase and Google Cloud console

- Deploy the rules: `firebase deploy --only firestore:rules` (at a quiet moment, see
  docs/ONLINE.md).
- Authentication → Sign-in method: Google on, **Anonymous off**.
- Authentication → Settings → Authorized domains: only `localhost`, the Firebase domains and
  `stormisland.vercel.app`.
- App Check: register the Android app with Play Integrity and the web app with reCAPTCHA
  Enterprise, watch the metrics for a week, then enforce it for Firestore. (The app needs the
  `firebase_app_check` package for this; not added yet.)
- Google Cloud console → APIs & Services → Credentials: restrict the Android API key to
  package `com.stormbound.isles` with the SHA-1 fingerprints, and the browser key to the
  `https://stormisland.vercel.app/*` referrer.

## 5. Play Console

- Create the app (game, free). Turn on Play App Signing (the default).
- Store listing: short and full description, 512×512 icon, 1024×500 feature graphic, at
  least 2 phone screenshots.
- App content: privacy policy URL (above); ads: none; target audience 18 and over (the Terms say 18+, for India's DPDP Act); content rating
  questionnaire; data safety (below); account deletion URL (above).
- New personal developer accounts must run a closed test with at least 12 testers for 14
  days before they can publish to everyone.

### Data safety answers

- Collected: name, email address, user ids (account), photos (Google profile picture), app
  interactions (matches, moves, quick chat from a fixed list), other user-generated content
  (username). All are for app functionality and account management. None is shared with
  third parties; none is used for ads or analytics.
- Encrypted in transit: yes.
- Users can ask for deletion: yes (in the app, and the web page above).
