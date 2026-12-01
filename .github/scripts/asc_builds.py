"""List recent builds for the app and their TestFlight status."""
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
private_key = os.environ["ASC_KEY_P8"]

now = int(time.time())
token = jwt.encode({"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
                   private_key, algorithm="ES256", headers={"kid": key_id, "typ": "JWT"})


def get(path, params=None):
    url = "https://api.appstoreconnect.apple.com" + path
    if params:
        url += "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + token})
    try:
        with urllib.request.urlopen(req) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        sys.exit(f"API error {e.code} on {path}: {e.read().decode()[:400]}")


apps = get("/v1/apps", {"filter[bundleId]": bundle_id})["data"]
app = next(a for a in apps if a["attributes"]["bundleId"] == bundle_id)
print("App:", app["attributes"]["name"], app["id"])

builds = get("/v1/builds", {"filter[app]": app["id"], "sort": "-uploadedDate", "limit": 10,
                            "include": "buildBetaDetail,preReleaseVersion"})
included = {(i["type"], i["id"]): i for i in builds.get("included", [])}
for b in builds["data"]:
    a = b["attributes"]
    det = included.get(("buildBetaDetails", b["relationships"]["buildBetaDetail"]["data"]["id"]), {})
    ver = included.get(("preReleaseVersions", b["relationships"]["preReleaseVersion"]["data"]["id"]), {})
    d = det.get("attributes", {})
    print(f"build {a['version']} (v{ver.get('attributes', {}).get('version')}) uploaded {a['uploadedDate']} "
          f"processing={a['processingState']} expired={a['expired']} "
          f"internal={d.get('internalBuildState')} external={d.get('externalBuildState')} "
          f"encryption={a.get('usesNonExemptEncryption')}")

groups = get(f"/v1/apps/{app['id']}/betaGroups", {"limit": 50})["data"]
print("Beta groups:", [(g["attributes"]["name"], g["attributes"]["isInternalGroup"],
                        g["attributes"].get("hasAccessToAllBuilds")) for g in groups] or "none")
for g in groups:
    testers = get(f"/v1/betaGroups/{g['id']}/betaTesters", {"limit": 50})["data"]
    print(f"  {g['attributes']['name']} testers:",
          [(t["attributes"].get("email"), t["attributes"].get("state"), t["attributes"].get("inviteType")) for t in testers] or "none")
