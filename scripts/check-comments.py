import argparse
from collections import Counter
from dataclasses import dataclass
from io import BytesIO
import os
from pathlib import Path
import re
import subprocess
import textwrap
import tokenize

from tree_sitter import Language, Parser
import tree_sitter_bash
import tree_sitter_swift
import tree_sitter_yaml

from swift_headers import HEADER_LINES, copyright_notice, has_valid_header, requires_header


PARSERS = {
    ".sh": Parser(Language(tree_sitter_bash.language())),
    ".swift": Parser(Language(tree_sitter_swift.language())),
    ".yaml": Parser(Language(tree_sitter_yaml.language())),
}
PARSERS[".yml"] = PARSERS[".yaml"]
ROOT = Path(__file__).resolve().parent.parent
SWIFT_TOOLS_VERSION = re.compile(rb"//\s*swift-tools-version:\s*\d+\.\d+(?:\.\d+)?\s*")


@dataclass(frozen=True)
class Comment:
    line: int
    text: bytes


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def paths(output):
    return [os.fsdecode(path) for path in output.split(b"\0") if path]


def syntax(path):
    if path.startswith(".githooks/"):
        return ".sh"
    if Path(path).name in (".gitignore", ".swiftformat") or path.endswith("-requirements.txt"):
        return "hash-config"
    return Path(path).suffix


def parsed_comments(source, parser, workflow=False):
    stack = [parser.parse(source).root_node]
    while stack:
        node = stack.pop()
        if node.type in ("comment", "multiline_comment"):
            yield Comment(node.start_point.row + 1, node.text)
            continue
        if workflow and node.type == "block_mapping_pair":
            key = node.child_by_field_name("key")
            value = node.child_by_field_name("value")
            if key and key.text == b"run" and value and value.type == "block_node":
                scalar = next((child for child in value.named_children if child.type == "block_scalar"), None)
                if scalar and scalar.text.startswith(b"|"):
                    body = textwrap.dedent(scalar.text.decode().partition("\n")[2]).encode()
                    for comment in parsed_comments(body, PARSERS[".sh"]):
                        yield Comment(scalar.start_point.row + 1 + comment.line, comment.text)
        stack.extend(reversed(node.named_children))


def comments(path, source, notice):
    language = syntax(path)
    if language == ".py":
        found = (Comment(token.start[0], token.string.encode())
                 for token in tokenize.tokenize(BytesIO(source).readline) if token.type == tokenize.COMMENT)
    elif language == "hash-config":
        lines = source.splitlines()
        if Path(path).name != ".gitignore":
            lines = [line.lstrip() for line in lines]
        found = (Comment(line, text) for line, text in enumerate(lines, 1) if text.startswith(b"#"))
    elif language in PARSERS:
        found = parsed_comments(source, PARSERS[language], path.startswith(".github/workflows/"))
    else:
        return []

    header = requires_header(path) and has_valid_header(path, source.decode(), notice)
    result = []
    for comment in found:
        if header and comment.line < HEADER_LINES:
            continue
        if comment.line == 1:
            if language in (".sh", ".py") and source.startswith(b"#!"):
                continue
            if path == "Package.swift" and SWIFT_TOOLS_VERSION.fullmatch(comment.text):
                continue
        result.append(comment)
    return sorted(result, key=lambda comment: comment.line)


def main():
    parser = argparse.ArgumentParser(description="Reject source comments added since a Git baseline.")
    parser.add_argument("--base", help="Git ref that supplies the existing comments")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--staged", action="store_true", help="check staged changes only")
    mode.add_argument("--inventory", action="store_true", help="list all comments in the worktree")
    args = parser.parse_args()

    if args.staged:
        current = paths(git("diff", "--cached", "--name-only", "--diff-filter=ACMRT", "--no-renames", "-z"))
    else:
        current = paths(git("ls-files", "--cached", "--others", "--exclude-standard", "-z"))
    base_tree = None
    if args.base:
        base_tree = git("rev-parse", "--verify", "--end-of-options", f"{args.base}^{{tree}}").decode().strip()
    baseline = set(paths(git("ls-tree", "-r", "--name-only", "-z", base_tree))) if base_tree else set()
    license_file = ROOT / "LICENSE"
    if args.staged:
        stage_paths = set(paths(git("ls-files", "--cached", "-z", "--", "LICENSE")))
        license_text = git("show", ":LICENSE").decode() if "LICENSE" in stage_paths else ""
    else:
        license_text = license_file.read_text() if license_file.is_file() else ""
    notice = copyright_notice(license_text)
    base_notice = copyright_notice(git("show", f"{base_tree}:LICENSE").decode()) if "LICENSE" in baseline else None
    violations = 0
    for path in sorted(set(current)):
        if syntax(path) not in (*PARSERS, ".py", "hash-config"):
            continue
        file = ROOT / path
        if not args.staged and (not file.is_file() or file.is_symlink()):
            continue
        source = git("show", f":{path}") if args.staged else file.read_bytes()
        found = comments(path, source, notice)
        if args.inventory:
            for comment in found:
                print(f"{path}:{comment.line}: {comment.text.decode(errors='replace')}")
            continue
        allowance = Counter()
        if found and path in baseline:
            original = git("show", f"{base_tree}:{path}")
            allowance.update(comment.text for comment in comments(path, original, base_notice))
        for comment in found:
            if allowance[comment.text]:
                allowance[comment.text] -= 1
            else:
                print(f"{path}:{comment.line}: error: New code comment. Record non-obvious decisions in an ADR.")
                violations += 1
    return int(violations > 0)


if __name__ == "__main__":
    raise SystemExit(main())
