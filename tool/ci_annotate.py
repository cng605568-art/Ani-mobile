#!/usr/bin/env python3
"""Turn the interesting part of a failed build log into GitHub annotations,
so failures are readable from the run summary (and via the API) without
downloading full logs."""

from __future__ import annotations

import re
import sys
from pathlib import Path

MAX_ANNOTATIONS = 9
CHUNK = 3500
INTERESTING = re.compile(
    r"(error\b|error:|error •|exception|failure:|failed|what went wrong|unhandled|cannot|could not|not found|undefined|isn't defined|expected)",
    re.IGNORECASE,
)


def escape(s: str) -> str:
    return s.replace("%", "%25").replace("\r", "").replace("\n", "%0A")


def main(paths: list[str]) -> None:
    emitted = 0
    for p in paths:
        path = Path(p)
        if not path.exists():
            continue
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        hits = []
        for i, line in enumerate(lines):
            if INTERESTING.search(line):
                hits.extend(lines[max(0, i - 1): i + 3])
        tail = lines[-60:]
        body = "\n".join(dict.fromkeys(hits[-200:])) + "\n----- tail -----\n" + "\n".join(tail)
        for start in range(0, len(body), CHUNK):
            if emitted >= MAX_ANNOTATIONS:
                return
            print(f"::error title={path.name} part {start // CHUNK + 1}::{escape(body[start:start + CHUNK])}")
            emitted += 1


if __name__ == "__main__":
    main(sys.argv[1:])
