"""CI only (testflight.yml): Xcode's cloud-managed automatic signing makes a NEW "Apple Development: Created via API"
certificate on every fresh GitHub Mac (its private key dies with the runner), and the Apple account allows only so
many: on 2026-12-01 the 11th run failed "Your account has reached the maximum number of certificates" (10 dead CI
certificates from metis-ios + metis-games-ios since 2026-11-24, revoked by hand that day). So each run notes the
certificates before signing and revokes the development certificate(s) it made at the end. Only DEVELOPMENT
certificates named "Created via API" that weren't there before are touched (never Gavin's own, never distribution).

  python tools/ci_dev_certs.py snapshot <file>      ids of every certificate now
  python tools/ci_dev_certs.py revoke-new <file>    revoke CI development certificates not in <file>

Env: ASC_KEY_ID, ASC_ISSUER_ID, KEYPATH (the .p8). Needs pyjwt + cryptography.
"""
import json, os, sys, time, urllib.request, urllib.error
import jwt


def call(method, path):
    now = int(time.time())
    tok = jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
                     open(os.environ["KEYPATH"]).read(), algorithm="ES256",
                     headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method,
                                 headers={"Authorization": "Bearer " + tok})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        return e.code, {"raw": e.read().decode(errors="replace")[:400]}


def certs():
    c, d = call("GET", "/v1/certificates?limit=200")
    if c >= 400:
        sys.exit(f"listing certificates failed: {c} {d}")
    return d.get("data", [])


if __name__ == "__main__":
    cmd, path = sys.argv[1], sys.argv[2]
    if cmd == "snapshot":
        ids = [x["id"] for x in certs()]
        open(path, "w").write("\n".join(ids))
        print(f"{len(ids)} certificates before signing")
    elif cmd == "revoke-new":
        before = set(open(path).read().split()) if os.path.exists(path) else None
        if before is None:
            sys.exit("no snapshot: not revoking anything")
        for x in certs():
            a = x["attributes"]
            if x["id"] in before or a.get("certificateType") != "DEVELOPMENT" or a.get("displayName") != "Created via API":
                continue
            c, out = call("DELETE", f"/v1/certificates/{x['id']}")
            print("revoked" if c < 400 else "FAILED to revoke", x["id"], a.get("name"), c, "" if c < 400 else out)
    else:
        sys.exit(__doc__)
