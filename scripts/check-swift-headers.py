import argparse
from datetime import date
import os
from pathlib import Path
import re
import subprocess


def has_valid_header(path, source, copyright_notice):
    lines = source.splitlines()[:9]
    if lines[:4] != ["//", f"//  {path.name}", "//  Unaru", "//"]:
        return False
    if lines[5:] != ["//", f"//  {copyright_notice}", "//", ""]:
        return False

    creation = re.fullmatch(
        r"//  Created by \S(?:.*\S)? on ([0-9]{4}/[0-9]{2}/[0-9]{2})\.", lines[4]
    )
    if creation is None:
        return False
    try:
        date.fromisoformat(creation[1].replace("/", "-"))
    except ValueError:
        return False
    return True


def staged_files(root):
    changed_paths = subprocess.check_output(
        ["git", "diff", "--cached", "--name-only", "--diff-filter=ACMRT", "-z", "--", "Sources/", "Tests/"],
        cwd=root,
    )
    return sorted(
        Path(os.fsdecode(path)) for path in changed_paths.split(b"\0") if path.endswith(b".swift")
    )


def main():
    parser = argparse.ArgumentParser(description="Check Unaru Swift file headers.")
    parser.add_argument("--staged", action="store_true", help="Check only staged Swift files.")
    args = parser.parse_args()
    root = Path(__file__).resolve().parent.parent

    if args.staged:
        swift_files = staged_files(root)
    else:
        swift_files = sorted(
            path.relative_to(root)
            for directory in ("Sources", "Tests")
            for path in (root / directory).rglob("*.swift")
        )
    if args.staged and not swift_files:
        return 0

    def read_source(path):
        if args.staged:
            return subprocess.check_output(["git", "show", f":{path}"], cwd=root, encoding="utf-8")
        return (root / path).read_text(encoding="utf-8")

    license_lines = read_source(Path("LICENSE")).splitlines()
    copyright_notice = next(
        (line for line in license_lines if line.startswith("Copyright (c) ")), None
    )
    if copyright_notice is None:
        print("LICENSE: error: Could not find the copyright notice for Swift headers.")
        return 1

    invalid_files = [path for path in swift_files if not has_valid_header(path, read_source(path), copyright_notice)]
    for path in invalid_files:
        print(f"{path}:1: error: Missing or invalid Unaru file header.")
    print(f"Checked {len(swift_files)} Swift headers. {len(invalid_files)} invalid.")
    return int(bool(invalid_files))


if __name__ == "__main__":
    raise SystemExit(main())
