# Mobile: Flutter app with Firebase Auth and backend-issued VModal access

Signs in with Firebase, proves the backend can verify that sign-in (`GET /me`),
then connects the VModal SDK with a scoped token from `POST /vmodal/session`.

| File | Role |
| --- | --- |
| `lib/main.dart` | Sign-in page and home page (call backend, connect, search, sign out) |
| `lib/backend_client.dart` | Sends the Firebase ID token to the backend; maps backend errors to `BackendAuthException` |
| `lib/config.dart` | `--dart-define` settings |
| `lib/firebase_options.dart` | Placeholder replaced by `flutterfire configure` |
| `test/backend_client_test.dart` | Offline tests with a mock HTTP client |

The SDK side is three calls:

```dart
final connection = await VModal.connectWithBackend(
  expectedAppUserId: user.uid,                  // Firebase uid
  expectedProjectId: AppConfig.vmodalProjectId, // backend's VMODAL_PROJECT_ID
  loadToken: backend.createVmodalSession,       // POST /vmodal/session
);
final results = await connection.scope('my_library').search('a cyclist');
await connection.close(); // before FirebaseAuth.instance.signOut()
```

## Set up

From the SDK root, install the pinned Flutter once with `bash install.sh
install`, then put `$(bash install.sh flutter_bin)` on your `PATH` or call it
directly.

```bash
cd example/backend_firebase_auth/mobile

# Platform folders are not committed; generate them (keeps lib/ as is).
flutter create --platforms=android,ios . && rm -f test/widget_test.dart

# Connect your Firebase project (needs the Firebase CLI and
# `dart pub global activate flutterfire_cli`). Pick Android and iOS.
flutterfire configure

flutter pub get
```

In the Firebase console, enable **Authentication > Sign-in method >
Email/Password**.

If the iOS build complains about the deployment target, set
`platform :ios, '15.0'` in `ios/Podfile` and the same minimum in Xcode.

## Run

Start the [backend](../backend/README.md) first, then:

```bash
# Android emulator: 10.0.2.2 reaches your computer
flutter run --dart-define=BACKEND_URL=http://10.0.2.2:8080

# iOS simulator
flutter run --dart-define=BACKEND_URL=http://127.0.0.1:8080

# Real Android device over USB
adb reverse tcp:8080 tcp:8080
flutter run --dart-define=BACKEND_URL=http://127.0.0.1:8080
```

Other defines: `VMODAL_PROJECT_ID` (default `framebase`), `VMODAL_GRANT_ID`
(default `my_library`, a `grant_id` from the backend's `policy.json`) and
`VMODAL_BASE_URL` (optional gateway override).

What you should see in the log list on the home page:

1. `Backend verified Firebase uid ...`
2. `VModal connected: N allowed collection(s)`
3. `K result(s): file names...`

Common failures: `identity_rejected` (backend can't verify the token: check
`FIREBASE_PROJECT_ID` matches the app's project), `access_denied` (no entry for
this uid in `policy.json` and no `default`), `invalidResponse` (VModal refused
issuance: check the backend's VModal settings).

## Test

```bash
flutter test
```

## Not committed

`android/`, `ios/`, `google-services.json`, `GoogleService-Info.plist` and
`firebase.json` are gitignored. `flutterfire configure` overwrites
`lib/firebase_options.dart`; run `git restore lib/firebase_options.dart`
before committing so your project's config stays local.
