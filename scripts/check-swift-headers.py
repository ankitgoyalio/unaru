import argparse
import os
from pathlib import Path
import subprocess

from swift_headers import copyright_notice, has_valid_header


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

    notice = copyright_notice(read_source(Path("LICENSE")))
    if notice is None:
        print("LICENSE: error: Could not find the copyright notice for Swift headers.")
        return 1

    invalid_files = [path for path in swift_files if not has_valid_header(path, read_source(path), notice)]
    for path in invalid_files:
        print(f"{path}:1: error: Missing or invalid Unaru file header.")
    print(f"Checked {len(swift_files)} Swift headers. {len(invalid_files)} invalid.")
    return int(bool(invalid_files))


if __name__ == "__main__":
    raise SystemExit(main())
