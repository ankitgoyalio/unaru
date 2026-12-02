from contextlib import contextmanager
import errno
import json
import os
from pathlib import Path
import pty
import re
import runpy
import select
import signal
import socket
import stat
import subprocess
import tempfile
import termios
import time
import unittest
from urllib.parse import parse_qs, urlsplit
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[2]
TIMEOUT = 5
BUSY = b"Another Unaru auth command is running."
API_KEY = b"disposable-api-key"
API_SECRET = b"disposable-api-secret"
ACCESS_TOKEN = b"disposable-access-token"
REQUEST_TOKEN = b"disposable-request-token"
PASTE_PROMPT = b"paste its full URL here and press Return"
CALLBACK = "http://127.0.0.1:8765/kite/callback"
APPLICATION_CREDENTIALS = b"KITE_API_KEY=" + API_KEY + b"\nKITE_API_SECRET=" + API_SECRET + b"\n"
EXAMPLE_ORDER = {
    "order_id": "O-3", "placed_by": "AB1234", "status": "OPEN",
    "order_timestamp": "2026-12-01 10:32:11", "exchange_timestamp": "2026-12-01 10:32:12",
    "variety": "regular", "exchange": "NSE", "tradingsymbol": "INFY",
    "instrument_token": 408065, "order_type": "LIMIT", "transaction_type": "BUY",
    "validity": "DAY", "product": "CNC", "quantity": 12.0, "disclosed_quantity": 0,
    "price": 1456.5, "trigger_price": 0, "average_price": 1456.5,
    "filled_quantity": 3.125, "pending_quantity": 8.875, "cancelled_quantity": 0,
}
ORDER_BOOK = [
    EXAMPLE_ORDER,
    {**EXAMPLE_ORDER, "order_id": "O-1", "order_timestamp": "2026-12-01 09:25:09",
     "tradingsymbol": "TCS", "exchange": "BSE", "transaction_type": "SELL", "status": "COMPLETE",
     "quantity": 2, "filled_quantity": 2, "pending_quantity": 0},
    {**EXAMPLE_ORDER, "order_id": "O-5", "order_timestamp": "2026-12-01 12:00:00",
     "status": "CANCELLED", "filled_quantity": 0, "pending_quantity": 0, "cancelled_quantity": 12},
    {**EXAMPLE_ORDER, "order_id": "O-2", "order_timestamp": "2026-12-01 09:59:30",
     "status": "REJECTED", "exchange_timestamp": None, "filled_quantity": 0, "pending_quantity": 0},
    {**EXAMPLE_ORDER, "order_id": "O-4", "order_timestamp": "2026-12-01 11:01:02",
     "status": "REVIEW In Progress", "filled_quantity": 0, "pending_quantity": 12},
]
ORDERS_MODES = ((), ("--json",))
HOLDINGS_MODES = ((), ("--json",), ("--details",), ("--details", "--json"))
EXAMPLE_HOLDING = {
    "tradingsymbol": "INFY", "exchange": "NSE", "instrument_token": 408065,
    "isin": "INE009A01021", "product": "CNC", "price": 0, "quantity": 12,
    "used_quantity": 0, "t1_quantity": 3, "realised_quantity": 12,
    "authorised_quantity": 0, "opening_quantity": 12,
    "collateral_quantity": 0, "discrepancy": False, "average_price": 1456.2345,
    "last_price": 1485.50, "close_price": 1475.00, "pnl": -16.75,
}
DETAILED_HOLDING = {
    **EXAMPLE_HOLDING, "used_quantity": 2, "short_quantity": 0, "discrepancy": True,
    "day_change": 0, "day_change_percentage": -1.25, "collateral_quantity": 4,
    "collateral_type": "pledged", "authorised_quantity": 5,
    "authorised_date": "2025-01-17 00:00:00",
    "authorisation": {"debit": {"2025-01-17 00:00:00": 5, "2025-01-16 00:00:00": 0}},
    "mtf": {"quantity": 6, "used_quantity": 1, "average_price": 1400.25,
            "value": 8401.50, "initial_margin": 0},
}


def read_chunk(fd, deadline):
    ready, _, _ = select.select([fd], [], [], max(0, deadline - time.monotonic()))
    if not ready:
        raise AssertionError("Timed out waiting for Auth CLI output")
    try:
        return os.read(fd, 4096)
    except OSError as error:
        if error.errno != errno.EIO:
            raise
        return b""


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
        scratch = tempfile.TemporaryDirectory()
        cls.addClassCleanup(scratch.cleanup)
        environment = {**os.environ, "UNARU_BUILD_AUTH_PROCESS_FIXTURE": "1"}
        build = [
            "swift", "build", "--product", "unaru", "--scratch-path", scratch.name,
            "--security-path", str(ROOT / ".build" / "security"),
            "--only-use-versions-from-resolved-file",
        ]
        subprocess.run(build, cwd=ROOT, env=environment, check=True)
        products = subprocess.check_output(
            [*build, "--show-bin-path"], cwd=ROOT, env=environment, text=True,
        )
        cls.executable = str(Path(products.strip()) / "unaru")

    def setUp(self):
        state = tempfile.TemporaryDirectory()
        self.addCleanup(state.cleanup)
        self.state = Path(state.name)
        self.auth_directory = self.state / ".unaru"
        self.credentials_path = self.auth_directory / ".env"
        self.token_path = self.auth_directory / "access-token"

    def command(self, name):
        return [self.executable, "auth", name]

    def save_credentials(self, contents=APPLICATION_CREDENTIALS):
        self.auth_directory.mkdir(mode=0o700, exist_ok=True)
        self.credentials_path.write_bytes(contents)
        self.credentials_path.chmod(0o600)

    def save_session(self):
        self.save_credentials()
        self.token_path.write_bytes(ACCESS_TOKEN)
        self.token_path.chmod(0o600)

    def set_kite_response(self, body, status=200):
        (self.state / "kite-response.json").write_text(json.dumps({
            "status": status, "body": json.dumps(body),
        }))
        (self.state / "kite-requests.jsonl").write_text("")

    def kite_requests(self):
        return [
            json.loads(line)
            for line in (self.state / "kite-requests.jsonl").read_text().splitlines()
        ]

    def run_read_command(self, name, *flags):
        return subprocess.run([self.executable, name, *flags], cwd=self.state,
                              stdin=subprocess.DEVNULL, capture_output=True, timeout=TIMEOUT)

    def assert_kite_get(self, path):
        self.assertEqual(self.kite_requests(), [{
            "method": "GET",
            "url": f"https://api.kite.trade{path}",
            "authorization": f"token {API_KEY.decode()}:{ACCESS_TOKEN.decode()}",
        }])

    def assert_read_failure(self, result, diagnostic):
        self.assert_hidden(result.stdout + result.stderr)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, b"")
        self.assertIn(diagnostic, result.stderr)

    def assert_holdings_table(self, header, row):
        self.assertEqual(re.split(r" {2,}", header), [
            "Symbol", "Exchange", "Qty", "T1 Qty", "Avg Buy Price", "Last Price", "P&L",
        ])
        self.assertEqual(row.split(), ["INFY", "NSE", "12", "3", "1456.2345", "1485.50", "-16.75"])

    def assert_saved_session(self):
        self.assertEqual(self.token_path.read_bytes(), ACCESS_TOKEN)
        self.assertEqual(self.credentials_path.read_bytes(), APPLICATION_CREDENTIALS)
        self.assertEqual(stat.S_IMODE(self.auth_directory.stat().st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(self.credentials_path.stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(self.token_path.stat().st_mode), 0o600)

    def run_auth(self, name, stdin=subprocess.DEVNULL):
        return subprocess.run(self.command(name), cwd=self.state, stdin=stdin,
                              env={"PATH": ""}, capture_output=True, timeout=TIMEOUT)

    def assert_hidden(self, output, *, allow_api_key=False):
        credentials = (API_SECRET, ACCESS_TOKEN, REQUEST_TOKEN)
        if not allow_api_key:
            credentials += (API_KEY,)
        for credential in credentials:
            self.assertTrue(credential not in output, "A disposable credential appeared in output")

    def set_position_views(self, *, empty_net=False):
        short = {
            "tradingsymbol": "TCS", "exchange": "NSE", "instrument_token": 2953217,
            "product": "MIS", "quantity": -3, "overnight_quantity": 0, "multiplier": 1,
            "average_price": 250.12345, "close_price": 249, "last_price": 249.5,
            "value": 750.37035, "pnl": 1.87035, "m2m": 1.87035,
            "unrealised": 1.87035, "realised": 0,
            "buy_quantity": 0, "buy_price": 0, "buy_value": 0, "buy_m2m": 0,
            "sell_quantity": 3, "sell_price": 250.12345, "sell_value": 750.37035,
            "sell_m2m": 750.37035, "day_buy_quantity": 0, "day_buy_price": 0,
            "day_buy_value": 0, "day_sell_quantity": 3, "day_sell_price": 250.12345,
            "day_sell_value": 750.37035,
        }
        closed = {
            **short, "tradingsymbol": "INFY", "exchange": "BSE", "product": "CNC",
            "quantity": 0, "average_price": 0, "last_price": 1500, "pnl": -7.2,
        }
        long = {
            **short, "product": "NRML", "quantity": 6, "average_price": 248, "pnl": 9,
        }
        day_only = {**short, "tradingsymbol": "SBIN"}
        self.set_kite_response({
            "status": "success", "data": {"net": [] if empty_net else [short, closed, long], "day": [day_only]},
        })

    def test_positions_table_shows_net_rows_in_kite_order_including_closed_positions(self):
        self.save_session()
        self.set_position_views()

        result = self.run_read_command("positions")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        header, *rows = result.stdout.decode().splitlines()
        self.assertEqual(re.split(r" {2,}", header), [
            "Symbol", "Exchange", "Product", "Qty", "Avg Price", "Last Price", "P&L",
        ])
        self.assertEqual([row.split() for row in rows], [
            ["TCS", "NSE", "MIS", "-3", "250.12345", "249.50", "1.87035"],
            ["INFY", "BSE", "CNC", "0", "0.00", "1500.00", "-7.20"],
            ["TCS", "NSE", "NRML", "6", "248.00", "249.50", "9.00"],
        ])
        self.assert_kite_get("/portfolio/positions")
        self.assert_saved_session()

    def test_positions_json_preserves_the_net_rows_and_numeric_types(self):
        self.save_session()
        self.set_position_views()

        result = self.run_read_command("positions", "--json")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        positions = json.loads(result.stdout)
        self.assertEqual(positions, [
            {"tradingSymbol": "TCS", "exchange": "NSE", "product": "MIS", "quantity": -3,
             "averagePrice": 250.12345, "lastPrice": 249.5, "pnl": 1.87035},
            {"tradingSymbol": "INFY", "exchange": "BSE", "product": "CNC", "quantity": 0,
             "averagePrice": 0, "lastPrice": 1500, "pnl": -7.2},
            {"tradingSymbol": "TCS", "exchange": "NSE", "product": "NRML", "quantity": 6,
             "averagePrice": 248, "lastPrice": 249.5, "pnl": 9},
        ])
        for position in positions:
            self.assertIs(type(position["quantity"]), int)
            for field in ("averagePrice", "lastPrice", "pnl"):
                self.assertIn(type(position[field]), (int, float))
        self.assert_kite_get("/portfolio/positions")
        self.assert_saved_session()

    def test_positions_reports_an_empty_net_view_even_with_day_activity(self):
        self.save_session()
        for flags, expected in (((), b"No net positions found.\n"), (("--json",), b"[]\n")):
            with self.subTest(flags=flags):
                self.set_position_views(empty_net=True)

                result = self.run_read_command("positions", *flags)

                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout, expected)
                self.assertEqual(result.stderr, b"")
                self.assert_kite_get("/portfolio/positions")

    def test_positions_help_describes_the_command_and_json_option(self):
        result = self.run_read_command("positions", "--help")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        self.assertIn(b"Show your Net Positions.", result.stdout)
        self.assertIn(b"--json", result.stdout)

    def test_positions_prompts_sign_in_without_making_a_request_when_signed_out(self):
        credentials = self.credentials_path
        self.save_credentials()
        self.set_position_views()

        for flags in ((), ("--json",)):
            with self.subTest(flags=flags):
                result = self.run_read_command("positions", *flags)

                self.assert_read_failure(result, b"unaru auth login")
                self.assertEqual(self.kite_requests(), [])
                self.assertFalse(self.token_path.exists())
                self.assertEqual(credentials.read_bytes(), APPLICATION_CREDENTIALS)

    def test_positions_sanitizes_kite_failures_and_preserves_the_session(self):
        self.save_session()
        secret_message = f"Rejected {API_KEY.decode()}:{ACCESS_TOKEN.decode()} with {API_SECRET.decode()}"
        rejection = {"status": "error", "error_type": "TokenException", "message": secret_message}
        outage = {"status": "error", "error_type": "NetworkException", "message": secret_message}
        cases = (
            (403, rejection, b"unaru auth login"),
            (503, outage, b"Try again"),
            (403, {"message": secret_message}, b"Try again"),
            (200, {"status": "success", "data": {"net": secret_message}}, b"Try again"),
        )
        for status, body, diagnostic in cases:
            for flags in ((), ("--json",)):
                with self.subTest(status=status, flags=flags, error_type=body.get("error_type")):
                    self.set_kite_response(body, status=status)

                    result = self.run_read_command("positions", *flags)

                    self.assert_read_failure(result, diagnostic)
                    if diagnostic == b"Try again":
                        self.assertNotIn(b"unaru auth login", result.stderr)
                    self.assert_kite_get("/portfolio/positions")
                    self.assert_saved_session()

    def test_holdings_displays_kite_values_with_an_authenticated_request(self):
        self.save_session()
        self.set_kite_response({"status": "success", "data": [DETAILED_HOLDING]})

        result = self.run_read_command("holdings")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        header, row = result.stdout.decode().splitlines()
        self.assert_holdings_table(header, row)
        self.assert_hidden(result.stdout)
        self.assert_kite_get("/portfolio/holdings")

    def set_funds_response(self, *, include_commodity):
        equity = {
            "enabled": True, "net": 99725.05,
            "available": {
                "adhoc_margin": 0, "cash": 245431.60, "opening_balance": 0,
                "collateral": 0, "intraday_payin": 0,
            },
            "utilised": {
                "debits": 106716.2345, "exposure": 0, "m2m_realised": 0,
                "m2m_unrealised": 0, "option_premium": 0, "payout": 0, "span": 101989,
                "holding_sales": 0, "turnover": 0, "liquid_collateral": 0,
                "stock_collateral": 0, "delivery": 0,
            },
        }
        data = {}
        if include_commodity:
            data["commodity"] = {
                **equity, "enabled": False, "net": 1500,
                "utilised": {**equity["utilised"], "debits": 25.5},
            }
        data["equity"] = equity
        self.set_kite_response({"status": "success", "data": data})

    def test_funds_table_shows_available_funds_and_used_margin_for_each_segment(self):
        self.save_session()
        self.set_funds_response(include_commodity=True)

        result = self.run_read_command("funds")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        header, equity, commodity = result.stdout.decode().splitlines()
        self.assertEqual(re.split(r" {2,}", header), ["Segment", "Enabled", "Available Funds", "Used Margin"])
        self.assertEqual(equity.split(), ["equity", "Yes", "99725.05", "106716.2345"])
        self.assertEqual(commodity.split(), ["commodity", "No", "1500.00", "25.50"])
        self.assert_kite_get("/user/margins")
        self.assert_saved_session()

    def test_funds_json_preserves_types_and_reported_values(self):
        self.save_session()
        self.set_funds_response(include_commodity=True)

        result = self.run_read_command("funds", "--json")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        balances = json.loads(result.stdout)
        self.assertEqual(balances, [
            {"segment": "equity", "enabled": True, "availableFunds": 99725.05, "usedMargin": 106716.2345},
            {"segment": "commodity", "enabled": False, "availableFunds": 1500, "usedMargin": 25.5},
        ])
        for balance in balances:
            self.assertIsInstance(balance["enabled"], bool)
        self.assert_kite_get("/user/margins")
        self.assert_saved_session()

    def test_funds_only_shows_equity_when_commodity_is_absent(self):
        self.save_session()
        for flags in ((), ("--json",)):
            with self.subTest(flags=flags):
                self.set_funds_response(include_commodity=False)

                result = self.run_read_command("funds", *flags)

                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stderr, b"")
                if flags:
                    self.assertEqual(json.loads(result.stdout), [
                        {"segment": "equity", "enabled": True, "availableFunds": 99725.05,
                         "usedMargin": 106716.2345},
                    ])
                else:
                    _, equity = result.stdout.decode().splitlines()
                    self.assertEqual(equity.split(), ["equity", "Yes", "99725.05", "106716.2345"])
                self.assert_kite_get("/user/margins")

    def test_funds_prompts_sign_in_without_making_a_request_when_signed_out(self):
        credentials_file = self.credentials_path
        self.save_credentials()
        self.set_funds_response(include_commodity=False)

        for flags in ((), ("--json",)):
            with self.subTest(flags=flags):
                result = self.run_read_command("funds", *flags)

                self.assert_read_failure(result, b"unaru auth login")
                self.assertEqual(self.kite_requests(), [])
                self.assertFalse(self.token_path.exists())
                self.assertEqual(credentials_file.read_bytes(), APPLICATION_CREDENTIALS)

    def test_funds_directs_sign_in_for_a_rejected_kite_session_and_preserves_it(self):
        self.save_session()
        rejection = {
            "status": "error",
            "error_type": "TokenException",
            "message": f"Rejected {API_KEY.decode()}:{ACCESS_TOKEN.decode()}",
        }
        for flags in ((), ("--json",)):
            with self.subTest(flags=flags):
                self.set_kite_response(rejection, status=403)

                result = self.run_read_command("funds", *flags)

                self.assert_read_failure(result, b"unaru auth login")
                self.assert_kite_get("/user/margins")
                self.assert_saved_session()

    def test_funds_reports_retryable_kite_failure_and_preserves_the_session(self):
        self.save_session()
        outage = {
            "status": "error",
            "error_type": "NetworkException",
            "message": f"Unavailable for {API_SECRET.decode()}",
        }
        for flags in ((), ("--json",)):
            with self.subTest(flags=flags):
                self.set_kite_response(outage, status=503)

                result = self.run_read_command("funds", *flags)

                self.assert_read_failure(result, b"Try again")
                self.assertNotIn(b"unaru auth login", result.stderr)
                self.assert_kite_get("/user/margins")
                self.assert_saved_session()

    def test_funds_help_lists_json_without_a_session(self):
        result = self.run_read_command("funds", "--help")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        self.assertIn(b"unaru funds", result.stdout)
        self.assertIn(b"--json", result.stdout)

    def test_holdings_json_returns_the_seven_summary_fields(self):
        self.save_session()
        self.set_kite_response({"status": "success", "data": [DETAILED_HOLDING]})

        result = self.run_read_command("holdings", "--json")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        summary = json.loads(result.stdout)
        self.assertEqual(summary, [{
            "tradingSymbol": "INFY",
            "exchange": "NSE",
            "quantity": 12,
            "t1Quantity": 3,
            "averagePrice": 1456.2345,
            "lastPrice": 1485.50,
            "pnl": -16.75,
        }])
        self.assertIs(type(summary[0]["quantity"]), int)
        self.assertIs(type(summary[0]["t1Quantity"]), int)
        self.assert_hidden(result.stdout)
        self.assert_kite_get("/portfolio/holdings")

    def test_holdings_detailed_json_preserves_kite_values_and_explicit_nulls(self):
        self.save_session()
        sparse_holding = {**EXAMPLE_HOLDING, "collateral_type": None, "day_change_percentage": None, "mtf": None}
        self.set_kite_response({"status": "success", "data": [DETAILED_HOLDING, sparse_holding]})

        result = self.run_read_command("holdings", "--details", "--json")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        populated, unavailable = json.loads(result.stdout)
        self.assertEqual(populated, {
            "tradingSymbol": "INFY", "exchange": "NSE", "quantity": 12, "t1Quantity": 3,
            "averagePrice": 1456.2345, "lastPrice": 1485.50, "pnl": -16.75,
            "isin": "INE009A01021",
            "dayChange": 0, "dayChangePercentage": -1.25,
            "collateralQuantity": 4, "collateralType": "pledged",
            "authorisedQuantity": 5, "authorisedDate": "2025-01-17 00:00:00",
            "authorisation": {"debit": {"2025-01-17 00:00:00": 5, "2025-01-16 00:00:00": 0}},
            "mtf": {"quantity": 6, "usedQuantity": 1, "averagePrice": 1400.25,
                    "value": 8401.50, "initialMargin": 0},
        })
        self.assertEqual(unavailable, {
            **populated,
            "dayChange": None, "dayChangePercentage": None, "collateralQuantity": 0,
            "collateralType": None, "authorisedQuantity": 0, "authorisedDate": None,
            "authorisation": None, "mtf": None,
        })
        self.assertIs(type(populated["authorisedQuantity"]), int)
        self.assertIs(type(populated["mtf"]["usedQuantity"]), int)
        self.assert_hidden(result.stdout)
        self.assert_kite_get("/portfolio/holdings")

    def test_holdings_details_show_reported_values_with_the_summary(self):
        self.save_session()
        self.set_kite_response({"status": "success", "data": [DETAILED_HOLDING]})

        result = self.run_read_command("holdings", "--details")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        header, row, *details = result.stdout.decode().splitlines()
        self.assert_holdings_table(header, row)
        detail_lines = [entry.strip() for entry in details]
        self.assertCountEqual(detail_lines, [
            "ISIN: INE009A01021",
            "Day change: 0.00", "Day change percentage: -1.25%",
            "Collateral quantity: 4", "Collateral type: pledged",
            "Authorised quantity: 5", "Authorised date: 2025-01-17 00:00:00",
            "debit (2025-01-16 00:00:00): 0", "debit (2025-01-17 00:00:00): 5",
            "MTF quantity: 6", "MTF used quantity: 1", "MTF average price: 1400.25",
            "MTF value: 8401.50", "MTF initial margin: 0.00",
        ])
        self.assert_hidden(result.stdout)
        self.assert_kite_get("/portfolio/holdings")

    def test_holdings_details_treat_blank_collateral_type_as_unavailable(self):
        self.save_session()
        holding = {**DETAILED_HOLDING, "collateral_quantity": 0, "collateral_type": ""}
        self.set_kite_response({"status": "success", "data": [holding]})

        for flags in ((), ("--json",)):
            with self.subTest(flags=flags):
                result = self.run_read_command("holdings", "--details", *flags)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stderr, b"")
                if flags:
                    detail, = json.loads(result.stdout)
                    self.assertIsNone(detail["collateralType"])
                    self.assertEqual(detail["collateralQuantity"], 0)
                else:
                    self.assertIn(b"Collateral type: Unavailable", result.stdout)

    def test_live_smoke_check_validates_each_read_table(self):
        smoke = runpy.run_path(str(ROOT / "scripts/check-live-reads.py"))
        self.save_session()
        holdings = {"status": "success", "data": [DETAILED_HOLDING, EXAMPLE_HOLDING]}
        orders = {"status": "success", "data": [
            *ORDER_BOOK, {**EXAMPLE_ORDER, "order_timestamp": "", "status": "REVIEW  In Progress"},
        ]}
        fixtures = {
            "holdings": lambda: self.set_kite_response(holdings),
            "positions": self.set_position_views,
            "funds": lambda: self.set_funds_response(include_commodity=True),
            "orders": lambda: self.set_kite_response(orders),
        }

        for command, *contract in smoke["READS"]:
            with self.subTest(command=command):
                fixtures[command[0]]()
                result = self.run_read_command(*command)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stderr, b"")
                output = result.stdout.decode()
                validate = smoke["valid_table"]
                self.assertTrue(validate(output, *contract))

                lines = output.splitlines()
                lines[1] = re.sub(r"\S+$", "invalid", lines[1])
                self.assertFalse(validate("\n".join(lines), *contract))
                self.assertFalse(validate(lines[0] + "\nrow missing every column\n", *contract))

                if "--details" in command:
                    first, second = output.split("\n\n")
                    self.assertFalse(validate(first + "\n\n" + second.replace("  ISIN: ", "  Other: "), *contract))
                    incomplete_mtf = re.sub(r"^  MTF value: .+\n", "", output, flags=re.MULTILINE)
                    self.assertFalse(validate(incomplete_mtf, *contract))

    def test_all_holdings_modes_report_an_empty_account(self):
        self.save_session()
        for flags in HOLDINGS_MODES:
            with self.subTest(flags=flags):
                self.set_kite_response({"status": "success", "data": []})

                result = self.run_read_command("holdings", *flags)

                self.assertEqual(result.returncode, 0, result.stderr)
                expected = b"[]\n" if "--json" in flags else b"No equity holdings found.\n"
                self.assertEqual(result.stdout, expected)
                self.assertEqual(result.stderr, b"")
                self.assert_kite_get("/portfolio/holdings")

    def test_holdings_prompts_sign_in_without_making_a_request_when_signed_out(self):
        self.save_credentials()
        self.set_kite_response({"status": "success", "data": []})

        for flags in HOLDINGS_MODES:
            with self.subTest(flags=flags):
                result = self.run_read_command("holdings", *flags)

                self.assert_read_failure(result, b"unaru auth login")
                self.assertEqual(self.kite_requests(), [])

    def test_holdings_directs_sign_in_for_a_rejected_kite_session_and_preserves_it(self):
        self.save_session()
        rejection = {
            "status": "error",
            "error_type": "TokenException",
            "message": f"Rejected {API_KEY.decode()}:{ACCESS_TOKEN.decode()}",
        }
        for flags in HOLDINGS_MODES:
            with self.subTest(flags=flags):
                self.set_kite_response(rejection, status=403)

                result = self.run_read_command("holdings", *flags)

                self.assert_read_failure(result, b"unaru auth login")
                self.assert_kite_get("/portfolio/holdings")
                self.assert_saved_session()

    def test_holdings_reports_retryable_kite_failure_and_preserves_the_session(self):
        self.save_session()
        outage = {
            "status": "error",
            "error_type": "NetworkException",
            "message": f"Unavailable for {API_SECRET.decode()}",
        }
        for status, body in ((503, outage), (403, {"message": "Forbidden"})):
            for flags in HOLDINGS_MODES:
                with self.subTest(flags=flags, status=status):
                    self.set_kite_response(body, status=status)

                    result = self.run_read_command("holdings", *flags)

                    self.assert_read_failure(result, b"Try again")
                    self.assertNotIn(b"unaru auth login", result.stderr)
                    self.assert_kite_get("/portfolio/holdings")
                    self.assert_saved_session()

    def test_pending_kite_response_excludes_other_auth_commands(self):
        for command in ("status", "logout"):
            with self.subTest(command=command):
                self.save_session()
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
            read_until(terminal, PASTE_PROMPT, output)
            self.assertFalse(termios.tcgetattr(terminal)[3] & termios.ECHO)
            self.assert_busy(self.run_auth("status"))
            os.write(terminal, b"\x03")
            deadline = time.monotonic() + TIMEOUT
            while chunk := read_chunk(terminal, deadline):
                output.extend(chunk)
            _, status = os.waitpid(pid, 0)
            reaped = True
            self.assertTrue(termios.tcgetattr(terminal)[3] & termios.ECHO)
        finally:
            os.close(terminal)
            if not reaped:
                try:
                    os.kill(pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                os.waitpid(pid, 0)

        self.assert_login_output_private(output)
        self.assertIn(b"Kite sign-in was cancelled.", output)
        self.assertEqual(os.waitstatus_to_exitcode(status), 1)
        self.assertEqual(self.credentials_path.read_bytes(), APPLICATION_CREDENTIALS)
        self.assertEqual(stat.S_IMODE(self.auth_directory.stat().st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(self.credentials_path.stat().st_mode), 0o600)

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

    def assert_login_output_private(self, output):
        self.assert_hidden(output, allow_api_key=True)
        remainder = b"\n".join(line for line in output.splitlines()
                               if not line.startswith(b"https://kite.zerodha.com/connect/login?"))
        self.assertTrue(API_KEY not in remainder, "The API key appeared outside the sign-in link")

    def test_login_privacy_assertion_exempts_only_the_public_api_key(self):
        link = b"https://kite.zerodha.com/connect/login?api_key=" + API_KEY
        self.assert_login_output_private(link + b"\nSigned in.\n")

        for credential in (API_SECRET, ACCESS_TOKEN, REQUEST_TOKEN):
            with self.subTest(credential=credential):
                with self.assertRaises(AssertionError):
                    self.assert_login_output_private(link + b"&extra=" + credential)

        with self.assertRaises(AssertionError):
            self.assert_login_output_private(link + b"\n" + API_KEY)

    def set_login_response(self):
        self.save_credentials()
        self.token_path.unlink(missing_ok=True)
        self.set_kite_response({"status": "success", "data": {
            "user_id": "AB1234", "user_name": "Test User", "user_shortname": "Test",
            "email": "test@example.com", "user_type": "individual", "broker": "ZERODHA",
            "exchanges": [], "products": [], "order_types": [],
            "api_key": API_KEY.decode(), "access_token": ACCESS_TOKEN.decode(),
            "public_token": "test-public", "login_time": "2026-12-01 12:00:00",
            "meta": {"demat_consent": ""},
        }})

    @contextmanager
    def interactive_login(self):
        pid, terminal = pty.fork()
        if pid == 0:
            os.chdir(self.state)
            os.execv(self.executable, self.command("login"))
        try:
            yield pid, terminal, bytearray()
        finally:
            try:
                if os.waitpid(pid, os.WNOHANG)[0] == 0:
                    os.kill(pid, signal.SIGKILL)
                    os.waitpid(pid, 0)
            except ChildProcessError:
                pass
            finally:
                os.close(terminal)

    def callback_url(self, output):
        link = next(line.decode() for line in output.splitlines()
                    if line.startswith(b"https://kite.zerodha.com/connect/login?"))
        state_param, = parse_qs(urlsplit(link).query)["redirect_params"]
        state, = parse_qs(state_param)["state"]
        return f"{CALLBACK}?request_token={REQUEST_TOKEN.decode()}&status=success&state={state}"

    def finish_interactive_login(self, pid, terminal, output, success=True):
        deadline = time.monotonic() + TIMEOUT
        while chunk := read_chunk(terminal, deadline):
            output.extend(chunk)
        _, status = os.waitpid(pid, 0)
        self.assertEqual(os.waitstatus_to_exitcode(status), 0 if success else 1)
        self.assert_login_output_private(output)
        if success:
            self.assert_completed_login(output)

    def assert_completed_login(self, output):
        self.assertIn(b"Signed in as AB1234.", output)
        self.assertEqual(self.kite_requests(), [{
            "method": "POST",
            "url": "https://api.kite.trade/session/token",
        }])
        self.assert_saved_session()

    def test_login_rejects_invalid_and_stale_pastes_then_accepts_a_valid_callback(self):
        self.set_login_response()
        with self.interactive_login() as (pid, terminal, output):
            read_until(terminal, PASTE_PROMPT, output)
            self.assertFalse(termios.tcgetattr(terminal)[3] & termios.ECHO)
            callback = self.callback_url(output)
            for invalid in (
                callback.replace("127.0.0.1", "localhost"),
                callback + "&state=duplicate",
                callback.replace("state=", "state=old-"),
                "https://kite.zerodha.com/connect/login?v=3",
            ):
                start = len(output)
                os.write(terminal, invalid.encode() + b"\n")
                next_output = bytearray()
                read_until(terminal, b"That URL does not match this sign-in attempt.", next_output)
                output.extend(next_output)
                self.assertEqual(self.kite_requests(), [])
                self.assertNotIn(invalid.encode(), output[start:])
            os.write(terminal, callback.encode() + b"&extra=" + b"a" * 1800 + b"\n")
            self.finish_interactive_login(pid, terminal, output)

    def test_login_accepts_loopback_with_a_hidden_prompt_open_or_after_terminal_eof(self):
        for close_input in (False, True):
            with self.subTest(close_input=close_input):
                self.set_login_response()
                with self.interactive_login() as (pid, terminal, output):
                    read_until(terminal, PASTE_PROMPT, output)
                    if close_input:
                        os.write(terminal, b"\x04")
                        read_until(terminal, b"Waiting for the browser callback", output)
                    with urlopen(self.callback_url(output), timeout=TIMEOUT) as response:
                        self.assertEqual(response.status, 200)
                    self.finish_interactive_login(pid, terminal, output)

    def test_login_falls_back_to_hidden_paste_when_the_port_is_busy(self):
        with socket.socket() as listener:
            listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            listener.bind(("127.0.0.1", 8765))
            listener.listen()
            for close_input in (False, True):
                with self.subTest(close_input=close_input):
                    self.set_login_response()
                    with self.interactive_login() as (pid, terminal, output):
                        read_until(terminal, PASTE_PROMPT, output)
                        self.assertIn(b"Open the link on another device", output)
                        self.assertFalse(termios.tcgetattr(terminal)[3] & termios.ECHO)
                        if close_input:
                            os.write(terminal, b"\x04")
                        else:
                            os.write(terminal, self.callback_url(output).encode() + b"\n")
                        self.finish_interactive_login(pid, terminal, output, success=not close_input)
                        if close_input:
                            self.assertIn(b"Retry from an interactive terminal or free port 8765", output)
                            self.assertEqual(self.kite_requests(), [])

    def test_login_accepts_loopback_with_redirected_stdin(self):
        self.set_login_response()
        with subprocess.Popen(self.command("login"), cwd=self.state, stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE) as login:
            try:
                output = bytearray()
                read_until(login.stdout.fileno(), b"https://kite.zerodha.com/connect/login?", output)
                while not output.endswith(b"\n"):
                    output.extend(read_chunk(login.stdout.fileno(), time.monotonic() + TIMEOUT))
                with urlopen(self.callback_url(output), timeout=TIMEOUT) as response:
                    self.assertEqual(response.status, 200)
                stdout, stderr = login.communicate(timeout=TIMEOUT)
            finally:
                if login.poll() is None:
                    login.kill()
            output.extend(stdout)
            self.assertEqual(login.returncode, 0, stderr)
            self.assertEqual(stderr, b"")
            self.assert_login_output_private(output)
            self.assertNotIn(PASTE_PROMPT, output)
            self.assert_completed_login(output)

    def test_login_requires_a_fresh_attempt_after_the_exchange_fails(self):
        self.set_login_response()
        self.set_kite_response({
            "status": "error", "error_type": "TokenException", "message": REQUEST_TOKEN.decode(),
        }, status=403)
        with self.interactive_login() as (pid, terminal, output):
            read_until(terminal, PASTE_PROMPT, output)
            os.write(terminal, self.callback_url(output).encode() + b"\n")
            self.finish_interactive_login(pid, terminal, output, success=False)
            self.assertIn(b"Run unaru auth login to try again.", output)
            self.assertEqual(self.kite_requests(), [{
                "method": "POST",
                "url": "https://api.kite.trade/session/token",
            }])
            self.assertFalse(self.token_path.exists())

    def test_login_rejects_the_removed_no_browser_option(self):
        result = subprocess.run([*self.command("login"), "--no-browser"], cwd=self.state,
                                stdin=subprocess.DEVNULL, capture_output=True, timeout=TIMEOUT)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(b"Unknown option '--no-browser'", result.stderr)
        self.assertEqual(result.stdout, b"")

    def test_auth_loads_literal_env_values_with_blank_lines_and_comments(self):
        self.save_session()
        self.save_credentials(b"# Kite Connect\r\n\r\n  " + APPLICATION_CREDENTIALS.replace(b"\n", b"\r\n"))
        self.set_kite_response({"status": "success", "data": []})

        result = self.run_read_command("orders", "--json")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, b"[]\n")
        self.assert_kite_get("/orders")

    def test_auth_rejects_malformed_or_exposed_credentials(self):
        for reason in ("duplicate", "exposed", "acl", "symlink"):
            with self.subTest(reason=reason):
                self.save_session()
                self.set_kite_response({"status": "success", "data": []})
                if reason == "duplicate":
                    self.save_credentials(APPLICATION_CREDENTIALS + b"KITE_API_SECRET=" + API_SECRET + b"\n")
                    expected = b"Invalid Unaru .env"
                else:
                    if reason == "exposed":
                        self.credentials_path.chmod(0o644)
                    elif reason == "acl":
                        subprocess.run(["/bin/chmod", "+a", "everyone allow read", self.credentials_path], check=True)
                    else:
                        target = self.auth_directory / "target"
                        self.credentials_path.rename(target)
                        self.credentials_path.symlink_to(target)
                    expected = b"Use a regular file owned by you with permissions 600"

                try:
                    result = self.run_read_command("orders", "--json")
                finally:
                    if reason == "acl":
                        subprocess.run(["/bin/chmod", "-N", self.credentials_path], check=True)

                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout, b"")
                self.assertIn(expected, result.stderr)
                self.assert_hidden(result.stderr)
                self.assertEqual(self.kite_requests(), [])

    def test_auth_rejects_an_exposed_state_directory_or_session_file(self):
        self.save_session()
        self.set_kite_response({"status": "success", "data": []})
        for path, mode in ((self.auth_directory, 0o755), (self.token_path, 0o644)):
            with self.subTest(path=path.name):
                old_mode = stat.S_IMODE(path.stat().st_mode)
                path.chmod(mode)
                try:
                    result = self.run_read_command("orders", "--json")
                finally:
                    path.chmod(old_mode)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout, b"")
                self.assertIn(b"owned by you with permissions", result.stderr)
                self.assert_hidden(result.stderr)
                self.assertEqual(self.kite_requests(), [])

    def test_orders_table_keeps_kite_order_and_shows_placement_and_fills(self):
        self.save_session()
        self.set_kite_response({"status": "success", "data": ORDER_BOOK})

        result = self.run_read_command("orders")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        self.assertEqual([re.split(r" {2,}", line.strip()) for line in result.stdout.decode().splitlines()], [
            ["Order ID", "Placement Time", "Symbol", "Exchange", "Side", "Status", "Qty", "Filled Qty"],
            ["O-3", "2026-12-01 10:32:11", "INFY", "NSE", "BUY", "OPEN", "12", "3.125"],
            ["O-1", "2026-12-01 09:25:09", "TCS", "BSE", "SELL", "COMPLETE", "2", "2"],
            ["O-5", "2026-12-01 12:00:00", "INFY", "NSE", "BUY", "CANCELLED", "12", "0"],
            ["O-2", "2026-12-01 09:59:30", "INFY", "NSE", "BUY", "REJECTED", "12", "0"],
            ["O-4", "2026-12-01 11:01:02", "INFY", "NSE", "BUY", "REVIEW In Progress", "12", "0"],
        ])
        self.assert_hidden(result.stdout)
        self.assert_kite_get("/orders")
        self.assert_saved_session()

    def test_orders_json_returns_the_eight_fields_in_kite_order(self):
        self.save_session()
        self.set_kite_response({"status": "success", "data": ORDER_BOOK})

        result = self.run_read_command("orders", "--json")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        first = {
            "orderID": "O-3", "orderTimestamp": "2026-12-01 10:32:11", "tradingSymbol": "INFY",
            "exchange": "NSE", "transactionType": "BUY", "status": "OPEN",
            "quantity": 12, "filledQuantity": 3.125,
        }
        orders = json.loads(result.stdout)
        self.assertEqual(orders, [
            first,
            {**first, "orderID": "O-1", "orderTimestamp": "2026-12-01 09:25:09",
             "tradingSymbol": "TCS", "exchange": "BSE", "transactionType": "SELL",
             "status": "COMPLETE", "quantity": 2, "filledQuantity": 2},
            {**first, "orderID": "O-5", "orderTimestamp": "2026-12-01 12:00:00",
             "status": "CANCELLED", "filledQuantity": 0},
            {**first, "orderID": "O-2", "orderTimestamp": "2026-12-01 09:59:30",
             "status": "REJECTED", "filledQuantity": 0},
            {**first, "orderID": "O-4", "orderTimestamp": "2026-12-01 11:01:02",
             "status": "REVIEW In Progress", "filledQuantity": 0},
        ])
        for order in orders:
            for field in ("quantity", "filledQuantity"):
                self.assertIn(type(order[field]), (int, float))
        self.assert_hidden(result.stdout)
        self.assert_kite_get("/orders")
        self.assert_saved_session()

    def test_orders_reports_an_empty_order_book_in_both_modes(self):
        self.save_session()
        for flags, expected in (((), b"No orders found for today.\n"), (("--json",), b"[]\n")):
            with self.subTest(flags=flags):
                self.set_kite_response({"status": "success", "data": []})

                result = self.run_read_command("orders", *flags)

                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout, expected)
                self.assertEqual(result.stderr, b"")
                self.assert_kite_get("/orders")

    def test_orders_help_describes_the_command_and_json_flag(self):
        result = self.run_read_command("orders", "--help")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, b"")
        self.assertIn(b"Show today's Orders.", result.stdout)
        self.assertIn(b"--json", result.stdout)

    def test_orders_prompts_sign_in_without_a_kite_session(self):
        self.save_credentials()
        self.set_kite_response({"status": "success", "data": []})
        for flags in ORDERS_MODES:
            with self.subTest(flags=flags):
                result = self.run_read_command("orders", *flags)

                self.assert_read_failure(result, b"unaru auth login")
                self.assertEqual(self.kite_requests(), [])
                self.assertFalse(self.token_path.exists())
                self.assertEqual(self.credentials_path.read_bytes(), APPLICATION_CREDENTIALS)

    def test_orders_prompts_sign_in_when_kite_rejects_the_session(self):
        self.save_session()
        for flags in ORDERS_MODES:
            with self.subTest(flags=flags):
                self.set_kite_response({
                    "status": "error", "error_type": "TokenException",
                    "message": f"Rejected {API_KEY.decode()}:{ACCESS_TOKEN.decode()}",
                }, status=403)

                result = self.run_read_command("orders", *flags)

                self.assert_read_failure(result, b"unaru auth login")
                self.assert_kite_get("/orders")
                self.assert_saved_session()

    def test_orders_sanitizes_other_kite_failures_and_keeps_the_session(self):
        self.save_session()
        outage = {
            "status": "error", "error_type": "NetworkException",
            "message": f"Unavailable for {API_SECRET.decode()}",
        }
        malformed_order_book = {"status": "success", "data": [{"order_id": ACCESS_TOKEN.decode()}]}
        for status, body in ((503, outage), (403, {"message": "Forbidden"}), (200, malformed_order_book)):
            for flags in ORDERS_MODES:
                with self.subTest(flags=flags, status=status):
                    self.set_kite_response(body, status=status)

                    result = self.run_read_command("orders", *flags)

                    self.assert_read_failure(result, b"Could not load Orders from Kite. Try again.")
                    self.assertNotIn(b"unaru auth login", result.stderr)
                    self.assert_kite_get("/orders")
                    self.assert_saved_session()


if __name__ == "__main__":
    unittest.main()
