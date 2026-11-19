#!/usr/bin/env python3
"""Shared/cities.json from GeoNames cities15000 (CC BY 4.0, https://www.geonames.org).

Usage: python3 -I Scripts/make_cities.py <cities15000.zip> [min_population]

Keeps populated places with at least min_population people (default 100000), by their ASCII name, so every name is
plain English letters. One entry per name and country (the larger place). Output: {"source", "license", "cities":
[[geonameid, name, country, population], ...]} sorted by population, largest first.
"""
import json
import re
import sys
import zipfile
from pathlib import Path

ALLOWED = re.compile(r"^[A-Za-z][A-Za-z .'\-]{0,38}[A-Za-z.]$")


def main() -> None:
    source = Path(sys.argv[1])
    minimum = int(sys.argv[2]) if len(sys.argv) > 2 else 100_000
    best: dict[tuple[str, str], list] = {}
    with zipfile.ZipFile(source) as archive, archive.open("cities15000.txt") as handle:
        for raw in handle:
            row = raw.decode("utf-8").rstrip("\n").split("\t")
            if len(row) < 15 or not row[7].startswith("PPL"):
                continue
            population = int(row[14] or 0)
            # "Goyang-si" -> "Goyang": the administrative suffix is not part of the name people use.
            name = re.sub(r"-(si|shi|gun|eup)$", "", row[2].strip())
            if population < minimum or not ALLOWED.match(name):
                continue
            key = (name.lower(), row[8])
            if key not in best or best[key][3] < population:
                best[key] = [int(row[0]), name, row[8], population]
    cities = sorted(best.values(), key=lambda c: (-c[3], c[1]))
    out = Path(__file__).resolve().parent.parent / "Shared" / "cities.json"
    out.parent.mkdir(exist_ok=True)
    out.write_text(json.dumps({"source": "GeoNames cities15000", "license": "CC BY 4.0, https://www.geonames.org",
                               "cities": cities}, separators=(",", ":"), ensure_ascii=True) + "\n")
    print(f"{len(cities)} cities, {out.stat().st_size // 1024} KB -> {out}")


if __name__ == "__main__":
    main()
