#!/usr/bin/env python3 -I
"""Convert the IEEE MA-L registry (oui.csv) into Scanbox's compact oui.tsv.

Usage:
    curl -L -o /tmp/oui.csv https://standards-oui.ieee.org/oui/oui.csv
    python3 -I scripts/update-oui.py /tmp/oui.csv Scanbox/Resources/oui.tsv
"""
import csv
import re
import sys

SUFFIXES = re.compile(
    r"[\s,.]+(co\.?,?\s*ltd\.?|co\.?\s*,?\s*limited|company\s+limited|corporation|corp\.?|incorporated|inc\.?|"
    r"limited|ltd\.?|llc\.?|l\.l\.c\.?|gmbh(\s*&\s*co\.?\s*kg)?|ag|s\.?a\.?(\s*de\s*c\.?v\.?)?|s\.?r\.?l\.?|b\.?v\.?|"
    r"a/s|oy|ab|pty\.?|plc|kg|sas|s\.?p\.?a\.?|co\.?)$",
    re.IGNORECASE,
)


def clean(name: str) -> str:
    name = " ".join(name.replace("\t", " ").split())
    previous = None
    while previous != name:
        previous = name
        name = SUFFIXES.sub("", name).strip(" ,.")
    return name or previous


def main(src: str, dst: str) -> None:
    rows = {}
    with open(src, newline="", encoding="utf-8") as handle:
        for row in csv.DictReader(handle):
            prefix = row["Assignment"].strip().upper()
            if len(prefix) == 6:
                rows[prefix] = clean(row["Organization Name"])
    with open(dst, "w", encoding="utf-8") as out:
        for prefix in sorted(rows):
            out.write(f"{prefix}\t{rows[prefix]}\n")
    print(f"wrote {len(rows)} prefixes to {dst}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
