from datetime import date
from pathlib import Path
import re


HEADER_LINES = 9


def requires_header(path):
    path = Path(path)
    return path.suffix == ".swift" and path.parts[0] in ("Sources", "Tests")


def copyright_notice(license_text):
    return next((line for line in license_text.splitlines() if line.startswith("Copyright (c) ")), None)


def has_valid_header(path, source, notice):
    if notice is None:
        return False
    lines = source.splitlines()[:HEADER_LINES]
    if lines[:4] != ["//", f"//  {Path(path).name}", "//  Unaru", "//"]:
        return False
    if lines[5:] != ["//", f"//  {notice}", "//", ""]:
        return False

    creation = re.fullmatch(r"//  Created by \S(?:.*\S)? on ([0-9]{4}/[0-9]{2}/[0-9]{2})\.", lines[4])
    if creation is None:
        return False
    try:
        date.fromisoformat(creation[1].replace("/", "-"))
    except ValueError:
        return False
    return True
