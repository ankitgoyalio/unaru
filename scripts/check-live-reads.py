"""Check the release CLI's read commands with a saved live Kite Session."""

import argparse
import json
import math
from pathlib import Path
import re
import subprocess


NUMBER = (int, float)
HOLDING = {
    "tradingSymbol": str, "exchange": str, "quantity": int, "t1Quantity": int,
    "averagePrice": NUMBER, "lastPrice": NUMBER, "pnl": NUMBER,
}
HOLDING_DETAILS = {
    **HOLDING, "isin": str, "dayChange": (*NUMBER, type(None)),
    "dayChangePercentage": (*NUMBER, type(None)), "collateralQuantity": int,
    "collateralType": (str, type(None)), "authorisedQuantity": int,
    "authorisedDate": (str, type(None)), "authorisation": (dict, type(None)),
    "mtf": (dict, type(None)),
}
MARGIN_TRADING_DETAILS = {
    "quantity": int, "usedQuantity": int, "averagePrice": NUMBER,
    "value": NUMBER, "initialMargin": NUMBER,
}
POSITIONS = {
    "tradingSymbol": str, "exchange": str, "product": str, "quantity": int,
    "averagePrice": NUMBER, "lastPrice": NUMBER, "pnl": NUMBER,
}
FUNDS = {"segment": str, "enabled": bool, "availableFunds": NUMBER, "usedMargin": NUMBER}
ORDERS = {
    "orderID": str, "orderTimestamp": str, "tradingSymbol": str, "exchange": str,
    "transactionType": str, "status": str, "quantity": NUMBER, "filledQuantity": NUMBER,
}

READS = (
    (("holdings",), "Symbol  Exchange  Qty  T1 Qty  Avg Buy Price  Last Price  P&L",
     "No equity holdings found.", HOLDING),
    (("holdings", "--details"), "Symbol  Exchange  Qty  T1 Qty  Avg Buy Price  Last Price  P&L",
     "No equity holdings found.", HOLDING_DETAILS),
    (("positions",), "Symbol  Exchange  Product  Qty  Avg Price  Last Price  P&L",
     "No net positions found.", POSITIONS),
    (("funds",), "Segment  Enabled  Available Funds  Used Margin", None, FUNDS),
    (("orders",), "Order ID  Placement Time  Symbol  Exchange  Side  Status  Qty  Filled Qty",
     "No orders found for today.", ORDERS),
)


def matches_type(value, expected):
    types = expected if isinstance(expected, tuple) else (expected,)
    return type(value) in types and (type(value) is not float or math.isfinite(value))


def matches_fields(row, fields):
    return isinstance(row, dict) and row.keys() == fields.keys() and all(
        matches_type(row[name], expected) for name, expected in fields.items()
    )


def valid_holding_details(row):
    mtf = row["mtf"]
    authorisation = row["authorisation"]
    return (mtf is None or matches_fields(mtf, MARGIN_TRADING_DETAILS)) and (
        authorisation is None or all(
            isinstance(quantities, dict) and all(type(quantity) is int for quantity in quantities.values())
            for quantities in authorisation.values()
        )
    )


def valid_json(output, schema):
    try:
        rows = json.loads(output)
    except (ValueError, RecursionError):
        return False
    if not isinstance(rows, list) or not all(matches_fields(row, schema) for row in rows):
        return False
    if schema is HOLDING_DETAILS:
        return all(map(valid_holding_details, rows))
    if schema is FUNDS:
        return [row["segment"] for row in rows] in (["equity"], ["equity", "commodity"])
    return True


def valid_table(output, header, empty, details):
    if output.strip() == empty:
        return True
    lines = output.strip().splitlines()
    return (
        len(lines) >= 2 and re.split(r" {2,}", lines[0]) == header.split("  ")
        and (not details or any(line.startswith("  ISIN: ") for line in lines))
    )


def run_check(binary, arguments, validate, invalid_output):
    result_label = " ".join(arguments)
    try:
        result = subprocess.run(
            [binary, *arguments], capture_output=True, stdin=subprocess.DEVNULL, timeout=60,
        )
        if result.returncode:
            reason = f"command exited {result.returncode}"
        elif result.stderr:
            reason = "unexpected stderr"
        elif not validate(result.stdout.decode("utf-8")):
            reason = invalid_output
        else:
            print(f"PASS {result_label}", flush=True)
            return True
    except subprocess.TimeoutExpired:
        reason = "command timed out"
    except OSError:
        reason = "could not run executable"
    except UnicodeDecodeError:
        reason = "output is not UTF-8"
    # Subprocess output can contain private account data, even on failure.
    print(f"FAIL {result_label} ({reason})", flush=True)
    return False


def session_metadata():
    token = (Path.home() / ".unaru" / "access-token").stat()
    return token.st_dev, token.st_ino, token.st_size, token.st_mtime_ns, token.st_ctime_ns


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path, help="path to the built release executable")
    args = parser.parse_args()
    binary = args.binary.absolute()
    try:
        before = session_metadata()
    except OSError:
        print("FAIL saved session (sign in with the supplied release executable first)")
        return 1

    passed = True
    for command, header, empty, schema in READS:
        passed &= run_check(
            binary, command, lambda output: valid_table(output, header, empty, "--details" in command),
            "unexpected table output",
        )
        passed &= run_check(
            binary, (*command, "--json"), lambda output: valid_json(output, schema),
            "unexpected JSON output",
        )

    try:
        unchanged = session_metadata() == before
    except OSError:
        unchanged = False
    print("PASS saved session file" if unchanged else "FAIL saved session file (changed or unavailable)")
    return 0 if passed and unchanged else 1


if __name__ == "__main__":
    raise SystemExit(main())
