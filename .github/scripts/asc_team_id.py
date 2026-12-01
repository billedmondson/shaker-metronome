"""Look up the Apple Team ID for a bundle ID via the App Store Connect API.

Also checks that the app record exists, so a missing app fails with a
clear message instead of an obscure upload error.

Env: ASC_ISSUER_ID, ASC_KEY_ID, ASC_KEY_PATH, BUNDLE_ID
Prints the Team ID on stdout.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt

issuer = os.environ["ASC_ISSUER_ID"].strip()
key_id = os.environ["ASC_KEY_ID"].strip()
bundle_id = os.environ["BUNDLE_ID"].strip()
with open(os.environ["ASC_KEY_PATH"]) as f:
    private_key = f.read()

now = int(time.time())
token = jwt.encode(
    {"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
    private_key,
    algorithm="ES256",
    headers={"kid": key_id, "typ": "JWT"},
)


def get(path, params):
    url = "https://api.appstoreconnect.apple.com" + path + "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + token})
    try:
        with urllib.request.urlopen(req) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        sys.exit(f"App Store Connect API error {e.code} on {path}: {e.read().decode()[:500]}\n"
                 "Check the ASC_ISSUER_ID, ASC_KEY_ID and ASC_KEY_P8 secrets.")


apps = get("/v1/apps", {"limit": 200, "fields[apps]": "name,bundleId"})
found = [(a["attributes"]["name"], a["attributes"]["bundleId"]) for a in apps.get("data", [])]
if not any(b == bundle_id for _, b in found):
    listing = "\n".join(f"  {n}: {b}" for n, b in found) or "  (none)"
    sys.exit(f"No app with bundle ID {bundle_id} in App Store Connect.\n"
             f"Apps this API key can see:\n{listing}")

ids = get("/v1/bundleIds", {"filter[identifier]": bundle_id, "limit": 200})
for b in ids.get("data", []):
    if b["attributes"]["identifier"] == bundle_id:
        print(b["attributes"]["seedId"])
        sys.exit(0)
sys.exit(f"Bundle ID {bundle_id} not found under Certificates, Identifiers & Profiles.")
