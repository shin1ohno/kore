#!/usr/bin/env python3
"""Validate release secrets without writing any file, or write the private ones.

  release_secrets.py validate     check presence/shape of every secret and the ref
  release_secrets.py materialize  write AuthKey.p8 and the .p12 under $RUNNER_TEMP/kore-release (mode 700)
"""
import base64
import binascii
import os
import sys
from pathlib import Path

REQUIRED = (
    "ASC_KEY_ID",
    "ASC_ISSUER_ID",
    "ASC_KEY_P8",
    "APPLE_TEAM_ID",
    "DEVELOPER_ID_P12_BASE64",
    "DEVELOPER_ID_P12_PASSWORD",
)
DIRECTORY = "kore-release"


def validate(env):
    if env.get("GITHUB_REF") != "refs/heads/main":
        raise ValueError("release runs only from refs/heads/main")
    missing = [n for n in REQUIRED if not env.get(n)]
    if missing:
        raise ValueError("missing secrets: " + ", ".join(missing))
    if "BEGIN PRIVATE KEY" not in env["ASC_KEY_P8"]:
        raise ValueError("ASC_KEY_P8 is not a PEM private key")
    if len(env["APPLE_TEAM_ID"]) != 10 or not env["APPLE_TEAM_ID"].isalnum():
        raise ValueError("APPLE_TEAM_ID must be 10 alphanumeric characters")
    try:
        data = base64.b64decode(env["DEVELOPER_ID_P12_BASE64"], validate=True)
    except binascii.Error as err:
        raise ValueError("DEVELOPER_ID_P12_BASE64 is not valid base64") from err
    if not data:
        raise ValueError("DEVELOPER_ID_P12_BASE64 decodes to nothing")


def materialize(env):
    root = Path(env["RUNNER_TEMP"]) / DIRECTORY
    root.mkdir(mode=0o700, exist_ok=True)
    os.chmod(root, 0o700)
    old = os.umask(0o077)
    try:
        (root / "AuthKey.p8").write_text(env["ASC_KEY_P8"])
        (root / "developer-id.p12").write_bytes(base64.b64decode(env["DEVELOPER_ID_P12_BASE64"]))
    finally:
        os.umask(old)


def main(argv):
    if len(argv) != 2 or argv[1] not in ("validate", "materialize"):
        print(__doc__, file=sys.stderr)
        return 2
    try:
        validate(os.environ)
        if argv[1] == "materialize":
            materialize(os.environ)
    except (ValueError, KeyError) as err:
        print(f"::error::{err}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
