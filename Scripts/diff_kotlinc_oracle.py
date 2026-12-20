#!/usr/bin/env python3
"""Read/write data-only kotlinc references for the Nightly diff lanes."""

import base64
import decimal
import hashlib
import json
import os
from pathlib import Path
import stat
import sys

SCHEMA = 1
FILES = ("reference-compile.out", "reference-compile.err", "reference.stdout", "reference.err")
MAX_BYTES = 16 * 1024 * 1024
ROOT = Path(__file__).resolve().parent.parent


def digest(data):
    return hashlib.sha256(data).hexdigest()


def encoded_json(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":")).encode()


def source_identity(source, profile):
    absolute = source.absolute()
    # Keep the invocation's filename (Kotlin's implicit JVM main name depends
    # on it), not a symlink target basename. Checkout locations may differ.
    try:
        path = absolute.relative_to(ROOT).as_posix()
    except ValueError:
        path = str(absolute)
    return {
        "source": path,
        "source_sha256": digest(source.read_bytes()),
        "profile": profile,
        "runner_sha256": digest((ROOT / "Scripts/diff_kotlinc.sh").read_bytes()),
        "schema": SCHEMA,
    }


def nonnegative_integer(value, maximum=None):
    if type(value) is not int or value < 0 or (maximum is not None and value > maximum):
        raise ValueError("invalid nonnegative integer")
    return value


def millis(path):
    seconds = decimal.Decimal(path.read_text().strip().replace(",", "."))
    if not seconds.is_finite() or seconds < 0:
        raise ValueError("invalid reference duration")
    return int(seconds * 1000)


def record(path, identity, destination, limits, codes):
    status = [nonnegative_integer(int(code), 255) for code in codes]
    # A missing process or timeout utility is not a compiler rejection.
    if status[0] in (125, 126, 127):
        raise ValueError(f"reference command failed to start (status {status})")
    row = {
        "identity": identity,
        "limits": limits,
        "status": status,
        "duration_ms": [millis(destination / f"reference.{stage}.seconds") for stage in ("compile", "run")],
        "streams": {name: base64.b64encode((destination / name).read_bytes()).decode("ascii") for name in FILES},
    }
    payload = encoded_json({"result": row, "checksum": digest(encoded_json(row))})
    if len(payload) > MAX_BYTES:
        raise ValueError("reference result exceeds size limit")
    with path.open("xb") as file:
        file.write(payload)


def read_data(path):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as file:
        if not stat.S_ISREG(os.fstat(file.fileno()).st_mode):
            raise ValueError("reference result is not a regular file")
        raw = file.read(MAX_BYTES + 1)
    if len(raw) > MAX_BYTES:
        raise ValueError("reference result exceeds size limit")
    data = json.loads(raw)
    if set(data) != {"result", "checksum"} or digest(encoded_json(data["result"])) != data["checksum"]:
        raise ValueError("reference result checksum mismatch")
    return data["result"]


def pair(value, maximum=None):
    if not isinstance(value, list) or len(value) != 2:
        raise ValueError("invalid compile/run pair")
    return [nonnegative_integer(item, maximum) for item in value]


def replay(path, identity, destination, limits):
    row = read_data(path)
    if set(row) != {"identity", "limits", "status", "duration_ms", "streams"} or row["identity"] != identity:
        raise ValueError("reference result is stale or mismatched")
    original_limits = pair(row["limits"])
    codes = pair(row["status"], 255)
    durations = pair(row["duration_ms"])
    if set(row["streams"]) != set(FILES):
        raise ValueError("reference streams are missing or invalid")
    streams = {name: base64.b64decode(row["streams"][name], validate=True) for name in FILES}
    for index, (code, old_limit, limit, duration) in enumerate(zip(codes, original_limits, limits, durations)):
        if code == 124 and old_limit and (not limit or limit > old_limit):
            raise ValueError("reference timed out with a shorter budget; regenerate with the larger timeout")
        if limit and duration >= limit * 1000:
            codes[index] = 124
    if codes[0]:
        codes[1] = 0
    for name, value in streams.items():
        (destination / name).write_bytes(value)
    print(*codes)


def main(args):
    mode, oracle, source, destination, profile, compile_limit, run_limit, *codes = args
    identity = source_identity(Path(source), profile)
    # The key follows the source identity/path; content changes are checked
    # against the stored identity so stale data yields a distinct diagnostic.
    path = Path(oracle) / (digest(identity["source"].encode()) + ".json")
    limits = pair([int(compile_limit), int(run_limit)])
    if mode == "write" and len(codes) == 2:
        record(path, identity, Path(destination), limits, codes)
    elif mode == "read" and not codes:
        replay(path, identity, Path(destination), limits)
    else:
        raise ValueError("invalid shared oracle operation")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (OSError, ValueError, TypeError, KeyError, decimal.InvalidOperation) as exc:
        print(f"Shared kotlinc oracle: {exc}", file=sys.stderr)
        sys.exit(1)
