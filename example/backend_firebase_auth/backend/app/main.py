"""FastAPI app.

Run with:  uvicorn --factory app.main:create_app_from_env --port 8080

Routes (all JSON, all `Cache-Control: no-store`):
  GET  /healthz         no auth
  GET  /me              Firebase ID token required; returns the verified uid
  POST /vmodal/session  Firebase ID token required; body must be {}; returns
                        a VModal scoped-token envelope for that uid
"""
from __future__ import annotations

import json
from typing import Optional

from fastapi import FastAPI, Header, Request
from fastapi.responses import JSONResponse
from starlette.concurrency import run_in_threadpool

from .firebase_auth import (FirebaseVerifier, IdentityRejected,
                            IdentityUnavailable, TokenVerifier, bearer_token)
from .policy import AccessDenied, FilePolicyStore
from .settings import Settings
from .vmodal_issuer import IssuerContractRejected, IssuerUnavailable, VmodalIssuer

_NO_STORE = {"Cache-Control": "no-store", "Pragma": "no-cache"}


def _json(status: int, content: dict, extra: Optional[dict] = None) -> JSONResponse:
  return JSONResponse(content, status_code=status, headers={**_NO_STORE, **(extra or {})})


def _error(status: int, code: str, extra: Optional[dict] = None) -> JSONResponse:
  # Safe machine codes only: no Firebase/VModal bodies, tokens or keys.
  return _json(status, {"code": code, "detail": code}, extra)


def create_app(*, verify_token: TokenVerifier, policy_store, issuer: VmodalIssuer) -> FastAPI:
  app = FastAPI(title="VModal Firebase auth example backend")

  @app.exception_handler(IdentityRejected)
  def _identity_rejected(_request, _error_):
    return _error(401, "identity_rejected", {"WWW-Authenticate": "Bearer"})

  @app.exception_handler(IdentityUnavailable)
  def _identity_unavailable(_request, _error_):
    return _error(503, "identity_unavailable")

  @app.get("/healthz")
  def healthz():
    return _json(200, {"ok": True})

  @app.get("/me")
  def me(authorization: Optional[str] = Header(default=None)):
    identity = verify_token(bearer_token(authorization))
    return _json(200, {"uid": identity.uid, "email": identity.email})

  @app.post("/vmodal/session")
  async def vmodal_session(request: Request,
                           authorization: Optional[str] = Header(default=None)):
    # Verify identity first so an anonymous caller learns nothing else.
    token = bearer_token(authorization)
    # firebase-admin and the issuer client are blocking: run them off the loop.
    identity = await run_in_threadpool(verify_token, token)

    # The phone selects nothing: no user id, project, collection or grant.
    raw = await request.body()
    try:
      if len(raw) > 4096 or (raw.strip() and json.loads(raw) != {}):
        return _error(400, "invalid_request")
    except ValueError:
      return _error(400, "invalid_request")

    try:
      policy = await run_in_threadpool(policy_store.resolve, identity.uid)
      envelope = await run_in_threadpool(issuer.issue, identity.uid, policy)
    except AccessDenied:
      return _error(403, "access_denied")
    except IssuerUnavailable as error:
      if error.rate_limited:
        extra = {"Retry-After": str(error.retry_after)} if error.retry_after is not None else None
        return _error(429, "rate_limited", extra)
      return _error(503, "issuer_unavailable")
    except IssuerContractRejected:
      return _error(502, "issuer_contract_rejected")
    return _json(200, envelope)

  return app


def create_app_from_env() -> FastAPI:
  settings = Settings.from_env()
  return create_app(
    verify_token=FirebaseVerifier(settings.firebase_project_id),
    policy_store=FilePolicyStore(settings.policy_file),
    issuer=VmodalIssuer(
      origin=settings.vmodal_origin,
      server_key=settings.vmodal_server_api_key,
      project_id=settings.vmodal_project_id,
      ttl_seconds=settings.vmodal_token_ttl_seconds,
    ),
  )
