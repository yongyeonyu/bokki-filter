#!/usr/bin/env python3
"""Uploads store/l10n/<locale>.json (subtitle, promotionalText, description, keywords) to the App Store Connect
version that is being prepared (and the app-info localizations for the subtitle). Reuses asc.py's key handling.

  python3 Scripts/testflight/listing_upload.py --dry-run     # show what would change
  python3 Scripts/testflight/listing_upload.py               # create or update every locale

URLs and the name are copied from the en-US localization. Prices are never touched (the store sets them per country).
"""
import argparse, json, os, sys
sys.path.insert(0, os.path.dirname(__file__))
import asc

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")
APP = "6835251448"


def load_env():
    for line in open(os.path.join(ROOT, "Scripts", "testflight.env")):
        line = line.strip()
        if "=" in line and not line.startswith("#"):
            k, v = line.split("=", 1)
            os.environ.setdefault(k, v.strip('"'))


def ok(code, data, what):
    if code >= 300:
        asc.fail(f"{what}: {code} {asc.describe_error(data)}")
    return data


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    load_env()
    code, versions = asc.api("GET", f"/v1/apps/{APP}/appStoreVersions?limit=5")
    version = next(v for v in ok(code, versions, "versions")["data"] if v["attributes"]["appStoreState"] in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"))
    vid = version["id"]
    code, locs = asc.api("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations?limit=50")
    existing = {l["attributes"]["locale"]: l for l in ok(code, locs, "version localizations")["data"]}
    base = existing["en-US"]["attributes"]
    code, infos = asc.api("GET", f"/v1/apps/{APP}/appInfos")
    # The app info being prepared alongside the version, when there is one; the live one can't be changed.
    all_infos = ok(code, infos, "appInfos")["data"]
    info = next((i for i in all_infos if i["attributes"].get("appStoreState") not in ("READY_FOR_SALE", "READY_FOR_DISTRIBUTION")), all_infos[0])
    code, ilocs = asc.api("GET", f"/v1/appInfos/{info['id']}/appInfoLocalizations?limit=50")
    iexisting = {l["attributes"]["locale"]: l for l in ok(code, ilocs, "info localizations")["data"]}
    ibase = iexisting["en-US"]["attributes"]
    folder = os.path.join(ROOT, "store", "l10n")
    for name in sorted(os.listdir(folder)):
        if not name.endswith(".json") or name.startswith("captions-"):
            continue
        locale = name[:-5]
        text = json.load(open(os.path.join(folder, name), encoding="utf-8"))
        assert len(text["subtitle"]) <= 30 and len(text["promotionalText"]) <= 170 and len(text["description"]) <= 4000 and len(text["keywords"]) <= 100, locale
        attrs = {"description": text["description"], "keywords": text["keywords"], "promotionalText": text["promotionalText"],
                 "supportUrl": base.get("supportUrl"), "marketingUrl": base.get("marketingUrl")}
        iattrs = {"subtitle": text["subtitle"], "privacyPolicyUrl": ibase.get("privacyPolicyUrl")}
        print(("would " if args.dry_run else "") + ("update " if locale in existing else "create ") + locale)
        if args.dry_run:
            continue
        if locale in existing:
            code, d = asc.api("PATCH", f"/v1/appStoreVersionLocalizations/{existing[locale]['id']}", {"data": {"type": "appStoreVersionLocalizations", "id": existing[locale]["id"], "attributes": attrs}})
        else:
            code, d = asc.api("POST", "/v1/appStoreVersionLocalizations", {"data": {"type": "appStoreVersionLocalizations", "attributes": dict(attrs, locale=locale),
                              "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})
        ok(code, d, f"version {locale}")
        # Creating a version localization makes the matching app-info localization: look again before writing it.
        code, ilocs = asc.api("GET", f"/v1/appInfos/{info['id']}/appInfoLocalizations?limit=50")
        iexisting = {l["attributes"]["locale"]: l for l in ok(code, ilocs, "info localizations")["data"]}
        if locale in iexisting and all(iexisting[locale]["attributes"].get(k) == v for k, v in iattrs.items()):
            continue  # nothing to change, and the live app info refuses even an unchanged write
        if locale in iexisting:
            code, d = asc.api("PATCH", f"/v1/appInfoLocalizations/{iexisting[locale]['id']}", {"data": {"type": "appInfoLocalizations", "id": iexisting[locale]["id"], "attributes": iattrs}})
        else:
            code, d = asc.api("POST", "/v1/appInfoLocalizations", {"data": {"type": "appInfoLocalizations", "attributes": dict(iattrs, locale=locale, name=ibase["name"]),
                              "relationships": {"appInfo": {"data": {"type": "appInfos", "id": info["id"]}}}}})
        ok(code, d, f"info {locale}")


if __name__ == "__main__":
    main()
