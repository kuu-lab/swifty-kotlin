#!/usr/bin/env python3
"""Read-only verification of the produced tree beside a Native benchmark receipt."""

import argparse
import errno
import hashlib
import json
import os
from pathlib import Path
import stat
import sys

sys.dont_write_bytecode = True
from benchmark_native_stdlib import artifact_tree_identity


def _unique_object(pairs):
    # Default JSON decoding silently overwrites duplicate names, making a
    # contradictory receipt appear to match the final occurrence.
    result = {}
    for name, value in pairs:
        if name in result:
            raise ValueError("duplicate JSON object name in receipt")
        result[name] = value
    return result


def verify(receipt_path):
    mode = receipt_path.stat().st_mode
    if stat.S_ISDIR(mode):
        # Preserve the previous read_text directory diagnostic.
        raise IsADirectoryError(errno.EISDIR, os.strerror(errno.EISDIR), str(receipt_path))
    if not stat.S_ISREG(mode):
        raise ValueError("receipt must be a regular file")
    receipt = json.loads(receipt_path.read_text(), object_pairs_hook=_unique_object)
    if (type(receipt.get("schema")) is not int or receipt.get("schema") != 1
            or receipt.get("mode") != "stdlib-producer"
            or receipt.get("success") is not True
            or type(receipt.get("exit_code")) is not int or receipt.get("exit_code") != 0
            or receipt.get("receipt_stage", "finalized") != "finalized"
            or receipt.get("artifact_present") is not True
            or receipt.get("artifact_nonempty") is not True
            or receipt.get("input_identity_unchanged") is not True
            or receipt.get("product_validation") != "not-run"):
        raise ValueError("expected a successful finalized Native producer measurement")
    recorded = receipt.get("artifact_tree_identity")
    manifest = receipt.get("artifact_identity")
    if not isinstance(recorded, dict) or not isinstance(manifest, dict):
        raise ValueError("missing full artifact tree identity (manifest-only receipt)")
    recorded_path = recorded.get("path")
    argv = receipt.get("argv")
    if (not isinstance(recorded_path, str) or not isinstance(argv, list) or not argv
            or argv[-1] != recorded_path or Path(recorded_path).name != "KSwiftKStdlib.kklib"
            or manifest.get("path") != str(Path(recorded_path) / "manifest.json")
            or manifest.get("sha256") != recorded.get("manifest_sha256")):
        raise ValueError("receipt manifest identity disagrees with artifact tree identity")
    # Do not read arbitrary paths named in a receipt; verify the adjacent
    # product, allowing the complete receipt/artifact directory to be copied.
    actual = artifact_tree_identity(receipt_path.parent / "KSwiftKStdlib.kklib")
    if (type(recorded.get("files")) is not int
            or type(recorded.get("directories")) is not int
            or {k: v for k, v in actual.items() if k != "path"} != {
                k: v for k, v in recorded.items() if k != "path"}):
        raise ValueError("artifact tree identity changed or does not match the receipt")
    if actual["manifest_sha256"] == hashlib.sha256(b"").hexdigest():
        raise ValueError("artifact manifest is empty")
    return actual


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("receipt", type=Path)
    args = parser.parse_args()
    try:
        if args.receipt.is_symlink():
            raise ValueError("receipt must not be a symlink")
        identity = verify(args.receipt.resolve(strict=True))
    except (ValueError, OSError, TypeError, AttributeError) as error:
        print(f"verify_native_stdlib_artifact: {error}", file=sys.stderr)
        return 1
    print(f"Verified artifact tree SHA-256: {identity['sha256']} "
          f"({identity['files']} files, {identity['directories']} directories)")
    print("Product validation: not-run (content snapshot only)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
