from pathlib import Path
import stat
import subprocess
import tempfile
import unittest

TEMPLATE = Path(__file__).resolve().parents[2] / "scripts/wizard-template.sh"


class WriteEnvironmentTests(unittest.TestCase):
    def setUp(self):
        workspace = tempfile.TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.directory = Path(workspace.name)
        self.env_file = self.directory / ".env"

    def run_write(self):
        return subprocess.run(
            ["/bin/bash", "-s", "--", str(TEMPLATE)],
            cwd=self.directory,
            env={"PATH": f"{self.directory}:/usr/bin:/bin", "ENV_FILE": str(self.env_file)},
            input='source "$1"\nif write_env TOKEN "it\x27s new"; then exit 0; else exit 1; fi\n',
            text=True,
            capture_output=True,
            timeout=5,
        )

    def test_replaces_file_with_owner_only_copy(self):
        self.env_file.write_text("KEEP=old\nTOKEN=stale\nTOKEN=duplicate\n")
        self.env_file.chmod(0o644)
        with self.env_file.open() as previous:
            result = self.run_write()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(previous.read(), "KEEP=old\nTOKEN=stale\nTOKEN=duplicate\n")
        self.assertEqual(self.env_file.read_text(), "KEEP=old\nTOKEN='it'\\''s new'\n")
        self.assertEqual(stat.S_IMODE(self.env_file.stat().st_mode), 0o600)

    def test_creates_file_and_upserts_its_only_key(self):
        for _ in range(2):
            result = self.run_write()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(self.env_file.read_text(), "TOKEN='it'\\''s new'\n")
            self.assertEqual(stat.S_IMODE(self.env_file.stat().st_mode), 0o600)
        self.assertEqual(list(self.directory.glob(".env*")), [self.env_file])

    def test_rejects_existing_and_dangling_symlinks(self):
        target = self.directory / "target"
        self.env_file.symlink_to(target)
        result = self.run_write()
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(target.exists())

        target.write_text("TOKEN=old\n")
        result = self.run_write()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.env_file.readlink(), target)
        self.assertEqual(target.read_text(), "TOKEN=old\n")

    def test_failed_update_preserves_destination_and_removes_temp_file(self):
        self.env_file.write_text("KEEP=old\nTOKEN=old\n")
        for command, script in (
            ("grep", "printf 'partial output\\n'\nexit 2\n"),
            ("mv", "exit 1\n"),
        ):
            with self.subTest(command=command):
                stub = self.directory / command
                stub.write_text("#!/bin/bash\n" + script)
                stub.chmod(0o700)
                result = self.run_write()
                stub.unlink()
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("wrote", result.stdout)
                self.assertEqual(self.env_file.read_text(), "KEEP=old\nTOKEN=old\n")
                self.assertEqual(list(self.directory.glob(".env*")), [self.env_file])

    def test_backticks_in_double_quoted_defaults_do_not_prefill(self):
        for value, expected_code, expected_output in (
            ('"plain text"', 0, "plain text"),
            ('"`example`"', 1, ""),
            ("'`example`'", 0, "`example`"),
        ):
            with self.subTest(value=value):
                self.env_file.write_text(f"TOKEN={value}\n")
                result = subprocess.run(
                    ["/bin/bash", "-s", "--", str(TEMPLATE)],
                    cwd=self.directory,
                    env={"PATH": "/usr/bin:/bin", "ENV_FILE": str(self.env_file)},
                    input='source "$1"\n_existing TOKEN\n',
                    text=True,
                    capture_output=True,
                    timeout=5,
                )
                self.assertEqual(result.returncode, expected_code, result.stderr)
                self.assertEqual(result.stdout, expected_output)


if __name__ == "__main__":
    unittest.main()
