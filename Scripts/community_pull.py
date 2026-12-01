#!/usr/bin/env python3
"""User filters: approved Filter Market looks into the next update, then marked shipped (docs/community.md).

    python3 Scripts/community_pull.py                    # approved looks from the server into UserFilters.json
    python3 Scripts/community_pull.py --from FILE        # the same from a saved GET /v1/admin/approved answer
    python3 Scripts/community_pull.py --check            # check the file only (no network)
    python3 Scripts/community_pull.py --shipped          # after the update is on the App Store: tell the server
    python3 Scripts/community_pull.py --rename ID="New name" [--no-flag ID]   # the owner's own name for a look

A look whose maker deleted their account (the approved list gives no `creator`) is left out until the owner names it
(대표 2026-12-02): `--rename <registration id>="Name"` brings it in under that name with no flag. `--rename` also renames a
look of anyone else, keeping its flag unless `--no-flag <id>` is given too; both work on a look already in the file.

The flow is Approved (admin page) -> this script -> commit, build, release -> `--shipped` -> Shipped. A look already in
the file stays as it is: the app that shipped it keeps it, so the file only grows. Each new entry records `since`, the
app version (MARKETING_VERSION in project.yml) it first ships in; `--shipped` sends those of the given version.

The admin token is read from ~/.bokki-filter-market-admin-token and never printed. Cloudflare Access stands in front of
/v1/admin/*: give a service token in CF_ACCESS_CLIENT_ID / CF_ACCESS_CLIENT_SECRET (or the two lines of
~/.bokki-filter-market-access), or save the answer some other way and use --from.

The app checks every entry again when it reads the file (CommunityLooks.decode) and leaves out one that fails; the unit
test CommunityLooksTests.theShippedFileReadsWholeAndKeepsTheRules fails the build's tests if any would be left out.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import unicodedata
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# BOKKI_USER_FILTERS points a trial run at another file.
FILE = os.environ.get("BOKKI_USER_FILTERS") or os.path.join(ROOT, "BOKKIFilter", "Resources", "UserFilters.json")
BASE_LOOKS = os.path.join(ROOT, "Shared", "base-looks.json")
PROJECT = os.path.join(ROOT, "project.yml")
SERVER = "https://market.bokkiyaw.com"
TOKEN_FILE = os.path.expanduser("~/.bokki-filter-market-admin-token")
ACCESS_FILE = os.path.expanduser("~/.bokki-filter-market-access")
FILE_VERSION = 1

ID = re.compile(r"^[0-9a-f]{24}$")
COUNTRY = re.compile(r"^[A-Z]{2}$")
# What the app refuses in a registered name (NameRules.isForbidden): controls, zero widths, direction changes.
FORBIDDEN = re.compile("[\u0000-\u001f\u007f-\u009f​-‏‪-‮⁦-⁩﻿]")


def fail(message: str) -> "NoReturn":  # type: ignore[name-defined]
    print(f"community_pull: {message}", file=sys.stderr)
    sys.exit(1)


def app_version() -> str:
    with open(PROJECT, encoding="utf-8") as f:
        match = re.search(r'MARKETING_VERSION:\s*"([^"]+)"', f.read())
    if not match:
        fail("MARKETING_VERSION not found in project.yml")
    return match.group(1)


def base_ids() -> set[str]:
    with open(BASE_LOOKS, encoding="utf-8") as f:
        return {look["id"] for look in json.load(f)["looks"]}


def tidied(name: str) -> str:
    return " ".join(part for part in name.split(" ") if part)


def problem(entry: dict, bases: set[str]) -> str | None:
    """Why the app would leave this entry out (a rough copy of CommunityLooks.decode; the app's check is the one that counts)."""
    if not isinstance(entry, dict):
        return "not an object"
    if not isinstance(entry.get("id"), str) or not ID.match(entry["id"]):
        return "id is not 24 hex digits"
    name = entry.get("name")
    if not isinstance(name, str) or not tidied(name):
        return "no name"
    # Characters as a person sees them: a letter and the marks on it are one.
    if sum(1 for c in tidied(name) if not unicodedata.combining(c)) > 20:
        return "name is longer than 20 characters"
    if FORBIDDEN.search(name):
        return "name has a control or direction character"
    # No country: no flag (a look the owner renamed after its maker left).
    if entry.get("country") is not None and (not isinstance(entry["country"], str) or not COUNTRY.match(entry["country"].upper())):
        return "country is not two letters"
    base = entry.get("baseId")
    if base is not None and (not isinstance(base, str) or not base.startswith("shotguide-") or base not in bases):
        return f"base look {base!r} is not one of the app's"
    if not isinstance(entry.get("recipe"), dict):
        return "recipe is not an object"
    return None


def read_file() -> dict:
    if not os.path.exists(FILE):
        return {"version": FILE_VERSION, "filters": []}
    with open(FILE, encoding="utf-8") as f:
        data = json.load(f)
    if data.get("version") != FILE_VERSION or not isinstance(data.get("filters"), list):
        fail(f"{FILE} is not version {FILE_VERSION} with a filters list")
    return data


def write_file(data: dict) -> None:
    text = json.dumps(data, ensure_ascii=False, indent=1, sort_keys=False) + "\n"
    tmp = FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, FILE)


def check(data: dict, bases: set[str]) -> list[str]:
    problems, seen = [], set()
    for entry in data["filters"]:
        why = problem(entry, bases)
        key = entry.get("id") if isinstance(entry, dict) else None
        if why is None and key in seen:
            why = "listed twice"
        seen.add(key)
        if why:
            problems.append(f"{key or '?'}: {why}")
    return problems


def request(method: str, path: str, server: str, body: dict | None = None) -> dict:
    try:
        with open(TOKEN_FILE, encoding="utf-8") as f:
            token = f.read().strip()
    except OSError:
        fail(f"no admin token at {TOKEN_FILE}")
    headers = {"authorization": f"Bearer {token}", "accept": "application/json"}
    client_id, secret = os.environ.get("CF_ACCESS_CLIENT_ID"), os.environ.get("CF_ACCESS_CLIENT_SECRET")
    if not (client_id and secret) and os.path.exists(ACCESS_FILE):
        with open(ACCESS_FILE, encoding="utf-8") as f:
            lines = [line.strip() for line in f if line.strip()]
        if len(lines) >= 2:
            client_id, secret = lines[0], lines[1]
    if client_id and secret:
        headers["cf-access-client-id"], headers["cf-access-client-secret"] = client_id, secret
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        headers["content-type"] = "application/json"
    req = urllib.request.Request(server.rstrip("/") + path, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as response:
            kind = response.headers.get("content-type", "")
            payload = response.read()
    except urllib.error.HTTPError as e:
        fail(f"{method} {path}: HTTP {e.code}")
    except urllib.error.URLError as e:
        fail(f"{method} {path}: {e.reason}")
    if "json" not in kind:
        fail(f"{method} {path} did not answer JSON: Cloudflare Access probably asked for a sign-in. "
             "Set a service token (CF_ACCESS_CLIENT_ID / CF_ACCESS_CLIENT_SECRET) or use --from.")
    return json.loads(payload)


def entry_from(approved: dict, since: str) -> dict:
    recipe = dict(approved.get("recipe") or {})
    # Light effects are never part of a look (대표 2026-11-20): a look shared with them ships without them.
    recipe.pop("light", None)
    return {
        "id": approved.get("registrationId"),
        "name": tidied(approved.get("name") or ""),
        "country": str(approved.get("country") or "").upper(),
        "baseId": approved.get("baseId"),
        "recipe": recipe,
        "since": since,
    }


def renames(pairs: list[str]) -> dict[str, str]:
    out = {}
    for pair in pairs:
        key, sep, name = pair.partition("=")
        if not sep or not ID.match(key.strip()) or not tidied(name):
            fail(f"--rename takes <registration id>=<name>: {pair!r}")
        out[key.strip()] = tidied(name)
    return out


def named(entry: dict, new_names: dict[str, str], no_flag: set[str], maker_gone: bool = False) -> dict:
    """The owner's name for an entry, and no flag where the maker is gone or the owner asked for none."""
    if entry["id"] in new_names:
        entry["name"] = new_names[entry["id"]]
        if maker_gone:
            entry["country"] = None
    if entry["id"] in no_flag:
        entry["country"] = None
    return entry


def pull(args: argparse.Namespace) -> int:
    bases = base_ids()
    new_names, no_flag = renames(args.rename), set(args.no_flag)
    if args.source:
        with open(args.source, encoding="utf-8") as f:
            answer = json.load(f)
    else:
        answer = request("GET", "/v1/admin/approved", args.server)
    approved = answer.get("filters")
    if not isinstance(approved, list):
        fail("the answer has no filters list")
    data = read_file()
    have = {e.get("id") for e in data["filters"] if isinstance(e, dict)}
    since = args.version or app_version()
    added, refused, changed = [], [], []
    # Renames of looks already in the file (an earlier pull): the next update ships the new name.
    for entry in data["filters"]:
        if isinstance(entry, dict) and (entry.get("id") in new_names or entry.get("id") in no_flag):
            named(entry, new_names, no_flag)
            changed.append(f"{entry['name']} {entry.get('country') or '(no flag)'}")
    for item in approved:
        item = item if isinstance(item, dict) else {}
        entry = entry_from(item, since)
        if entry["id"] in have:
            continue
        gone = not item.get("creator")
        if gone and entry["id"] not in new_names:
            refused.append(f"{entry['id'] or '?'} ({entry['name'] or 'no name'}): its maker deleted the account; "
                           f"name it with --rename {entry['id']}=\"New name\"")
            continue
        named(entry, new_names, no_flag, maker_gone=gone)
        why = problem(entry, bases)
        if why:
            refused.append(f"{entry['id'] or '?'} ({entry['name'] or 'no name'}): {why}")
            continue
        data["filters"].append(entry)
        have.add(entry["id"])
        added.append(f"{entry['name']} {entry['country'] or '(no flag)'}")
    if (added or changed) and not args.dry_run:
        write_file(data)
    print(f"{len(added)} added for {since}, {len(changed)} renamed, {len(data['filters'])} in the file"
          f"{' (dry run, not written)' if args.dry_run else ''}")
    for line in added:
        print(f"  + {line}")
    for line in changed:
        print(f"  ~ {line}")
    for line in refused:
        print(f"  left out: {line}", file=sys.stderr)
    if added:
        print("Next: Scripts/dev.sh unit -only-testing:BOKKIFilterTests/CommunityLooksTests, commit, release; "
              "after the release, run this again with --shipped.")
    return 1 if refused else 0


def shipped(args: argparse.Namespace) -> int:
    version = args.version or app_version()
    ids = [e["id"] for e in read_file()["filters"] if isinstance(e, dict) and e.get("since") == version]
    if not ids:
        print(f"nothing in the file ships in {version}")
        return 0
    answer = request("POST", "/v1/admin/shipped", args.server, {"ids": ids, "version": version})
    print(f"{answer.get('shipped', 0)} marked shipped in {version}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--from", dest="source", help="a saved GET /v1/admin/approved answer instead of the server")
    parser.add_argument("--check", action="store_true", help="check UserFilters.json only")
    parser.add_argument("--shipped", action="store_true", help="tell the server the file's looks of --version shipped")
    parser.add_argument("--version", help="the app version (default: MARKETING_VERSION in project.yml)")
    parser.add_argument("--server", default=SERVER)
    parser.add_argument("--dry-run", action="store_true", help="say what would be added, write nothing")
    parser.add_argument("--rename", action="append", default=[], metavar="ID=NAME",
                        help="the owner's name for a look (needed when its maker deleted the account; then no flag)")
    parser.add_argument("--no-flag", action="append", default=[], metavar="ID", help="ship this look with no flag")
    args = parser.parse_args()
    if args.check:
        problems = check(read_file(), base_ids())
        for line in problems:
            print(f"  {line}", file=sys.stderr)
        print(f"{len(read_file()['filters'])} entries, {len(problems)} problems")
        return 1 if problems else 0
    if args.shipped:
        return shipped(args)
    return pull(args)


if __name__ == "__main__":
    sys.exit(main())
