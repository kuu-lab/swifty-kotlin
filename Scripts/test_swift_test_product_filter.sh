#!/usr/bin/env bash
# Narrow only proven same-product filters; preserve the actual filter and no-match handling.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$script_dir" <<'PY'
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

scripts = Path(sys.argv[1])
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    (root / "Scripts/lib").mkdir(parents=True)
    for name in ("swift_test.sh", "lib/common.sh"):
        shutil.copyfile(scripts / name, root / "Scripts" / name)
    for product in ("CompilerBackendTests", "RuntimeTests"):
        (root / "Tests" / product).mkdir(parents=True)
    mock = root / "bin/swift"
    mock.parent.mkdir()
    mock.write_text('''#!/usr/bin/env python3
import json, os, re, sys
args = sys.argv[1:]
if '--help-hidden' in args:
    print('--build-system <build-system>\\n  (default: swiftbuild)')
    sys.exit(0)
with open(os.environ['TRACE'], 'w') as out:
    json.dump(args, out)
filters, product = [], None
for index, arg in enumerate(args):
    if arg == '--filter': filters.append(args[index + 1])
    elif arg.startswith('--filter='): filters.append(arg.split('=', 1)[1])
    elif arg == '--test-product': product = args[index + 1]
    elif arg.startswith('--test-product='): product = arg.split('=', 1)[1]
suite = 'CompilerBackendTests.CInteropSizeOfSourceOwnershipTests/'
names = [suite + 'sizeOfUsesOrdinaryReifiedDeclaration(mode:)',
         suite + 'sizeOfRejectsNonCVariable(sourceOwned:)', suite + 'unrelated()',
         'RuntimeTests.OtherTests/sizeOfRejectsNonCVariable()', 'RuntimeTests.OtherTests/other()']
try:
    selected = [name for name in names if (not product or name.startswith(product + '.'))
                and (not filters or any(re.search(pattern, name) for pattern in filters))]
except re.error:
    sys.exit(2)
for name in selected: print(name)
print('Test run with %d tests passed' % len(selected))
''')
    mock.chmod(0o700)
    trace = root / "trace.json"
    env = {**os.environ, "PATH": str(mock.parent) + os.pathsep + os.environ["PATH"],
           "TRACE": str(trace), "SWIFT_BUILD_SYSTEM": "swiftbuild", "SWIFT_TEST_BUILD_JOBS": "1",
           "KSWIFTK_CI_FAST_BUILD": "0", "KSWIFTK_USE_LLD": "0", "SWIFT_ENABLE_COMPILE_CACHE": "0"}
    for name in ("SWIFT_TEST_PRODUCT", "SWIFT_FRONTEND_THREADS", "SWIFT_TEST_WORKERS", "GITHUB_ACTIONS",
                 "KSWIFTK_VERIFY_MEMORY_BUDGET_MIB", "KSWIFTK_VERIFY_MEMORY_PER_WORKER_MIB"):
        env.pop(name, None)

    suite = r"^CompilerBackendTests\.CInteropSizeOfSourceOwnershipTests/"
    first, second = "sizeOfUsesOrdinaryReifiedDeclaration", "sizeOfRejectsNonCVariable"
    group = suite + f"({first}|{second})"
    other = r"^RuntimeTests\.OtherTests/other"

    def check(args, expected, status=0, matches=None, override=None):
        actual_env = {**env, **(override or {})}
        trace.unlink(missing_ok=True)
        result = subprocess.run(["bash", str(root / "Scripts/swift_test.sh"), *args], env=actual_env,
                                capture_output=True, text=True, timeout=15)
        command = json.loads(trace.read_text())
        assert command[0] == "test" and command[-len(args):] == args, (args, command)
        products = [command[i + 1] for i, arg in enumerate(command) if arg == "--test-product"]
        products += [arg.split("=", 1)[1] for arg in command if arg.startswith("--test-product=")]
        assert products == ([expected] if expected else []), (args, command, result.stderr)
        assert result.returncode == status, (args, result.stdout, result.stderr)
        if matches is not None:
            assert f"Test run with {matches} tests passed" in result.stdout, (args, result.stdout)
        return result

    check(["--filter", group], "CompilerBackendTests", matches=2)
    check(["--filter=" + group], "CompilerBackendTests", matches=2, override={"SWIFT_BUILD_SYSTEM": ""})
    check(["--filter", suite + first], "CompilerBackendTests", matches=1)
    check(["--filter", group + "|" + other], None, matches=3)
    check(["--filter", f"({group}|{other})"], None, matches=3)
    check(["--filter", suite + f"({first}|{second}"], None, status=2)
    check(["--filter", suite + f"({first}|{second})?"], None, matches=3)
    check(["--filter", suite + f"(?:{first}|{second})"], None, matches=2)
    check(["--filter", suite + f"({first}|{second}\\w*)"], None, matches=2)
    check(["--filter", suite + f"({first}\\|{second}|{second})"], None, matches=1)
    for prefix in (r"^CompilerBackendTests\.?(", r"^CompilerBackendTests\.*(", r"^CompilerBackendTests\.{0,1}("):
        check(["--filter", prefix + f"CInteropSizeOfSourceOwnershipTests/({first}|{second}))"], None, matches=2)
    check(["--filter", group.replace("CompilerBackendTests", "UnknownTests")], None, status=1, matches=0)
    check(["--filter", group, "--filter", other], None, matches=3)
    check(["--filter", group, "--skip-build"], None, matches=2)
    check(["--filter", group, "--list-tests"], None, matches=2)
    check(["--filter", group, "--build-system=native"], None, matches=2)
    check(["--filter", group, "--test-product=CompilerBackendTests"], "CompilerBackendTests", matches=2)
    check(["--filter", group], "CompilerBackendTests", matches=2,
          override={"SWIFT_TEST_PRODUCT": "CompilerBackendTests"})
    check(["--filter", group, "--test-product", "RuntimeTests"], "RuntimeTests", status=1, matches=0)
    unmatched = check(["--filter", suite + "(missing|alsoMissing)"], "CompilerBackendTests", status=1, matches=0)
    assert "no tests matched the filter" in unmatched.stderr
    print("PASS grouped same-module filter, conservative alternatives, overrides and no-match detection")
PY
