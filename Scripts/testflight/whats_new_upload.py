#!/usr/bin/env python3
"""Puts a version's release notes into App Store Connect: the App Store "What's New" of every locale of that version (the
version is created if it does not exist yet; it is never submitted) and the en-US TestFlight "What to Test" of one build.

  python3 Scripts/testflight/whats_new_upload.py --version 1.0.1 --build 22 [--dry-run]

Text comes from store/whats-new-<version>.json ({locale: text}; keys starting with "_" are notes).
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
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", required=True)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    load_env()
    notes = {k: v for k, v in json.load(open(os.path.join(ROOT, "store", f"whats-new-{args.version}.json"), encoding="utf-8")).items()
             if not k.startswith("_")}
    for locale, text in notes.items():
        assert 0 < len(text) <= 4000, locale

    # TestFlight: the build's en-US "What to Test".
    code, builds = asc.api("GET", f"/v1/builds?filter[app]={APP}&filter[version]={args.build}&filter[preReleaseVersion.version]={args.version}&limit=5")
    build = ok(code, builds, "builds")["data"]
    if len(build) != 1:
        asc.fail(f"expected one build {args.version}({args.build}), found {len(build)}")
    build_id = build[0]["id"]
    code, locs = asc.api("GET", f"/v1/builds/{build_id}/betaBuildLocalizations")
    beta = {l["attributes"]["locale"]: l for l in ok(code, locs, "beta build localizations")["data"]}
    print(("would " if args.dry_run else "") + f"set TestFlight What to Test (en-US) of {args.version}({args.build})")
    if not args.dry_run:
        if "en-US" in beta:
            ok(*asc.api("PATCH", f"/v1/betaBuildLocalizations/{beta['en-US']['id']}",
                        {"data": {"type": "betaBuildLocalizations", "id": beta["en-US"]["id"], "attributes": {"whatsNew": notes["en-US"]}}}), "beta notes")
        else:
            ok(*asc.api("POST", "/v1/betaBuildLocalizations",
                        {"data": {"type": "betaBuildLocalizations", "attributes": {"locale": "en-US", "whatsNew": notes["en-US"]},
                                  "relationships": {"build": {"data": {"type": "builds", "id": build_id}}}}}), "beta notes")

    # App Store: the version being prepared, created when missing.
    code, versions = asc.api("GET", f"/v1/apps/{APP}/appStoreVersions?limit=10")
    version = next((v for v in ok(code, versions, "versions")["data"] if v["attributes"]["versionString"] == args.version), None)
    if version is None:
        print(("would " if args.dry_run else "") + f"create App Store version {args.version}")
        if args.dry_run:
            return
        version = ok(*asc.api("POST", "/v1/appStoreVersions",
                              {"data": {"type": "appStoreVersions", "attributes": {"platform": "IOS", "versionString": args.version},
                                        "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}}), "create version")["data"]
    state = version["attributes"].get("appStoreState")
    if state not in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"):
        asc.fail(f"version {args.version} is {state}; its notes cannot be changed")
    code, vlocs = asc.api("GET", f"/v1/appStoreVersions/{version['id']}/appStoreVersionLocalizations?limit=50")
    existing = {l["attributes"]["locale"]: l for l in ok(code, vlocs, "version localizations")["data"]}
    for locale, text in sorted(notes.items()):
        if locale not in existing:
            print(f"skip {locale}: the version has no such localization")
            continue
        print(("would " if args.dry_run else "") + f"set What's New ({locale})")
        if not args.dry_run:
            lid = existing[locale]["id"]
            ok(*asc.api("PATCH", f"/v1/appStoreVersionLocalizations/{lid}",
                        {"data": {"type": "appStoreVersionLocalizations", "id": lid, "attributes": {"whatsNew": text}}}), f"notes {locale}")
    missing = sorted(set(existing) - set(notes))
    if missing:
        print("no notes for: " + ", ".join(missing))


if __name__ == "__main__":
    main()
