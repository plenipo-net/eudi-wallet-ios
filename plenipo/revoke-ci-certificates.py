#!/usr/bin/env python3
"""Revokes the Apple Development certificates that automatic signing creates on CI runners.

With an App Store Connect API key, `xcodebuild -allowProvisioningUpdates` creates an Apple Development
certificate named "Created via API" for the runner. Its private key lives only in that runner's keychain and is
gone when the job ends, yet the certificate stays in the team, and the next run then stops with "Your account
already has an Apple Development signing certificate for this machine, but its private key is not installed".
This script revokes those certificates, before the archive and at the end of every run. It touches nothing
else: certificates with another name (a person's own, such as "Fabio Lalli") and distribution certificates
are left alone.

Usage: plenipo/revoke-ci-certificates.py <key.p8> <key id> <issuer id>
Standard library and the system openssl only; prints which certificates it revoked, never the key.
"""
import base64
import json
import subprocess
import sys
import tempfile
import time
import urllib.request

API = "https://api.appstoreconnect.apple.com/v1"
CI_NAME = "Created via API"
DEVELOPMENT_TYPES = {"DEVELOPMENT", "IOS_DEVELOPMENT"}


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der: bytes) -> bytes:
    """ECDSA signature from DER (SEQUENCE of two INTEGERs) to the 64-byte r || s that JWS ES256 wants."""
    if der[0] != 0x30:
        raise ValueError("not a DER sequence")
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    out = b""
    for _ in range(2):
        if der[i] != 0x02:
            raise ValueError("not a DER integer")
        n = der[i + 1]
        out += der[i + 2 : i + 2 + n].lstrip(b"\x00").rjust(32, b"\x00")
        i += 2 + n
    return out


def token(key_path: str, key_id: str, issuer: str) -> str:
    now = int(time.time())
    header = b64url(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    payload = b64url(json.dumps({"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}).encode())
    signing_input = f"{header}.{payload}".encode()
    with tempfile.NamedTemporaryFile() as f:
        f.write(signing_input)
        f.flush()
        der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key_path, f.name], check=True, capture_output=True).stdout
    return f"{header}.{payload}.{b64url(der_to_raw(der))}"


def call(method: str, url: str, jwt: str):
    req = urllib.request.Request(url, method=method, headers={"Authorization": f"Bearer {jwt}"})
    with urllib.request.urlopen(req, timeout=30) as res:
        body = res.read()
        return json.loads(body) if body else None


def main() -> int:
    key_path, key_id, issuer = sys.argv[1:4]
    jwt = token(key_path, key_id, issuer)
    url = f"{API}/certificates?limit=200&fields[certificates]=name,displayName,certificateType,serialNumber,expirationDate"
    certs = []
    while url:
        page = call("GET", url, jwt)
        certs += page.get("data", [])
        url = page.get("links", {}).get("next")
    stale = [
        c for c in certs
        if c["attributes"].get("certificateType") in DEVELOPMENT_TYPES
        and CI_NAME in ((c["attributes"].get("displayName") or "") + " " + (c["attributes"].get("name") or ""))
    ]
    if not stale:
        print(f"No '{CI_NAME}' development certificates to revoke ({len(certs)} certificates in the team).")
        return 0
    for c in stale:
        a = c["attributes"]
        call("DELETE", f"{API}/certificates/{c['id']}", jwt)
        print(f"Revoked {a.get('certificateType')} '{a.get('displayName') or a.get('name')}', serial {a.get('serialNumber')}, expiring {a.get('expirationDate')}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
