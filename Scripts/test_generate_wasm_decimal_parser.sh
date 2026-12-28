#!/usr/bin/env bash
# Execute the actual generator with a tiny Wasm fixture, without Clang/LLVM.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$scripts/generate_wasm_decimal_parser.sh" <<'PY'
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as location:
    root = Path(location)
    scripts = root / "Scripts"
    scripts.mkdir()
    generator = scripts / "generate_wasm_decimal_parser.sh"
    shutil.copyfile(sys.argv[1], generator)
    output = root / "Sources/CompilerBackend/Wasm/WasmDecimalParserBody.swift"
    output.parent.mkdir(parents=True)
    (scripts / "wasm_decimal_parse.c").touch()
    # Valid Wasm module: one () -> () function, exported as parse_exact_fp.
    wasm = root / "tiny.wasm"
    wasm.write_bytes(bytes.fromhex(
        "0061736d01000000 010401600000 03020100 "
        "0712010e70617273655f65786163745f66700000 0a040102000b"
    ))
    tools = root / "bin"
    tools.mkdir()
    trace = root / "trace"
    real_grep = shutil.which("grep")
    assert real_grep

    def tool(name, text):
        path = tools / name
        path.write_text("#!/usr/bin/env bash\nset -euo pipefail\n" + text)
        path.chmod(0o755)
        return path

    clang = tool("clang", """printf 'clang\\n' >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then cp "$FIXTURE" "$2"; exit 0; fi
    shift
done
exit 1
""")
    objdump = tool("llvm-objdump", """printf 'objdump\\n' >> "$TRACE"
if [[ "$FAIL_OBJDUMP" == 1 ]]; then exit 2; fi
printf '%s\\n' "$DISASSEMBLY"
""")
    tool("grep", """printf 'grep\\n' >> "$TRACE"
calls=$( "$REAL_GREP" -c '^grep$' "$TRACE" )
if [[ "$calls" == "$FAIL_GREP" ]]; then
    printf 'injected grep failure\\n' >&2
    exit 2
fi
exec "$REAL_GREP" "$@"
""")

    previous = b"previous generated body\n"
    def run(disassembly="  0: 0b end", *, fail_grep=0, fail_objdump=0):
        trace.write_text("")
        output.write_bytes(previous)
        env = {**os.environ, "PATH": str(tools) + os.pathsep + os.environ["PATH"],
               "CLANG": str(clang), "LLVM_OBJDUMP": str(objdump), "TRACE": str(trace),
               "FIXTURE": str(wasm), "REAL_GREP": real_grep,
               "DISASSEMBLY": disassembly, "FAIL_GREP": str(fail_grep),
               "FAIL_OBJDUMP": str(fail_objdump)}
        result = subprocess.run(["bash", str(generator)], env=env, capture_output=True, text=True)
        return result, trace.read_text().splitlines(), output.read_bytes()

    result, calls, body = run()
    assert result.returncode == 0 and b"0x00, 0x0B," in body and body != previous, (result, body)
    assert calls == ["clang", "objdump", "grep", "grep"], calls
    for line, expected, wanted_calls in (
        ("  0: 10 00 call 0", "generated function contains a direct call", ["clang", "objdump", "grep"]),
        ("  0: 23 00 global.get 0", "generated function references wasm globals", ["clang", "objdump", "grep", "grep"]),
        ("  0: 24 00 global.set 0", "generated function references wasm globals", ["clang", "objdump", "grep", "grep"]),
    ):
        result, calls, body = run(line)
        assert result.returncode == 1 and expected in result.stderr and body == previous, (line, result, body)
        assert calls == wanted_calls, calls
    result, calls, body = run(fail_objdump=1)
    assert result.returncode == 1 and "llvm-objdump failed" in result.stderr and body == previous
    assert calls == ["clang", "objdump"], calls

    failures = []
    for pass_number in (1, 2):
        result, calls, body = run(fail_grep=pass_number)
        if not (result.returncode == 1 and "grep failed;" in result.stderr
                and body == previous and calls == ["clang", "objdump"] + ["grep"] * pass_number):
            failures.append((pass_number, result.returncode, result.stderr, calls, body == previous))
    assert not failures, failures
print("Wasm decimal parser validation status and output preservation verified")
PY
