"""Offline tests: fake Firebase verifier and fake VModal issuer, no network."""
import json
from datetime import datetime, timedelta, timezone

import httpx
import pytest
from fastapi.testclient import TestClient

from app import firebase_auth
from app.firebase_auth import FirebaseVerifier, Identity, IdentityRejected
from app.main import create_app
from app.policy import FilePolicyStore
from app.vmodal_issuer import VmodalIssuer

SERVER_KEY = "ak_test_server_key_never_leaves_backend"
GRANT = {
  "grant_id": "my_library", "collection_id": "library_a", "stream_name": "street",
  "mode": "vid_file", "actions": ["discover", "search"], "collection_wide": False,
}
USERS = {"good-token-a": "uid_a", "good-token-b": "uid_b"}


def fake_verify(token: str) -> Identity:
  if token not in USERS:
    raise IdentityRejected()
  return Identity(uid=USERS[token], email=f"{USERS[token]}@example.com")


def envelope_for(body: dict, **override) -> dict:
  now = datetime.now(timezone.utc).replace(microsecond=0)
  data = {
    "version": 1, "auth_mode": "developer_backend", "token_type": "Bearer",
    "access_token": "eyJhbGciOiJSUzI1NiJ9.eyJzdWIiOiJ4In0.c2ln",
    "expires_in": body["expires_in"],
    "issued_at": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
    "expires_at": (now + timedelta(seconds=body["expires_in"])).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "principal_id": "principal_1", "tenant_id": "tenant_1",
    "project_id": body["project_id"], "app_user_id": body["app_user_id"],
    "policy_revision": body["policy_revision"], "delegation_revision": 1,
    "grants": body["grants"],
  }
  data.update(override)
  return data


class FakeIssuer:
  """Records what the backend sent to VModal and replies with `respond`."""

  def __init__(self):
    self.requests = []
    self.respond = lambda body: httpx.Response(200, json=envelope_for(body))

  def __call__(self, request: httpx.Request) -> httpx.Response:
    self.requests.append(request)
    return self.respond(json.loads(request.content))


@pytest.fixture
def policy_file(tmp_path):
  path = tmp_path / "policy.json"
  path.write_text(json.dumps({"users": {"uid_a": {"grants": [GRANT]}}}))
  return path


@pytest.fixture
def issuer():
  return FakeIssuer()


@pytest.fixture
def client(policy_file, issuer):
  app = create_app(
    verify_token=fake_verify,
    policy_store=FilePolicyStore(str(policy_file)),
    issuer=VmodalIssuer(
      origin="https://vmodal.test", server_key=SERVER_KEY, project_id="framebase",
      client=httpx.Client(transport=httpx.MockTransport(issuer))),
  )
  return TestClient(app)


def session(client, token="good-token-a", body="{}"):
  return client.post("/vmodal/session", content=body,
                     headers={"Authorization": f"Bearer {token}",
                              "Content-Type": "application/json"})


def test_healthz(client):
  assert client.get("/healthz").json() == {"ok": True}


@pytest.mark.parametrize("headers", [{}, {"Authorization": "Bearer nope"},
                                     {"Authorization": "Basic good-token-a"}])
def test_me_requires_a_valid_firebase_token(client, headers):
  response = client.get("/me", headers=headers)
  assert response.status_code == 401
  assert response.json()["code"] == "identity_rejected"


def test_me_returns_the_verified_uid(client):
  response = client.get("/me", headers={"Authorization": "Bearer good-token-a"})
  assert response.status_code == 200
  assert response.json() == {"uid": "uid_a", "email": "uid_a@example.com"}
  assert response.headers["cache-control"] == "no-store"


def test_session_returns_vmodal_envelope_for_verified_user(client, issuer):
  response = session(client)
  assert response.status_code == 200
  assert response.headers["cache-control"] == "no-store"
  data = response.json()
  assert data["app_user_id"] == "uid_a"
  assert data["grants"] == [GRANT]
  assert SERVER_KEY not in response.text

  [sent] = issuer.requests
  assert str(sent.url) == "https://vmodal.test/api/v1/auth/scoped-token"
  assert sent.headers["authorization"] == f"Bearer {SERVER_KEY}"
  body = json.loads(sent.content)
  assert body["app_user_id"] == "uid_a"
  assert body["project_id"] == "framebase"
  assert body["grants"] == [GRANT]
  # The Firebase ID token is never forwarded to VModal.
  assert "good-token-a" not in sent.content.decode()


def test_session_rejects_missing_identity_before_calling_vmodal(client, issuer):
  assert session(client, token="forged").status_code == 401
  assert issuer.requests == []


def test_phone_cannot_choose_user_or_grants(client, issuer):
  response = session(client, body=json.dumps({"app_user_id": "uid_b"}))
  assert response.status_code == 400
  assert issuer.requests == []


def test_user_without_policy_is_denied(client, issuer):
  response = session(client, token="good-token-b")
  assert response.status_code == 403
  assert response.json()["code"] == "access_denied"
  assert issuer.requests == []


def test_policy_change_changes_revision(client, issuer, policy_file):
  first = session(client).json()["policy_revision"]
  changed = dict(GRANT, actions=["discover", "search", "media"])
  policy_file.write_text(json.dumps({"users": {"uid_a": {"grants": [changed]}}}))
  second = session(client).json()["policy_revision"]
  assert first != second


@pytest.mark.parametrize("reply,status,code", [
  (lambda b: httpx.Response(429, headers={"Retry-After": "7"}), 429, "rate_limited"),
  (lambda b: httpx.Response(503, text="upstream detail"), 503, "issuer_unavailable"),
  (lambda b: httpx.Response(403, json={"detail": "secret detail"}), 502, "issuer_contract_rejected"),
  (lambda b: httpx.Response(302, headers={"Location": "https://evil.test/"}), 502,
   "issuer_contract_rejected"),
  (lambda b: httpx.Response(200, text="not json"), 502, "issuer_contract_rejected"),
  (lambda b: httpx.Response(200, json=envelope_for(b, app_user_id="uid_b")), 502,
   "issuer_contract_rejected"),
  (lambda b: httpx.Response(200, json=envelope_for(b, access_token=SERVER_KEY)), 502,
   "issuer_contract_rejected"),
  (lambda b: httpx.Response(200, json=envelope_for(b, grants=[dict(GRANT, collection_id="other")])),
   502, "issuer_contract_rejected"),
])
def test_issuer_failures_are_classified_without_leaking(client, issuer, reply, status, code):
  issuer.respond = reply
  response = session(client)
  assert response.status_code == status
  assert response.json() == {"code": code, "detail": code}
  assert "detail\": \"secret" not in response.text
  assert SERVER_KEY not in response.text
  if status == 429:
    assert response.headers["retry-after"] == "7"


def test_issuer_network_error_is_temporary(client, issuer):
  def fail(_body):
    raise httpx.ConnectError("down")
  issuer.respond = fail
  assert session(client).status_code == 503


@pytest.mark.parametrize("error", [
  firebase_auth.auth.InvalidIdTokenError("bad"),
  firebase_auth.auth.ExpiredIdTokenError("expired", cause=None),
  firebase_auth.auth.RevokedIdTokenError("revoked"),
  ValueError("malformed"),
])
def test_firebase_verifier_maps_errors_to_identity_rejected(monkeypatch, error):
  monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
  def raise_error(*_args, **_kwargs):
    raise error
  monkeypatch.setattr(firebase_auth.auth, "verify_id_token", raise_error)
  with pytest.raises(IdentityRejected):
    FirebaseVerifier("demo-project")("token")


def test_firebase_verifier_returns_uid(monkeypatch):
  monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:9099")
  monkeypatch.setattr(firebase_auth.auth, "verify_id_token",
                      lambda *_a, **_k: {"uid": "uid_a", "email": "a@example.com"})
  assert FirebaseVerifier("demo-project")("token") == Identity("uid_a", "a@example.com")


def test_firebase_verifier_fails_fast_without_credentials(monkeypatch, tmp_path):
  monkeypatch.delenv("FIREBASE_AUTH_EMULATOR_HOST", raising=False)
  monkeypatch.setenv("GOOGLE_APPLICATION_CREDENTIALS", str(tmp_path / "missing.json"))
  with pytest.raises(Exception):
    FirebaseVerifier("demo-project")
