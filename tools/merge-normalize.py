#!/usr/bin/env python3
import runpy
import subprocess
import sys
import tempfile
from pathlib import Path

base, ours, theirs = map(Path, sys.argv[1:4])
size, path = sys.argv[4:6]
for source in (base, ours, theirs):
    with source.open("rb") as f:
        if b"\0" in f.read(8000):
            sys.exit(1)
exam = runpy.run_path(str(Path(__file__).with_name("exam-check")))
with tempfile.TemporaryDirectory() as tmp:
    if exam["replaceable"](path) and path not in exam["registry"]():
        for source, name in ((base, "base"), (theirs, "theirs")):
            (Path(tmp) / name).write_bytes(
                exam["normalized_bytes"](source.read_bytes())
            )
        base, theirs = Path(tmp) / "base", Path(tmp) / "theirs"
    result = subprocess.run(
        [
            "git",
            "merge-file",
            "--marker-size",
            size,
            "-L",
            "ours",
            "-L",
            "base",
            "-L",
            "theirs",
            "--",
            ours,
            base,
            theirs,
        ]
    )
sys.exit(result.returncode)
