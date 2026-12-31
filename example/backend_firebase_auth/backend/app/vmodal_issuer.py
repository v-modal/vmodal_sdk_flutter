"""Ask VModal for a short-lived scoped token for one verified user.

Only this server holds the registered `ak_` key. The phone receives the
VModal-signed envelope, never the server key and never a Firebase token
forwarded to VModal.
"""
from __future__ import annotations

import re
from datetime import datetime
from typing import Any, Dict, Optional

import httpx

from .policy import Policy

ENVELOPE_FIELDS = {
  "version", "auth_mode", "access_token", "token_type", "expires_in",
  "issued_at", "expires_at", "principal_id", "tenant_id", "project_id",
  "app_user_id", "policy_revision", "delegation_revision", "grants",
}
_JWT = re.compile(r"^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$")
_MAX_RESPONSE_BYTES = 65536


class IssuerUnavailable(Exception):
  """Temporary failure: timeout, network error, 5xx or rate limit."""

  def __init__(self, *, rate_limited: bool = False, retry_after: Optional[int] = None):
    super().__init__("issuer unavailable")
    self.rate_limited = rate_limited
    self.retry_after = retry_after


class IssuerContractRejected(Exception):
  """VModal rejected the request or returned an unexpected envelope."""


def _grant_key(grant: Dict[str, Any]):
  return (grant["grant_id"], grant["collection_id"], grant["stream_name"],
          grant["mode"], tuple(sorted(grant["actions"])), grant["collection_wide"])


def _utc(value: Any) -> datetime:
  if not isinstance(value, str) or not value.endswith("Z"):
    raise IssuerContractRejected()
  return datetime.fromisoformat(value[:-1] + "+00:00")


def check_envelope(data: Any, *, uid: str, policy: Policy, project_id: str,
                   server_key: str) -> Dict[str, Any]:
  try:
    ok = (
      isinstance(data, dict) and set(data) == ENVELOPE_FIELDS
      and data["version"] == 1 and data["auth_mode"] == "developer_backend"
      and data["token_type"] == "Bearer" and data["project_id"] == project_id
      and data["app_user_id"] == uid and data["policy_revision"] == policy.revision
      and isinstance(data["access_token"], str) and len(data["access_token"]) <= 8192
      and _JWT.match(data["access_token"]) and server_key not in data["access_token"]
      and isinstance(data["expires_in"], int) and 60 <= data["expires_in"] <= 900
      and _utc(data["expires_at"]) > _utc(data["issued_at"])
      and isinstance(data["grants"], list)
      and sorted(map(_grant_key, data["grants"])) == sorted(map(_grant_key, policy.grants))
    )
  except (KeyError, TypeError, ValueError) as error:
    raise IssuerContractRejected() from error
  if not ok:
    raise IssuerContractRejected()
  return data


class VmodalIssuer:
  def __init__(self, *, origin: str, server_key: str, project_id: str,
               ttl_seconds: int = 300, client: Optional[httpx.Client] = None,
               timeout_seconds: float = 10.0):
    self._url = origin.rstrip("/") + "/api/v1/auth/scoped-token"
    self._server_key = server_key
    self.project_id = project_id
    self._ttl = ttl_seconds
    # follow_redirects=False: the server key must never follow another origin.
    self._client = client or httpx.Client(timeout=timeout_seconds, follow_redirects=False)

  def issue(self, uid: str, policy: Policy) -> Dict[str, Any]:
    body = {
      "version": 1,
      "project_id": self.project_id,
      "app_user_id": uid,
      "policy_revision": policy.revision,
      "expires_in": self._ttl,
      "grants": policy.grants,
    }
    try:
      response = self._client.post(
        self._url, json=body,
        headers={"Authorization": f"Bearer {self._server_key}"})
    except httpx.HTTPError as error:
      raise IssuerUnavailable() from error

    status = response.status_code
    if status == 429:
      value = response.headers.get("retry-after", "")
      raise IssuerUnavailable(
        rate_limited=True,
        retry_after=min(int(value), 900) if value.isdigit() and len(value) <= 4 else None)
    if status >= 500:
      raise IssuerUnavailable()
    if status != 200 or len(response.content) > _MAX_RESPONSE_BYTES:
      # 3xx/4xx: configuration or contract problem. Never relay its body.
      raise IssuerContractRejected()
    try:
      data = response.json()
    except ValueError as error:
      raise IssuerContractRejected() from error
    return check_envelope(data, uid=uid, policy=policy,
                          project_id=self.project_id, server_key=self._server_key)
