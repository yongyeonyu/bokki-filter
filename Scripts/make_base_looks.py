#!/usr/bin/env python3
"""Shared/base-looks.json: the bundled city looks a Filter Market filter may stand on (id, name, country), for the server.

Usage: python3 -I Scripts/make_base_looks.py [--pro <file>]

--pro: the PRO ids the app's own rule gives (ProLooks.isPro), written by BaseLooksFileTests when run with
TEST_RUNNER_BOKKI_BASE_PRO_OUT=<file>. Each look gets "pro": true/false. Without it the existing flags are kept.

Read from BOKKI CAM's CameraLUTPresets.swift (the engine's own list; nothing is copied into the engine or changed there).
Run again whenever BOKKI CAM adds or renames a city look.
"""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PRESETS = ROOT.parent / "BOKKI Cam" / "Packages" / "CameraLUTKit" / "Sources" / "CameraLUTRender" / "CameraLUTPresets.swift"


def country(flag: str) -> str:
    return "".join(chr(ord(c) - 0x1F1E6 + 65) for c in flag if 0x1F1E6 <= ord(c) <= 0x1F1FF)


def main() -> None:
    import sys
    out = ROOT / "Shared" / "base-looks.json"
    pro_ids = None
    if "--pro" in sys.argv:
        pro_ids = set(json.loads(Path(sys.argv[sys.argv.index("--pro") + 1]).read_text()))
    before = {l["id"]: l.get("pro") for l in json.loads(out.read_text())["looks"]} if out.exists() else {}
    text = PRESETS.read_text(encoding="utf-8")
    cities_block = text[text.index("static let cities"):text.index("static let flags")]
    flags_block = text[text.index("static let flags"):text.index("static let groups")]
    cities = re.findall(r'\("([a-z0-9_]+)",\s*"([^"]+)"\)', cities_block)
    flags = dict(re.findall(r'"([a-z0-9_]+)":\s*"([^"]+)"', flags_block))
    looks = [{"id": f"shotguide-{file}", "name": name, "country": country(flags.get(file, ""))} for file, name in cities]
    missing = [look["id"] for look in looks if len(look["country"]) != 2]
    if missing:
        raise SystemExit(f"no flag for {missing}")
    for look in looks:
        look["pro"] = (look["id"] in pro_ids) if pro_ids is not None else bool(before.get(look["id"], False))
    out.write_text(json.dumps({"version": 1, "looks": looks}, indent=1, ensure_ascii=True) + "\n")
    print(f"{len(looks)} looks -> {out}")


if __name__ == "__main__":
    main()
