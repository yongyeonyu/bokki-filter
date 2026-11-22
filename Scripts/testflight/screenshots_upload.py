#!/usr/bin/env python3
"""Replaces the screenshots of one locale (iPhone 6.7" unless --type says otherwise) with store/shots-v2/<locale>/*.png (sorted by name).

  python3 Scripts/testflight/screenshots_upload.py en-US [--dir store/shots-v2]
"""
import argparse, hashlib, os, sys, urllib.request
sys.path.insert(0, os.path.dirname(__file__))
import asc, listing_upload as L

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")


def ok(r, what):
    code, data = r
    if code >= 300:
        asc.fail(f"{what}: {code} {asc.describe_error(data)}")
    return data


def main():
    p = argparse.ArgumentParser()
    p.add_argument("locale")
    p.add_argument("--dir", default=os.path.join(ROOT, "store", "shots-v2"))
    p.add_argument("--type", default="APP_IPHONE_67", help="screenshotDisplayType, e.g. APP_IPAD_PRO_3GEN_129")
    a = p.parse_args()
    L.load_env()
    files = sorted(f for f in os.listdir(os.path.join(a.dir, a.locale)) if f.endswith(".png"))
    versions = ok(asc.api("GET", f"/v1/apps/{L.APP}/appStoreVersions?limit=5"), "versions")["data"]
    vid = next(v for v in versions if v["attributes"]["appStoreState"] == "PREPARE_FOR_SUBMISSION")["id"]
    locs = ok(asc.api("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations?limit=50"), "locs")["data"]
    loc = next(x for x in locs if x["attributes"]["locale"] == a.locale)["id"]
    sets = ok(asc.api("GET", f"/v1/appStoreVersionLocalizations/{loc}/appScreenshotSets"), "sets")["data"]
    found = [s for s in sets if s["attributes"]["screenshotDisplayType"] == a.type]
    if found:
        sid = found[0]["id"]
        for shot in ok(asc.api("GET", f"/v1/appScreenshotSets/{sid}/appScreenshots"), "shots")["data"]:
            asc.api("DELETE", f"/v1/appScreenshots/{shot['id']}")
    else:
        sid = ok(asc.api("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
            "attributes": {"screenshotDisplayType": a.type},
            "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc}}}}}), "set")["data"]["id"]
    ids = []
    for name in files:
        data = open(os.path.join(a.dir, a.locale, name), "rb").read()
        made = ok(asc.api("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
            "attributes": {"fileName": name, "fileSize": len(data)},
            "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": sid}}}}}), "create " + name)["data"]
        for op in made["attributes"]["uploadOperations"]:
            chunk = data[op["offset"]: op["offset"] + op["length"]]
            req = urllib.request.Request(op["url"], data=chunk, method=op["method"],
                                         headers={h["name"]: h["value"] for h in op["requestHeaders"]})
            urllib.request.urlopen(req).read()
        ok(asc.api("PATCH", f"/v1/appScreenshots/{made['id']}", {"data": {"type": "appScreenshots", "id": made["id"],
            "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}}), "commit " + name)
        ids.append(made["id"])
        print("uploaded", name)
    ok(asc.api("PATCH", f"/v1/appScreenshotSets/{sid}/relationships/appScreenshots",
               {"data": [{"type": "appScreenshots", "id": i} for i in ids]}), "order")
    print(f"{a.locale}: {len(ids)} screenshots")


main()
