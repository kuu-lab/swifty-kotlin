#!/usr/bin/env bash
# Exercise the actual runtime initializer generator without rebuilding Lean.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 -B - "$scripts/build_lean.sh" <<'PY'
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

text = Path(sys.argv[1]).read_text()
start = 'runtime_modules_tmp="$build_dir/runtime_modules.c"'
end = 'mv "$runtime_modules_tmp" "$runtime_modules"'
fragment = text[text.index(start):text.index(end) + len(end)]
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    source = root / "source with spaces"
    runtime = source / "ParserProofs/Runtime"
    runtime.mkdir(parents=True)
    build = root / "build"
    build.mkdir()
    output = root / "runtime_modules.c"
    bin_dir = root / "bin"
    bin_dir.mkdir()
    trace = root / "basename-trace"
    wrapper = bin_dir / "basename"
    wrapper.write_text("""#!/usr/bin/env bash
printf 'basename\\n' >> "$TRACE"
if [[ "${FAIL_BASENAME:-0}" == 1 ]]; then exit 19; fi
exec "$REAL_BASENAME" "$@"
""")
    wrapper.chmod(0o755)
    real = shutil.which("basename")
    assert real

    def run(names, *, fail_basename=False, dotglob=False):
        for path in runtime.iterdir():
            path.unlink()
        for name in names:
            (runtime / name).touch()
        trace.write_text("")
        output.unlink(missing_ok=True)
        env = {**os.environ, "LC_ALL": "C", "PATH": str(bin_dir) + os.pathsep + os.environ["PATH"],
               "TRACE": str(trace), "REAL_BASENAME": real, "FAIL_BASENAME": str(int(fail_basename))}
        code = 'set -euo pipefail\nsource_dir="$1"; build_dir="$2"; runtime_modules="$3"\n'
        if dotglob:
            code += "shopt -s dotglob\n"
        result = subprocess.run(["bash", "-c", code + fragment, "_", str(source),
                                 str(build), str(output)], capture_output=True, env=env)
        return result, len(trace.read_text().splitlines()), output.read_bytes() if output.exists() else None

    def expected(names):
        lines = ['#include "BridgeSupport.h"\n\n']
        prefix = "initialize_leanParserProofs_ParserProofs_Runtime_"
        for name in names:
            lines.append(f"extern lean_object *{prefix}{name}(uint8_t builtin);\n")
        lines.append("\nint kswiftk_lean_bridge_initialize_runtime_modules(void) {\n    lean_object *result;\n")
        for name in names:
            lines.append(f"    result = {prefix}{name}(1);\n")
            lines.append("    if (!lean_io_result_is_ok(result)) {\n        lean_dec_ref(result);\n        return 0;\n    }\n")
            lines.append("    lean_dec_ref(result);\n")
        lines.append("    return 1;\n}\n")
        return "".join(lines).encode()

    result, calls, data = run(["Zeta.lean", "A2.lean", "Beta.lean"])
    assert result.returncode == 0 and data == expected(["A2", "Beta", "Zeta"]), result.stderr
    assert calls == 0, calls

    # Preserve inherited basename command-substitution behavior for unusual
    # names: trailing LF is stripped from the result before validation.
    result, calls, data = run(["Line\n.lean", "B.lean"])
    assert result.returncode == 0 and data == expected(["B", "Line"]), result.stderr
    assert calls == 2, calls

    # Malformed filenames and the empty glob still fail the original check.
    for names, bad, dotglob in (
        (["Bad-Name.lean"], "Bad-Name.lean", False),
        (["9Bad.lean"], "9Bad.lean", False),
        (["Älpha.lean"], "Älpha.lean", False),
        ([], "*.lean", False),
        ([".lean"], ".lean", True),
    ):
        result, calls, data = run(names, dotglob=dotglob)
        assert result.returncode == 1 and data is None and calls == 1, (names, result.stderr, calls)
        assert result.stderr == f"error: Lean runtime module name must be alphanumeric: {runtime / bad}\n".encode()
    result, calls, data = run(["Bad-Name.lean"], fail_basename=True)
    assert result.returncode == 19 and calls == 1 and data is None
print("Lean runtime initializer basename fast path verified")
PY
