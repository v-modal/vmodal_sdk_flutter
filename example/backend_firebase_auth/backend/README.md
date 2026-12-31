# Backend: Firebase token verification and VModal scoped sessions

Python 3.10+, [FastAPI](https://fastapi.tiangolo.com/),
[Firebase Admin SDK](https://firebase.google.com/docs/auth/admin/verify-id-tokens)
and `httpx`. Python fits the VModal server stack and the Admin SDK's
`verify_id_token()` does the full token check in one call. If your backend is
Node, the same handoff exists as
[`06_userlogin_backend_auth/developer_backend/session.mjs`](../../06_userlogin_backend_auth/developer_backend/session.mjs).

## Files

| File | Role |
| --- | --- |
| `app/main.py` | Routes and error mapping (`create_app`, `create_app_from_env`) |
| `app/firebase_auth.py` | `FirebaseVerifier`: Bearer header -> verified uid |
| `app/policy.py` | `FilePolicyStore`: uid -> VModal grants + policy revision |
| `app/vmodal_issuer.py` | `VmodalIssuer`: calls `POST /api/v1/auth/scoped-token`, checks the envelope |
| `app/settings.py` | Environment variables |
| `tests/test_api.py` | Offline tests with a fake verifier and a fake VModal issuer |

## Routes

| Route | Auth | Response |
| --- | --- | --- |
| `GET /healthz` | none | `{"ok": true}` |
| `GET /me` | `Authorization: Bearer <Firebase ID token>` | `{"uid": "...", "email": "..."}` |
| `POST /vmodal/session` | same; body must be `{}` | VModal scoped-token envelope, unchanged |

Errors are `{"code": "...", "detail": "..."}` with no upstream details:

| Status | `code` | Meaning for the app |
| --- | --- | --- |
| 400 | `invalid_request` | Body was not `{}` |
| 401 | `identity_rejected` | Missing, expired, revoked or forged Firebase token: sign in again |
| 403 | `access_denied` | Signed in, but `policy.json` gives this uid no access |
| 429 | `rate_limited` | VModal throttled issuance; honour `Retry-After` |
| 502 | `issuer_contract_rejected` | VModal refused the request or returned an unexpected envelope: check configuration |
| 503 | `issuer_unavailable` / `identity_unavailable` | Temporary; retry later |

The mobile app maps these to the SDK's `BackendAuthFailure` values in
[`mobile/lib/backend_client.dart`](../mobile/lib/backend_client.dart).

## Configure

1. **Firebase service account.** Firebase console > Project settings > Service
   accounts > Generate new private key. Save it as `service-account.json` in
   this folder (gitignored) and point `GOOGLE_APPLICATION_CREDENTIALS` at it.
   On Google Cloud (Cloud Run, GKE), drop the file and use the runtime service
   account instead.
2. **VModal.** Set `VMODAL_ORIGIN`, `VMODAL_PROJECT_ID` and
   `VMODAL_SERVER_API_KEY` (a registered `ak_` key allowed to issue scoped
   tokens for that project). See
   [Developer-backend authentication](../../../doc/auth_user_backend_mode.md).
3. **Policy.** Copy `policy.example.json` to `policy.json`. `users` maps a
   Firebase uid to its grants; `default` (optional) applies to every other
   signed-in user. Remove `default` to deny unknown users. Each grant needs
   exactly `grant_id`, `collection_id`, `stream_name`, `mode`
   (`img_file`, `vid_file` or `vid_stream_day`), `actions` (any of
   `discover`, `search`, `media`) and `collection_wide`. The file is re-read on
   every request, and its revision changes whenever the grants change, so the
   app's next renewal picks up edits.

All variables are listed in [`.env.example`](.env.example).

## Run

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt
set -a; source .env; set +a
uvicorn --factory app.main:create_app_from_env --host 0.0.0.0 --port 8080
```

Check it:

```bash
curl localhost:8080/healthz
curl -i localhost:8080/me                        # 401 identity_rejected
curl -i localhost:8080/me -H "Authorization: Bearer $FIREBASE_ID_TOKEN"
curl -i -X POST localhost:8080/vmodal/session -d '{}' \
  -H "Authorization: Bearer $FIREBASE_ID_TOKEN"
```

To get a real `$FIREBASE_ID_TOKEN` without the app, call the Firebase Auth
REST API `accounts:signInWithPassword` with your Web API key and read
`idToken` from the response.

### Local Firebase Auth emulator (no service account)

```bash
firebase emulators:start --only auth --project demo-vmodal
export FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 FIREBASE_PROJECT_ID=demo-vmodal
```

With `FIREBASE_AUTH_EMULATOR_HOST` set, the Admin SDK verifies emulator tokens
and needs no `GOOGLE_APPLICATION_CREDENTIALS`. Point the app at the emulator
with `FirebaseAuth.instance.useAuthEmulator(...)` if you use it there too.
Never set this variable in production.

## Test

```bash
pytest -q
```

The tests cover: missing/forged tokens, the uid coming only from the verified
token, the phone being unable to pick a user or grants, policy denial, policy
revision changes, VModal 429/5xx/4xx/redirect/bad JSON, envelopes for the
wrong user or grants, and the server key never appearing in a response.

## Production notes

- Serve over HTTPS only.
- `verify_id_token(..., check_revoked=True)` makes one Firebase call per
  request; drop `check_revoked` if you accept up to one hour of revocation lag.
- Replace `FilePolicyStore` with your database; keep the same
  `resolve(uid) -> Policy` shape.
- Keep the `ak_` key in a secret manager, not in `.env`.
