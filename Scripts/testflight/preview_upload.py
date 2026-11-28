#!/usr/bin/env python3
"""Adds an iPhone 6.7" app preview to every locale of the version being prepared.

  python3 Scripts/testflight/preview_upload.py [--file store/final/preview-iphone.mp4] [--first] [--dry-run]

Without --first a locale that already has an iPhone 6.7" preview is skipped. With --first the file is added in front of the
previews already there (a set holds at most three), and a locale that already has a preview with the same checksum is left alone.
The version is the one waiting for submission, or one sent back (developer or App Review rejection).
"""
import argparse, hashlib, os, sys, urllib.request
sys.path.insert(0, os.path.dirname(__file__))
import asc, listing_upload as L

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")
EDITABLE = ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED")


def ok(r, what):
    code, data = r
    if code >= 300:
        asc.fail(f"{what}: {code} {asc.describe_error(data)}")
    return data


def upload(set_id, data, name):
    made = ok(asc.api("POST", "/v1/appPreviews", {"data": {"type": "appPreviews",
        "attributes": {"fileName": name, "fileSize": len(data), "mimeType": "video/mp4"},
        "relationships": {"appPreviewSet": {"data": {"type": "appPreviewSets", "id": set_id}}}}}), "create")["data"]
    for op in made["attributes"]["uploadOperations"]:
        chunk = data[op["offset"]: op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], data=chunk, method=op["method"],
                                     headers={h["name"]: h["value"] for h in op["requestHeaders"]})
        urllib.request.urlopen(req).read()
    ok(asc.api("PATCH", f"/v1/appPreviews/{made['id']}", {"data": {"type": "appPreviews", "id": made["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}}), "commit")
    return made["id"]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--file", default=os.path.join(ROOT, "store", "final", "preview-iphone.mp4"))
    p.add_argument("--first", action="store_true")
    p.add_argument("--dry-run", action="store_true")
    a = p.parse_args()
    L.load_env()
    data = open(a.file, "rb").read()
    checksum = hashlib.md5(data).hexdigest()
    versions = ok(asc.api("GET", f"/v1/apps/{L.APP}/appStoreVersions?limit=5"), "versions")["data"]
    version = next(v for v in versions if v["attributes"]["appStoreState"] in EDITABLE)
    print("version", version["attributes"]["versionString"], version["attributes"]["appStoreState"])
    for loc in ok(asc.api("GET", f"/v1/appStoreVersions/{version['id']}/appStoreVersionLocalizations?limit=50"), "locs")["data"]:
        name = loc["attributes"]["locale"]
        sets = ok(asc.api("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/appPreviewSets"), "sets")["data"]
        phone = next((s for s in sets if s["attributes"]["previewType"] == "IPHONE_67"), None)
        old = []
        if phone:
            old = ok(asc.api("GET", f"/v1/appPreviewSets/{phone['id']}/appPreviews?limit=10"), "previews")["data"]
            if not a.first:
                print(name, "has one, skipped")
                continue
            if any(x["attributes"].get("sourceFileChecksum") == checksum for x in old):
                print(name, "already has this file, skipped")
                continue
            if len(old) >= 3:
                print(name, "has three previews already, skipped")
                continue
        if a.dry_run:
            print(name, "would add", "in front of" if old else "as the only preview", len(old))
            continue
        if not phone:
            phone = ok(asc.api("POST", "/v1/appPreviewSets", {"data": {"type": "appPreviewSets",
                "attributes": {"previewType": "IPHONE_67"},
                "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}}), "set")["data"]
        new = upload(phone["id"], data, os.path.basename(a.file))
        if old:
            order = [{"type": "appPreviews", "id": new}] + [{"type": "appPreviews", "id": x["id"]} for x in old]
            ok(asc.api("PATCH", f"/v1/appPreviewSets/{phone['id']}/relationships/appPreviews", {"data": order}), "order")
        print(name, "uploaded", "first of", len(old) + 1)


main()
