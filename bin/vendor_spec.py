#!/usr/bin/env python3
"""Refresh the vendored API snapshots in spec/ from the documents the API serves.

    bin/vendor_spec.py <v1.yaml> <v2.yaml> <error codes file>

Writes spec/v1.openapi.yaml, spec/v2.openapi.yaml and spec/error_codes.txt. The documents
are copied as they are, except that ticket numbers and source-file names are taken out:
this repository is public. A document that still holds one after that is refused.
"""

from __future__ import annotations

import hashlib
import re
import sys
from pathlib import Path

SPEC_DIR = Path(__file__).resolve().parent.parent / "spec"
TICKET = r"[A-Z][A-Z0-9]+-(?=[A-Z]*\d)[A-Z0-9]+"
REMOVALS = (
    (re.compile(rf"Changed in {TICKET} — previously"), "Previously"),
    (re.compile(r" \(\w+ routes\.rb\)"), ""),
)
FORBIDDEN = re.compile(rf"\b{TICKET}\b|\w+\.rb\b")
# What the documents have that only looks like a ticket: bank references, invoices, algorithms.
# A new sample is refused until it is added here by name.
SAMPLES = {"HMAC-SHA256", "INV-2024", "MAIN-001", "REF-001", "REF-123", "SPEI-202412140001", "UTF-8"}
HEADER = """\
# Vendored API description, {version}. Do not edit by hand: bin/vendor_spec.py writes it.
# SHA-256 of the document it was made from: {digest}
"""


def vendor(source: Path, version: str) -> str:
    raw = source.read_bytes()
    text = raw.decode("utf-8")
    for pattern, replacement in REMOVALS:
        text = pattern.sub(replacement, text)
    left = sorted({match.group(0) for match in FORBIDDEN.finditer(text)} - SAMPLES)
    if left:
        sys.exit(f"{source}: may not fit a public repository: {', '.join(left)}. Add a removal, or a sample.")
    # The upstream document pads some lines; a snapshot diff should show changes only.
    text = "\n".join(line.rstrip() for line in text.splitlines()) + "\n"
    return HEADER.format(version=version, digest=hashlib.sha256(raw).hexdigest()) + text


def main() -> int:
    if len(sys.argv) != 4:
        sys.stderr.write(__doc__ or "")
        return 64
    v1, v2, codes = (Path(arg) for arg in sys.argv[1:])
    snapshots = {
        "v1.openapi.yaml": vendor(v1, "v1"),
        "v2.openapi.yaml": vendor(v2, "v2"),
        "error_codes.txt": "\n".join(sorted(set(re.findall(r"'([A-Z][A-Z_]+)'", codes.read_text())))) + "\n",
    }
    for name, text in snapshots.items():
        (SPEC_DIR / name).write_text(text)
        print(f"wrote spec/{name}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
