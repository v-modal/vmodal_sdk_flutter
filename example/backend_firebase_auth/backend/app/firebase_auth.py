"""Verify the Firebase ID token that the mobile app sends as a Bearer token."""
from __future__ import annotations

import os
from dataclasses import dataclass
from typing import Callable, Optional

import firebase_admin
from firebase_admin import auth


class IdentityRejected(Exception):
  """Missing, malformed, expired, revoked or otherwise invalid identity."""


class IdentityUnavailable(Exception):
  """Firebase could not be reached to check the token (temporary)."""


@dataclass(frozen=True)
class Identity:
  uid: str
  email: Optional[str] = None


TokenVerifier = Callable[[str], Identity]


def bearer_token(authorization: Optional[str]) -> str:
  """Extract the token from an `Authorization: Bearer <token>` header."""
  scheme, _, token = (authorization or "").partition(" ")
  token = token.strip()
  if scheme.lower() != "bearer" or not token or len(token) > 8192:
    raise IdentityRejected()
  return token


class FirebaseVerifier:
  """Checks signature, audience, issuer, expiry and (optionally) revocation.

  Credentials come from GOOGLE_APPLICATION_CREDENTIALS. When
  FIREBASE_AUTH_EMULATOR_HOST is set, firebase-admin talks to the local Auth
  emulator instead, so no service account is needed for local testing.
  """

  def __init__(self, project_id: str, check_revoked: bool = True):
    try:
      self._app = firebase_admin.get_app()
    except ValueError:
      self._app = firebase_admin.initialize_app(options={"projectId": project_id})
    if not os.environ.get("FIREBASE_AUTH_EMULATOR_HOST"):
      # Fail at startup, not on the first request, when no service account
      # (GOOGLE_APPLICATION_CREDENTIALS) or other Google credentials exist.
      self._app.credential.get_credential()
    self._check_revoked = check_revoked

  def __call__(self, id_token: str) -> Identity:
    try:
      claims = auth.verify_id_token(
        id_token, app=self._app, check_revoked=self._check_revoked)
    except auth.CertificateFetchError as error:
      raise IdentityUnavailable() from error
    except (ValueError, auth.InvalidIdTokenError, auth.UserDisabledError) as error:
      # Expired/Revoked token errors are subclasses of InvalidIdTokenError.
      raise IdentityRejected() from error
    uid = claims.get("uid") or claims.get("sub")
    if not isinstance(uid, str) or not uid:
      raise IdentityRejected()
    email = claims.get("email")
    return Identity(uid=uid, email=email if isinstance(email, str) else None)
