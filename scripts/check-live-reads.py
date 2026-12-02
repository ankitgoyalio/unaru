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

INTEGER = r"-?[0-9]+"
AMOUNT = r"-?[0-9]+\.[0-9]{2,}"
QUANTITY = r"-?[0-9]+(?:\.[0-9]*[1-9])?"
COLUMN_GAP = re.compile(r" {2,}")

HOLDING_TABLE = "Symbol  Exchange  Qty  T1 Qty  Avg Buy Price  Last Price  P&L"
HOLDING_NUMBERS = (INTEGER, INTEGER, AMOUNT, AMOUNT, AMOUNT)
HOLDING_DETAIL_LINES = (
    r"  ISIN: .+",
    rf"  Day change: (?:{AMOUNT}|Unavailable)",
    rf"  Day change percentage: (?:{AMOUNT}%|Unavailable)",
    rf"  Collateral quantity: {INTEGER}",
    r"  Collateral type: .+",
    rf"  Authorised quantity: {INTEGER}",
    r"  Authorised date: .*",
)
AUTHORISATION_LINE = rf"    .+ \(.+\): {INTEGER}"
MTF_LINES = (
    rf"  MTF quantity: {INTEGER}",
    rf"  MTF used quantity: {INTEGER}",
    rf"  MTF average price: {AMOUNT}",
    rf"  MTF value: {AMOUNT}",
    rf"  MTF initial margin: {AMOUNT}",
)

READS = (
    (("holdings",), HOLDING_TABLE, "No equity holdings found.", HOLDING, HOLDING_NUMBERS),
    (("holdings", "--details"), HOLDING_TABLE, "No equity holdings found.", HOLDING_DETAILS, HOLDING_NUMBERS),
    (("positions",), "Symbol  Exchange  Product  Qty  Avg Price  Last Price  P&L",
     "No net positions found.", POSITIONS, (INTEGER, AMOUNT, AMOUNT, AMOUNT)),
    (("funds",), "Segment  Enabled  Available Funds  Used Margin", None, FUNDS, (AMOUNT, AMOUNT)),
    (("orders",), "Order ID  Placement Time  Symbol  Exchange  Side  Status  Qty  Filled Qty",
     "No orders found for today.", ORDERS, (QUANTITY, QUANTITY)),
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


def matches_lines(lines, patterns):
    return len(lines) == len(patterns) and all(re.fullmatch(pattern, line) for pattern, line in zip(patterns, lines))


def valid_detail_lines(lines):
    required_count = len(HOLDING_DETAIL_LINES)
    if not matches_lines(lines[:required_count], HOLDING_DETAIL_LINES):
        return False
    optional_lines = lines[required_count:]
    mtf_start = next((index for index, line in enumerate(optional_lines) if line.startswith("  MTF ")), len(optional_lines))
    authorisations = optional_lines[:mtf_start]
    mtf = optional_lines[mtf_start:]
    return all(re.fullmatch(AUTHORISATION_LINE, line) for line in authorisations) and (
        not mtf or matches_lines(mtf, MTF_LINES)
    )


def table_rows(lines, header, numbers):
    if len(lines) < 2 or COLUMN_GAP.split(lines[0].rstrip()) != header.split("  "):
        return None
    text_column_count = len(header.split("  ")) - len(numbers)
    starts = [0, *(gap.end() for gap in COLUMN_GAP.finditer(lines[0].rstrip()))][:text_column_count]
    rows = []
    for line in lines[1:]:
        if any(line[end - 2:end] != "  " for end in starts[1:]):
            return None
        text = [line[start:end - 2].rstrip() for start, end in zip(starts, starts[1:])]
        tail = COLUMN_GAP.split(line[starts[-1]:].rstrip())
        if len(tail) <= len(numbers) or not matches_lines(tail[-len(numbers):], numbers):
            return None
        text.append("  ".join(tail[:-len(numbers)]).strip())
        rows.append(text)
    return rows


def valid_table(output, header, empty, schema, numbers):
    if output.strip() == empty:
        return True
    if schema is HOLDING_DETAILS:
        for block in output.strip("\n").split("\n\n"):
            lines = block.splitlines()
            rows = table_rows(lines[:2], header, numbers)
            if not rows or not all(rows[0]) or not valid_detail_lines(lines[2:]):
                return False
        return True
    rows = table_rows(output.splitlines(), header, numbers)
    if not rows:
        return False
    if schema is FUNDS:
        return [segment for segment, _ in rows] in (["equity"], ["equity", "commodity"]) and all(
            enabled in ("Yes", "No") for _, enabled in rows
        )
    if schema is ORDERS:
        return all(all((order_id, symbol, exchange, side, status)) for order_id, _, symbol, exchange, side, status in rows)
    return all(all(row) for row in rows)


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
    for command, header, empty, schema, numbers in READS:
        passed &= run_check(
            binary, command, lambda output: valid_table(output, header, empty, schema, numbers),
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
