from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest


CHECKER = Path(__file__).resolve().parents[2] / "scripts/check-comments.py"
NOTICE = "Copyright (c) 2026 Ankit Goyal"


class CommentLintTests(unittest.TestCase):
    def setUp(self):
        directory = self.enterContext(TemporaryDirectory())
        self.root = Path(directory)
        (self.root / "scripts").mkdir()
        for script in (CHECKER, CHECKER.with_name("swift_headers.py")):
            shutil.copy(script, self.root / "scripts")
        self.write("LICENSE", f"{NOTICE}\n")
        self.git("init", "-q")

    def git(self, *arguments):
        subprocess.run(["git", *arguments], cwd=self.root, check=True, capture_output=True)

    def commit(self):
        self.git("add", ".")
        self.git("-c", "user.name=Lint Tests", "-c", "user.email=lint@example.test", "commit", "-qm", "Fixture")

    def lint(self, *arguments):
        return subprocess.run(
            [sys.executable, "scripts/check-comments.py", *arguments],
            cwd=self.root, capture_output=True, text=True,
        )

    def write(self, path, source):
        file = self.root / path
        file.parent.mkdir(exist_ok=True, parents=True)
        file.write_text(source)

    def test_finds_comments_without_flagging_literals_or_directives(self):
        self.write("Package.swift", '// swift-tools-version: 6.0\nlet url = #"https://host/#anchor"#\n')
        self.write("model.swift", 'let value = 1 /* outer /* inner */ body */\n')
        self.write("example.py", 'text = "# string"  # trailing\n')
        self.write("example.sh", '#!/bin/sh\ncat <<EOF\n# payload\nEOF\necho "# string" # trailing\n')
        self.write(".github/workflows/test.yml", '- run: | # YAML\n    echo "# literal" # shell\n')

        result = self.lint("--inventory")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines(), [
            ".github/workflows/test.yml:1: # YAML",
            ".github/workflows/test.yml:2: # shell",
            "example.py:1: # trailing",
            "example.sh:5: # trailing",
            "model.swift:1: /* outer /* inner */ body */",
        ])

    def test_allows_gitignore_comments_and_checks_lint_configuration(self):
        self.write(".gitignore", "# Build products\n.build/\n")
        self.write("Sources/.gitignore", "# Local files\nlocal.swift\n")
        self.assertEqual(self.lint().returncode, 0)
        self.assertEqual(self.lint("--inventory").stdout, "")

        self.write(".swiftformat", "  # Formatting comment\n")
        result = self.lint()
        self.assertEqual(result.returncode, 1)
        self.assertIn(".swiftformat:1: error: New code comment", result.stdout)

    def test_ratchet_rejects_duplicates_and_edits_and_accepts_deletion(self):
        self.write("model.swift", "// existing\nlet value = 1\n")
        self.commit()

        self.write("model.swift", "\n// existing\nlet value = 1\n")
        self.assertEqual(self.lint("--base", "HEAD").returncode, 0)
        for changed in ("// existing\n// existing\n", "// edited\n"):
            with self.subTest(changed=changed):
                self.write("model.swift", changed + "let value = 1\n")
                self.assertEqual(self.lint("--base", "HEAD").returncode, 1)

        self.write("model.swift", "let value = 1\n")
        self.assertEqual(self.lint("--base", "HEAD").returncode, 0)
        self.commit()
        self.write("model.swift", "// existing\nlet value = 1\n")
        self.assertEqual(self.lint("--base", "HEAD").returncode, 1)

    def test_exempts_only_the_valid_leading_swift_header(self):
        path = "Sources/Model.swift"
        header = (
            "//\n//  Model.swift\n//  Unaru\n//\n"
            f"//  Created by Test Author on 2026/12/01.\n//\n//  {NOTICE}\n//\n\n"
        )
        source = "let value = 1\n"
        self.commit()
        self.write(path, header + source)
        self.assertEqual(self.lint().returncode, 0)
        self.git("add", path)
        self.assertEqual(self.lint("--base", "HEAD", "--staged").returncode, 0)

        self.write(path, header + "// ordinary comment\n" + source)
        result = self.lint("--inventory")
        self.assertEqual(result.stdout, f"{path}:10: // ordinary comment\n")
        self.assertEqual(self.lint().returncode, 1)
        for invalid in ("\n" + header, header.replace("Model.swift", "Different.swift"),
                        header.replace("2026/12/01", "2026/02/30"), header.replace(NOTICE, "Other notice")):
            with self.subTest(invalid=invalid):
                self.write(path, invalid + source)
                self.assertEqual(self.lint().returncode, 1)

    def test_staged_check_ignores_unstaged_comments(self):
        self.write("model.swift", "let value = 1\n")
        self.commit()
        self.write("model.swift", "let value = 2\n")
        self.git("add", "model.swift")
        self.write("model.swift", "let value = 2  // unstaged\n")

        self.assertEqual(self.lint("--base", "HEAD", "--staged").returncode, 0)
        self.assertEqual(self.lint("--base", "HEAD").returncode, 1)
