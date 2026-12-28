#!/usr/bin/env python3
"""Opt-in no-stdlib JS/Wasm differential lane for a pure zero-argument Long export."""

import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

MARKER = re.compile(r"^[ \t]*//[ \t]*DIFF_WASM_JS_EXPORT(?:[ \t]*:|[ \t]|$)")
EXPORT = re.compile(r"^[ \t]*//[ \t]*DIFF_WASM_JS_EXPORT:[ \t]*([A-Za-z_][A-Za-z0-9_]*)[ \t]*$")
SKIP_NATIVE = re.compile(r"^[ \t]*//[ \t]*DIFF_SKIP_NATIVE(?:[ \t:]|$)")
UNSUPPORTED = re.compile(r"^[ \t]*//[ \t]*(?:XFAIL\b|DIFF_(?!WASM_JS_EXPORT\b|SKIP_NATIVE\b|EXPECT_STDERR_EMPTY\b)[A-Z_]+\b)")
# Match the exact warning code or dedicated JSON code field, as the WASI
# differential lane does. A message/path mentioning a code is not that code.
STUB_DIAGNOSTIC = re.compile(
    rb'^(?:[ \t\r\v\f]*|.*:[0-9]+:[0-9]+:[ \t\r\v\f]+)warning[ \t\r\v\f]+'
    rb'(?:KSWIFTK-WASM-0001|\[KSWIFTK-WASM-0001\])(?:[ \t\r\v\f:]|$)'
    rb'|^[ \t\r\v\f]*"code"[ \t\r\v\f]*:[ \t\r\v\f]*"KSWIFTK-WASM-0001"[ \t\r\v\f]*,?[ \t\r\v\f]*$',
    re.MULTILINE,
)
SCRIPT_DIR = Path(__file__).resolve().parent


def select_cases(target):
    def fail_discovery(error):
        raise error

    directory_scan = False
    if target.is_file():
        if target.suffix != ".kt":
            raise ValueError("JS parity target must be a .kt source")
        files = [target]
    elif target.is_dir():
        directory_scan = True
        files = sorted(
            Path(directory) / name
            for directory, _, names in os.walk(target, onerror=fail_discovery)
            for name in names if name.endswith(".kt")
        )
    else:
        raise ValueError(f"Target does not exist: {target}")
    selected = []
    for file in files:
        # Match the other backends' directory discovery (find -type f):
        # never open a discovered symlink, FIFO or other special file.
        # A vanished/unreadable stat remains an error, not a silent skip.
        # Explicit file targets retain the existing behavior.
        if directory_scan and not stat.S_ISREG(file.lstat().st_mode):
            continue
        lines = file.read_text(encoding="utf-8").splitlines()
        markers = [(i, line) for i, line in enumerate(lines) if MARKER.match(line)]
        if not markers:
            continue
        if len(markers) != 1 or markers[0][0] >= 8:
            raise ValueError(f"{file}: require one JS export marker in the first 8 lines")
        match = EXPORT.fullmatch(markers[0][1])
        if not match or not any(SKIP_NATIVE.match(line) for line in lines[:8]):
            raise ValueError(f"{file}: require a valid export identifier and DIFF_SKIP_NATIVE header")
        if "compile_fail" in file.parts or any(UNSUPPORTED.match(line) for line in lines):
            raise ValueError(f"{file}: unsupported marker for successful standalone JS export parity")
        selected.append((file.resolve(), match[1]))
    if not selected:
        raise ValueError("No DIFF_WASM_JS_EXPORT cases selected")
    return selected


def executable(value):
    result = shutil.which(value)
    if not result:
        raise ValueError(f"Command not found: {value}")
    return result


def positive_timeout(name, default):
    value = int(os.environ.get(name, default))
    if value <= 0:
        raise ValueError(f"{name} must be positive")
    return value


def run(timeout, seconds, command):
    # GNU timeout creates and supervises its own child process group. A
    # TERM-ignoring compiler/runtime must also be forcibly stopped.
    return subprocess.run([timeout, "--kill-after=1s", str(seconds), *map(str, command)],
                          capture_output=True, check=False)


def require_success(result, description, stub_check=False, clean_stderr=False):
    if (result.returncode != 0
            or (stub_check and any(b"KSWIFTK-WASM-0001" in output
                                   and STUB_DIAGNOSTIC.search(output) is not None
                                   for output in (result.stdout, result.stderr)))
            or (clean_stderr and result.stderr)):
        raise ValueError(f"{description}: exit={result.returncode}\n"
                         f"stdout: {result.stdout.decode(errors='replace')}\n"
                         f"stderr: {result.stderr.decode(errors='replace')}")


def main():
    if len(sys.argv) != 2:
        raise ValueError("Usage: diff_wasm_js_exports.py <file.kt|directory>")
    cases = select_cases(Path(sys.argv[1]))
    if os.environ.get("DIFF_ENGINE", "node") != "node":
        raise ValueError("wasm-js requires Node, not a WASI engine")
    if os.environ.get("DIFF_NATIVE_STDLIB_MODE", "artifact") != "artifact":
        raise ValueError("wasm-js does not use a Native stdlib mode")
    for field in ("DIFF_STDLIB_LIBRARY", "DIFF_JVM_STDLIB_JAR", "DIFF_WASM_STDLIB",
                  "KOTLINC_CLASSPATH", "KOTLINC_COROUTINES_JAR"):
        if os.environ.get(field):
            raise ValueError(f"wasm-js standalone fixtures do not accept {field}")
    flags = os.environ.get("DIFF_KSWIFTC_FLAGS", "").split()
    if flags not in ([], ["-O0"], ["-O2"]):
        raise ValueError("wasm-js accepts only -O0 or -O2 in DIFF_KSWIFTC_FLAGS")
    if os.environ.get("DIFF_PARALLEL_NATIVE_COMPILE", "0") != "0":
        raise ValueError("wasm-js does not use Native compile parallelism")
    optimizations = flags or ["-O0", "-O2"]
    timeout = executable(shutil.which("timeout") or shutil.which("gtimeout") or "timeout")
    compiler = executable(os.environ.get("KSWIFTC", str(SCRIPT_DIR.parent / ".build/debug/kswiftc")))
    kotlinc = executable(os.environ.get("KOTLINC", "kotlinc"))
    java = executable(os.environ.get("JAVA_BIN", "java"))
    node = executable(os.environ.get("NODE_BIN", "node"))
    compile_seconds = positive_timeout("DIFF_COMPILE_TIMEOUT", "180")
    run_seconds = positive_timeout("DIFF_RUN_TIMEOUT", "30")
    passed = failed = 0
    for source, name in cases:
        try:
            with tempfile.TemporaryDirectory(prefix="kswiftk-js-parity-") as location:
                directory = Path(location)
                # This wrapper is stock-only: candidate source stays a pure
                # export and never gains a println/WASI dependency. The Long
                # assignment checks the Kotlin return type independently.
                wrapper = directory / "StockMain.kt"
                wrapper.write_text(f"fun main() {{ val value: Long = {name}(); println(value) }}\n", encoding="utf-8")
                jar = directory / "stock.jar"
                ref = run(timeout, compile_seconds, [kotlinc, "-Xcontext-parameters", source, wrapper,
                                                     "-include-runtime", "-d", jar])
                require_success(ref, "stock compilation")
                expected = run(timeout, run_seconds, [java, "-jar", jar])
                require_success(expected, "stock execution", clean_stderr=True)
                for optimization in optimizations:
                    output = directory / f"candidate-{optimization[1:]}.wasm"
                    candidate = run(timeout, compile_seconds, [compiler, "--target", "wasm32-js",
                                                                "--no-stdlib", optimization, source, "-o", output])
                    require_success(candidate, f"JS compilation {optimization}", stub_check=True)
                    actual = run(timeout, run_seconds, [node, SCRIPT_DIR / "wasm_js_export_runner.mjs", output, name])
                    require_success(actual, f"JS execution {optimization}", clean_stderr=True)
                    if actual.stdout != expected.stdout:
                        raise ValueError(f"{optimization} export output differs: {actual.stdout!r} != {expected.stdout!r}")
                print(f"PASS {source} (JS export {name}, {', '.join(optimizations)})")
                passed += 1
        except (OSError, ValueError) as error:
            print(f"FAIL {source}: {error}", file=sys.stderr)
            failed += 1
    print(f"Summary: total={passed + failed} failed={failed} passed={passed}")
    return int(failed != 0)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError) as error:
        print(f"wasm-js: {error}", file=sys.stderr)
        sys.exit(1)
