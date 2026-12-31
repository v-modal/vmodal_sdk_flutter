# Firebase Auth with your own backend

A minimal, runnable pair that shows how a Flutter app with **Firebase Auth**
gets VModal access **through your backend**, so no VModal key ever ships in the
app.

| Folder | What it is |
| --- | --- |
| [`mobile/`](mobile/README.md) | Flutter app: Firebase email/password sign-in, calls the backend with the Firebase ID token, then connects the VModal SDK with `VModal.connectWithBackend` and runs a search. |
| [`backend/`](backend/README.md) | Python/FastAPI server: verifies the Firebase ID token with the Firebase Admin SDK, looks up the user's allowed VModal collection, and asks VModal for a short-lived scoped token with the server-only `ak_` key. |

This is the concrete version of auth pattern 3 in
[Choose authentication](../../doc/authentication.md) ("developer-backend scoped
connection"). [`06_userlogin_backend_auth`](../06_userlogin_backend_auth/README.md)
is the identity-provider-neutral reference library for the same flow; this
example wires it to a real Firebase project end to end.

## How it works

```mermaid
sequenceDiagram
    participant App as Flutter app (mobile/)
    participant FB as Firebase Auth
    participant BE as Your backend (backend/)
    participant VM as VModal
    App->>FB: Sign in (email/password)
    FB-->>App: Firebase ID token
    App->>BE: GET /me  Authorization: Bearer <Firebase ID token>
    BE->>BE: verify_id_token(): signature, audience, expiry, revocation
    BE-->>App: { uid }
    App->>BE: POST /vmodal/session  {}  (Bearer <Firebase ID token>)
    BE->>BE: verify token again, load policy for uid
    BE->>VM: POST /api/v1/auth/scoped-token  (Bearer ak_ server key)
    VM-->>BE: scoped-token envelope (short-lived JWT + grants)
    BE-->>App: envelope unchanged, Cache-Control: no-store
    App->>VM: search / discover / media with the scoped token
```

What each side keeps:

| Secret | Where it lives | Never goes to |
| --- | --- | --- |
| Firebase ID token | Phone, sent only to your backend | VModal |
| Firebase service account (`service-account.json`) | Backend only | Phone, git |
| VModal server key (`ak_...`) | Backend only | Phone, git, any response |
| VModal scoped token | Phone memory, expires in minutes | Disk, logs |

The phone never chooses the user, collection or stream: `POST /vmodal/session`
accepts only `{}`. The backend derives the user from the verified Firebase
token and the grants from its own `policy.json`. The SDK calls the same
endpoint again to renew, so a revoked Firebase user stops getting tokens.

## Quick start

Prerequisites: the repository's pinned Flutter (`bash install.sh install` from
the SDK root), Python 3.10+, a Firebase project with Email/Password sign-in
enabled, and a VModal project registered for scoped issuance (ask VModal for
your origin, project ID and a registered `ak_` server key).

```bash
# 1. Backend
cd example/backend_firebase_auth/backend
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt
cp .env.example .env              # fill in values; .env is gitignored
cp policy.example.json policy.json # set your collection; gitignored
set -a; source .env; set +a
uvicorn --factory app.main:create_app_from_env --host 0.0.0.0 --port 8080

# 2. Mobile (another terminal)
cd example/backend_firebase_auth/mobile
flutter create --platforms=android,ios . && rm -f test/widget_test.dart
flutterfire configure            # writes lib/firebase_options.dart + native config
flutter pub get
flutter run --dart-define=BACKEND_URL=http://10.0.2.2:8080
```

In the app: create an account or sign in, tap **1. Call backend /me** (shows
the uid the backend verified), **2. Connect VModal through backend**, then
**3. Search my library**.

Details, local Firebase emulator use and troubleshooting are in each folder's
README.

## Tests (offline, no keys needed)

```bash
# Backend: fake Firebase verifier and fake VModal issuer
cd example/backend_firebase_auth/backend && pytest -q

# Mobile: backend client and error classification
cd example/backend_firebase_auth/mobile && flutter test
```

## Do not commit

`service-account.json`, `.env`, `policy.json`, `google-services.json`,
`GoogleService-Info.plist` and a generated `lib/firebase_options.dart`. The
`.gitignore` files in both folders cover all but the last; `git restore
mobile/lib/firebase_options.dart` before committing if you ran
`flutterfire configure`.
