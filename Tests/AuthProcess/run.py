"""Build and exercise the Auth CLI with disposable store, Kite, and browser fixtures.

Run with python3 Tests/AuthProcess/run.py on macOS, separately from swift test
because both suites use the registered callback port.
"""

import errno
import json
import os
from pathlib import Path
import pty
import select
import shutil
import signal
import socket
import subprocess
import tempfile
import termios
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]
TIMEOUT = 5
BUSY = b"Another Unaru auth command is running."
API_KEY = b"disposable-api-key"
API_SECRET = b"disposable-api-secret"
ACCESS_TOKEN = b"disposable-access-token"


def read_chunk(fd, deadline):
    ready, _, _ = select.select([fd], [], [], max(0, deadline - time.monotonic()))
    if not ready:
        raise AssertionError("Timed out waiting for Auth CLI output")
    try:
        return os.read(fd, 4096)
    except OSError as error:
        if error.errno != errno.EIO:
            raise
        return b""  # A closed PTY can report EIO instead of EOF.


def read_until(fd, marker, transcript):
    deadline = time.monotonic() + TIMEOUT
    while marker not in transcript:
        chunk = read_chunk(fd, deadline)
        if not chunk:
            raise AssertionError(f"Did not receive {marker!r}")
        transcript.extend(chunk)


class AuthProcessTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        workspace = tempfile.TemporaryDirectory()
        cls.addClassCleanup(workspace.cleanup)
        package = Path(workspace.name)
        shutil.copytree(ROOT / "Sources", package / "Sources")
        for name in ("Package.swift", "Package.resolved"):
            shutil.copy(ROOT / name, package)
        # Retain the SwiftPM test target without copying the full test suite.
        tests = package / "Tests" / "UnaruTests"
        tests.mkdir(parents=True)
        (tests / "Placeholder.swift").touch()
        auth_shared = package / "Sources" / "Unaru" / "Auth" / "Shared"
        shutil.copy(Path(__file__).with_name("AuthEnvironment.swift"), auth_shared)
        build = ["swift", "build", "--security-path", str(ROOT / ".build" / "security")]
        subprocess.run(build, cwd=package, check=True)
        products = subprocess.check_output([*build, "--show-bin-path"], cwd=package, text=True)
        cls.executable = str(Path(products.strip()) / "unaru")

    def setUp(self):
        state = tempfile.TemporaryDirectory()
        self.addCleanup(state.cleanup)
        self.state = Path(state.name)

    def command(self, name):
        return [self.executable, "auth", name]

    def run_auth(self, name, stdin=subprocess.DEVNULL):
        # Prevent the setup wizard from finding a real browser opener.
        return subprocess.run(self.command(name), cwd=self.state, stdin=stdin,
                              env={"PATH": ""}, capture_output=True, timeout=TIMEOUT)

    def assert_hidden(self, output):
        for credential in (API_KEY, API_SECRET, ACCESS_TOKEN):
            self.assertTrue(credential not in output, "A disposable credential appeared in output")

    def test_pending_kite_response_excludes_other_auth_commands(self):
        for command in ("status", "logout"):
            with self.subTest(command=command):
                (self.state / "credentials.json").write_text(json.dumps({
                    "apiKey": API_KEY.decode(), "apiSecret": API_SECRET.decode(),
                }))
                (self.state / "access-token").write_bytes(ACCESS_TOKEN)
                with subprocess.Popen(self.command(command), cwd=self.state, stdin=subprocess.PIPE,
                                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as pending:
                    try:
                        output = bytearray()
                        read_until(pending.stdout.fileno(), b"Kite fixture received request.", output)
                        for competing in ("status", "logout", "login"):
                            result = self.run_auth(competing)
                            self.assert_busy(result)
                        master, slave = pty.openpty()
                        try:
                            self.assert_busy(self.run_auth("setup", stdin=slave))
                        finally:
                            os.close(slave)
                            os.close(master)
                        rest, _ = pending.communicate(input=b"respond\n", timeout=TIMEOUT)
                    finally:
                        if pending.poll() is None:
                            pending.kill()
                output.extend(rest)
                self.assert_hidden(output)
                if command == "status":
                    self.assertEqual(pending.returncode, 1)
                    self.assertIn(b"Kite Session expired or is invalid.", output)
                else:
                    self.assertEqual(pending.returncode, 0)
                    self.assertIn(b"Signed out of Kite.", output)
                signed_out = self.run_auth("status")
                self.assertEqual(signed_out.returncode, 1)
                self.assertIn(b"Signed out.", signed_out.stderr)

    def assert_busy(self, result):
        self.assert_hidden(result.stdout + result.stderr)
        self.assertEqual(result.returncode, 1)
        self.assertIn(BUSY, result.stderr)
        self.assertEqual(result.stdout, b"")

    def test_login_hides_credentials_and_ctrl_c_releases_the_port_and_lock(self):
        pid, terminal = pty.fork()
        if pid == 0:
            os.chdir(self.state)
            os.execv(self.executable, self.command("login"))

        reaped = False
        output = bytearray()
        try:
            read_until(terminal, b"Kite Connect API key: ", output)
            self.assertFalse(termios.tcgetattr(terminal)[3] & termios.ECHO)
            os.write(terminal, API_KEY + b"\n")
            read_until(terminal, b"Kite Connect API secret: ", output)
            self.assertFalse(termios.tcgetattr(terminal)[3] & termios.ECHO)
            os.write(terminal, API_SECRET + b"\n")
            read_until(terminal, b"Complete sign-in in your browser. Press Control-C to cancel.", output)
            self.assertTrue(termios.tcgetattr(terminal)[3] & termios.ECHO)
            self.assert_busy(self.run_auth("status"))
            os.write(terminal, b"\x03")
            deadline = time.monotonic() + TIMEOUT
            while chunk := read_chunk(terminal, deadline):
                output.extend(chunk)
            _, status = os.waitpid(pid, 0)
            reaped = True
        finally:
            os.close(terminal)
            if not reaped:
                try:
                    os.kill(pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                os.waitpid(pid, 0)

        self.assert_hidden(output)
        self.assertEqual(os.waitstatus_to_exitcode(status), -signal.SIGINT)

        # An unrelated listener still gets the port-specific error on retry.
        with socket.socket() as listener:
            listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            listener.bind(("127.0.0.1", 8765))
            listener.listen()
            busy_port = self.run_auth("login")
            self.assert_hidden(busy_port.stdout + busy_port.stderr)
            self.assertEqual(busy_port.returncode, 1)
            self.assertIn(b"Port 8765 is already in use.", busy_port.stderr)
            self.assertEqual(busy_port.stdout, b"")

        signed_out = self.run_auth("status")
        self.assertEqual(signed_out.returncode, 1)
        self.assertIn(b"Signed out.", signed_out.stderr)
        logout = self.run_auth("logout")
        self.assertEqual(logout.returncode, 0)
        self.assertEqual(logout.stdout, b"No Kite Session is saved.\n")


if __name__ == "__main__":
    unittest.main()
