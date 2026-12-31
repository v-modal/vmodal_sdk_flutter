"""Server configuration read from environment variables (see .env.example)."""
from __future__ import annotations

import os
from dataclasses import dataclass


@dataclass(frozen=True)
class Settings:
  firebase_project_id: str
  vmodal_origin: str
  vmodal_server_api_key: str
  vmodal_project_id: str
  vmodal_token_ttl_seconds: int
  policy_file: str

  @classmethod
  def from_env(cls) -> "Settings":
    def required(name: str) -> str:
      value = os.environ.get(name, "").strip()
      if not value:
        raise RuntimeError(f"Missing required environment variable {name}")
      return value

    ttl = int(os.environ.get("VMODAL_TOKEN_TTL_SECONDS", "300"))
    if not 60 <= ttl <= 900:
      raise RuntimeError("VMODAL_TOKEN_TTL_SECONDS must be between 60 and 900")
    key = required("VMODAL_SERVER_API_KEY")
    if not key.startswith("ak_"):
      raise RuntimeError("VMODAL_SERVER_API_KEY must be a registered ak_ server key")
    return cls(
      firebase_project_id=required("FIREBASE_PROJECT_ID"),
      vmodal_origin=required("VMODAL_ORIGIN"),
      vmodal_server_api_key=key,
      vmodal_project_id=required("VMODAL_PROJECT_ID"),
      vmodal_token_ttl_seconds=ttl,
      policy_file=os.environ.get("POLICY_FILE", "./policy.json"),
    )
