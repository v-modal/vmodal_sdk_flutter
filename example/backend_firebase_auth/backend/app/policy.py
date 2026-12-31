"""Server-owned policy: which VModal grants each verified Firebase user gets.

The phone never chooses a user, collection or stream. This minimal store reads
a JSON file on every request so policy edits apply at the next renewal. Replace
it with your database in a real app.
"""
from __future__ import annotations

import hashlib
import json
import re
from dataclasses import dataclass
from typing import Any, Dict, List

_SELECTOR = re.compile(r"^[A-Za-z0-9_]{1,80}$")
_MODES = {"img_file", "vid_file", "vid_stream_day"}
# The initial scoped deployment issues read actions only.
_ACTIONS = {"discover", "search", "media"}
_GRANT_FIELDS = {"grant_id", "collection_id", "stream_name", "mode", "actions", "collection_wide"}


class AccessDenied(Exception):
  """The verified user has no enabled VModal access."""


@dataclass(frozen=True)
class Policy:
  revision: str
  grants: List[Dict[str, Any]]


def _check_grants(grants: Any) -> List[Dict[str, Any]]:
  if not isinstance(grants, list) or not 1 <= len(grants) <= 16:
    raise ValueError("policy needs 1 to 16 grants")
  seen = set()
  for grant in grants:
    if not isinstance(grant, dict) or set(grant) != _GRANT_FIELDS:
      raise ValueError("grant fields must be exactly " + ", ".join(sorted(_GRANT_FIELDS)))
    for key in ("grant_id", "collection_id", "stream_name"):
      if not isinstance(grant[key], str) or not _SELECTOR.match(grant[key]):
        raise ValueError(f"{key} must match [A-Za-z0-9_]{{1,80}}")
    if grant["mode"] not in _MODES:
      raise ValueError("mode must be one of " + ", ".join(sorted(_MODES)))
    actions = grant["actions"]
    if (not isinstance(actions, list) or not actions or len(set(actions)) != len(actions)
        or not set(actions) <= _ACTIONS):
      raise ValueError("actions must be a non-empty subset of " + ", ".join(sorted(_ACTIONS)))
    if not isinstance(grant["collection_wide"], bool):
      raise ValueError("collection_wide must be true or false")
    if grant["grant_id"] in seen:
      raise ValueError("duplicate grant_id")
    seen.add(grant["grant_id"])
  return grants


def revision_for(grants: List[Dict[str, Any]]) -> str:
  """Stable revision: changes whenever the effective grants change."""
  canonical = json.dumps(
    sorted((dict(g, actions=sorted(g["actions"])) for g in grants),
           key=lambda g: g["grant_id"]),
    sort_keys=True, separators=(",", ":"))
  return "p_" + hashlib.sha256(canonical.encode()).hexdigest()[:24]


class FilePolicyStore:
  def __init__(self, path: str):
    self._path = path

  def resolve(self, uid: str) -> Policy:
    with open(self._path, encoding="utf-8") as handle:
      data = json.load(handle)
    entry = (data.get("users") or {}).get(uid) or data.get("default")
    if not isinstance(entry, dict) or entry.get("enabled", True) is not True:
      raise AccessDenied()
    grants = _check_grants(entry.get("grants"))
    return Policy(revision=revision_for(grants), grants=grants)
