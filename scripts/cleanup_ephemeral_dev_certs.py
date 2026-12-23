#!/usr/bin/env python3
"""
Revokes orphaned ephemeral 'Created via API' Apple Development certificates on
App Store Connect before headless CI `xcodebuild archive` runs.

Uses only Python stdlib + macOS built-in `openssl` (zero pip dependencies).
Never touches Distribution certificates or locally created user certificates.
"""

import base64
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def der_to_raw_ecdsa(der: bytes, size: int = 32) -> bytes:
    """Convert ASN.1 DER ECDSA signature (SEQUENCE { INTEGER r, INTEGER s }) to raw r||s."""
    if len(der) < 8 or der[0] != 0x30:
        raise ValueError("Invalid DER signature header")
    idx = 2
    if der[1] & 0x80:
        idx += der[1] & 0x7F
    if der[idx] != 0x02:
        raise ValueError("Expected INTEGER for r")
    r_len = der[idx + 1]
    r_bytes = der[idx + 2 : idx + 2 + r_len]
    idx = idx + 2 + r_len
    if der[idx] != 0x02:
        raise ValueError("Expected INTEGER for s")
    s_len = der[idx + 1]
    s_bytes = der[idx + 2 : idx + 2 + s_len]

    r = int.from_bytes(r_bytes, "big").to_bytes(size, "big")
    s = int.from_bytes(s_bytes, "big").to_bytes(size, "big")
    return r + s


def make_asc_jwt(key_id: str, issuer_id: str, key_file: str) -> str:
    now = int(time.time())
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    payload = {
        "iss": issuer_id,
        "iat": now - 10,
        "exp": now + 300,
        "aud": "appstoreconnect-v1",
    }
    signing_input = (
        b64url(json.dumps(header, separators=(",", ":")).encode("utf-8"))
        + "."
        + b64url(json.dumps(payload, separators=(",", ":")).encode("utf-8"))
    ).encode("ascii")

    proc = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", key_file],
        input=signing_input,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=True,
    )
    raw_sig = der_to_raw_ecdsa(proc.stdout, 32)
    return signing_input.decode("ascii") + "." + b64url(raw_sig)


def asc_request(method: str, url: str, token: str):
    req = urllib.request.Request(
        url,
        method=method,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        body = resp.read()
        return resp.status, json.loads(body.decode("utf-8")) if body else {}


def main() -> int:
    key_id = os.environ.get("ASC_KEY_ID", "").strip()
    issuer_id = os.environ.get("ASC_ISSUER_ID", "").strip()
    key_file = os.environ.get("KEY_FILE", "").strip()

    if not key_id or not issuer_id or not key_file or not os.path.isfile(key_file):
        print("[cert-cleanup] Missing ASC env vars or key file; skipping.")
        return 0

    try:
        token = make_asc_jwt(key_id, issuer_id, key_file)
        list_url = "https://api.appstoreconnect.apple.com/v1/certificates?filter[certificateType]=DEVELOPMENT,IOS_DEVELOPMENT&limit=50"
        _, data = asc_request("GET", list_url, token)
        certs = data.get("data", [])
        revoked = 0
        for cert in certs:
            cid = cert.get("id", "")
            attrs = cert.get("attributes") or {}
            ctype = str(attrs.get("certificateType") or "").upper()
            name = str(attrs.get("name") or "")
            display = str(attrs.get("displayName") or "")
            combined = f"{name} {display}".lower()
            if ctype in ("DEVELOPMENT", "IOS_DEVELOPMENT") and "created via api" in combined:
                del_url = f"https://api.appstoreconnect.apple.com/v1/certificates/{cid}"
                try:
                    asc_request("DELETE", del_url, token)
                    revoked += 1
                    print(f"[cert-cleanup] Revoked orphaned CI Development cert {cid} ({name})")
                except urllib.error.HTTPError as e:
                    print(f"[cert-cleanup] Warning revoking {cid}: HTTP {e.code}")
        print(f"[cert-cleanup] Done. Checked {len(certs)} Development cert(s), revoked {revoked}.")
    except Exception as exc:
        print(f"[cert-cleanup] Non-fatal error during cleanup: {exc}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
