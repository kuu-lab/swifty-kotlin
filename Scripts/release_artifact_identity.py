#!/usr/bin/env python3
"""Record and verify the exact Nightly release bundle without executing it."""

import argparse
import json
import os
from pathlib import Path
import platform
import re
import stat
import shutil
import subprocess
import sys

sys.dont_write_bytecode = True
from benchmark_native_stdlib import artifact_tree_identity, file_identity, tree_identity

ARCHIVE = "kswiftc-release.tar.zst"
RECEIPT = ARCHIVE + ".identity.json"


def checked_file(path):
    if path.is_symlink() or not path.is_file() or path.stat().st_size == 0:
        raise ValueError(f"missing, empty or non-regular file: {path}")
    before = path.stat()
    digest = file_identity(path)["sha256"]
    after = path.stat()
    if (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns, before.st_ctime_ns) != (
        after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns, after.st_ctime_ns
    ):
        raise ValueError(f"file changed while hashing: {path}")
    return {"sha256": digest, "bytes": after.st_size}


def without_path(identity):
    return {key: value for key, value in identity.items() if key != "path"}


def packaged_stdlib_identity(root):
    # The tree walker rejects descendant symlinks, but its root can be
    # a directory alias. A release must contain its packaged Stdlib.
    if root.is_symlink():
        raise ValueError("packaged Stdlib directory must not be a symlink")
    return without_path(tree_identity(root))


def packaged_lean_library_identity(root):
    # The leaf may be regular even when its packaged parent is an alias.
    if root.is_symlink():
        raise ValueError("packaged LeanParserResources directory must not be a symlink")
    return checked_file(root / "liblean_parser.so")


def packaged_wasm_stdlib_identity(root):
    # The artifact root may be regular even if the packaged parent is an alias.
    if root.is_symlink():
        raise ValueError("packaged wasm-stdlib directory must not be a symlink")
    return without_path(artifact_tree_identity(root / "KSwiftKStdlib.kklib"))


def payload_identity(root):
    if root.is_symlink() or not root.is_dir():
        raise ValueError("expected a regular release payload directory")
    compiler = root / "kswiftc"
    if not os.access(compiler, os.X_OK):
        raise ValueError("packaged compiler is not executable")
    resources = [root / name for name in (
        "KSwiftK_CompilerCore.resources", "CompilerCore_CompilerCore.resources"
    ) if (root / name / "Stdlib").is_dir()]
    if len(resources) != 1 or resources[0].is_symlink():
        raise ValueError("expected exactly one packaged CompilerCore resource directory")
    resource = resources[0]
    return {
        "compiler": checked_file(compiler),
        "resource_directory": resource.name,
        "stdlib_resources": packaged_stdlib_identity(resource / "Stdlib"),
        "lean_library": packaged_lean_library_identity(resource / "LeanParserResources"),
        "native_stdlib": without_path(artifact_tree_identity(root / "KSwiftKStdlib.kklib")),
        "wasm32_wasi_stdlib": packaged_wasm_stdlib_identity(root / "wasm-stdlib"),
    }


def command_output(*args):
    result = subprocess.run(args, check=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, timeout=30)
    if not result.stdout.strip():
        raise ValueError(f"empty toolchain version: {args[0]}")
    return result.stdout.strip()


def toolchain_identity(llvm_library):
    target = json.loads(command_output("swift", "-print-target-info"))
    runtime_paths = target["paths"]["runtimeLibraryPaths"]
    libraries = {}
    for directory in runtime_paths:
        runtime_dir = Path(directory)
        if not runtime_dir.is_dir():
            continue
        # Keep the one-level *.so* name policy, but never silently
        # omit an unreadable declared runtime directory.
        for library in sorted(path for path in runtime_dir.iterdir()
                              if ".so" in os.path.normcase(path.name)):
            if not library.is_file():
                raise ValueError(f"missing Swift runtime library: {library}")
            identity = checked_file(library.resolve(strict=True))
            if library.name in libraries and libraries[library.name] != identity:
                raise ValueError(f"ambiguous Swift runtime library: {library.name}")
            libraries[library.name] = identity
    if "libswiftCore.so" not in libraries:
        raise ValueError("expected Linux Swift runtime library libswiftCore.so")
    tools = {}
    for name, flag in (("swift", "--version"), ("lean", "--version"), ("llvm-config", "--version")):
        path = shutil.which(name)
        if path is None:
            raise ValueError(f"missing producer tool: {name}")
        tools[name] = {"version": command_output(name, flag), **checked_file(Path(path).resolve(strict=True))}
    for name in ("swiftc", "swift-frontend"):
        path = shutil.which(name)
        if path is None:
            raise ValueError(f"missing producer tool: {name}")
        tools[name] = checked_file(Path(path).resolve(strict=True))
    return {
        "host": {"system": platform.system(), "machine": platform.machine(),
                 "libc": list(platform.libc_ver()),
                 "os_release": checked_file(Path("/etc/os-release").resolve(strict=True))},
        "swift_target": target["target"]["triple"],
        "tools": tools,
        "swift_runtime_libraries": libraries,
        "llvm_library": checked_file(llvm_library.resolve(strict=True)),
    }


def check_expected(revision, run_id, run_attempt):
    if not re.fullmatch(r"[0-9a-f]{40}", revision):
        raise ValueError("expected full lowercase source commit SHA")
    if not all(re.fullmatch(r"[1-9][0-9]*", value) for value in (run_id, run_attempt)):
        raise ValueError("expected positive run ID and attempt")


def create(args):
    check_expected(args.revision, args.run_id, args.run_attempt)
    archive = args.directory / ARCHIVE
    archive_id = checked_file(archive)
    receipt = {
        "schema": 1,
        "source_revision": args.revision,
        "run_id": args.run_id,
        "run_attempt": args.run_attempt,
        "verification": "producer-content-only",
        "archive": archive_id,
        "payload": payload_identity(args.payload),
        "producer_environment": toolchain_identity(args.llvm_library),
    }
    with (args.directory / RECEIPT).open("x") as stream:
        json.dump(receipt, stream, sort_keys=True, indent=2)
        stream.write("\n")
    # Keep the existing checksum contract used by all Nightly consumers.
    with (args.directory / (ARCHIVE + ".sha256")).open("x") as stream:
        stream.write(f"{archive_id['sha256']}  {ARCHIVE}\n")
    return receipt


def same_identity(recorded, actual):
    # JSON identity fields must match in value *and* type. Python otherwise
    # treats booleans and integral floats as equal to integer byte/file counts.
    if type(recorded) is not type(actual):
        return False
    if isinstance(actual, dict):
        return recorded.keys() == actual.keys() and all(
            same_identity(recorded[key], value) for key, value in actual.items()
        )
    if isinstance(actual, list):
        return len(recorded) == len(actual) and all(
            same_identity(left, right) for left, right in zip(recorded, actual)
        )
    return recorded == actual


def _unique_receipt_object(pairs):
    result = {}
    for name, value in pairs:
        if name in result:
            raise ValueError("duplicate JSON object name in release identity receipt")
        result[name] = value
    return result


def verify(args):
    check_expected(args.revision, args.run_id, args.run_attempt)
    path = args.directory / RECEIPT
    if path.is_symlink() or not path.is_file():
        raise ValueError("expected an adjacent regular identity receipt")
    receipt = json.loads(path.read_text(), object_pairs_hook=_unique_receipt_object)
    if type(receipt.get("schema")) is not int or receipt["schema"] != 1:
        raise ValueError("unknown release identity schema")
    if (receipt.get("source_revision"), receipt.get("run_id"), receipt.get("run_attempt"),
            receipt.get("verification")) != (
                args.revision, args.run_id, args.run_attempt, "producer-content-only"):
        raise ValueError("release provenance does not match requested revision/run/attempt")
    expected_payload_keys = {
        "compiler", "resource_directory", "stdlib_resources", "lean_library",
        "native_stdlib", "wasm32_wasi_stdlib",
    }
    expected_environment_keys = {
        "host", "swift_target", "tools", "swift_runtime_libraries", "llvm_library",
    }
    if (not isinstance(receipt.get("payload"), dict)
            or set(receipt["payload"]) != expected_payload_keys
            or not isinstance(receipt.get("producer_environment"), dict)
            or set(receipt["producer_environment"]) != expected_environment_keys):
        raise ValueError("incomplete release payload or environment identity")
    identity = checked_file(args.directory / ARCHIVE)
    if not same_identity(receipt.get("archive"), identity):
        raise ValueError("release archive bytes differ from receipt")
    checksum = args.directory / (ARCHIVE + ".sha256")
    # Inspect the sidecar without following links before opening it: a
    # non-regular file (for example a FIFO) is not an identity receipt.
    if not stat.S_ISREG(checksum.lstat().st_mode) or checksum.read_text() != f"{identity['sha256']}  {ARCHIVE}\n":
        raise ValueError("release archive checksum sidecar differs from receipt")
    if args.payload is not None and not same_identity(receipt.get("payload"), payload_identity(args.payload)):
        raise ValueError("extracted compiler, resources or stdlib identity differs")
    if args.llvm_library is not None and not same_identity(receipt.get("producer_environment"), toolchain_identity(args.llvm_library)):
        raise ValueError("current toolchain/host identity differs from producer")
    return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("create", "verify"))
    parser.add_argument("--directory", type=Path, required=True)
    parser.add_argument("--revision", required=True)
    parser.add_argument("--run-id", required=True)
    parser.add_argument("--run-attempt", required=True)
    parser.add_argument("--payload", type=Path,
                        help="release bin directory on creation, fresh extraction on verification")
    parser.add_argument("--llvm-library", type=Path,
                        help="required on creation; on verification, require exact producer environment")
    args = parser.parse_args()
    if args.mode == "create" and (args.payload is None or args.llvm_library is None):
        parser.error("create requires --payload and --llvm-library")
    try:
        receipt = create(args) if args.mode == "create" else verify(args)
    except (ValueError, OSError, TypeError, KeyError, AttributeError, subprocess.SubprocessError) as error:
        print(f"release_artifact_identity: {error}", file=sys.stderr)
        return 1
    print(f"Release archive SHA-256: {receipt['archive']['sha256']}")
    print("Verification scope: producer content only; check the trusted run's CI outcome separately.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
