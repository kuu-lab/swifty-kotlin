#!/usr/bin/env bash
# Dynamic filters must satisfy both their test-count and escaped-byte limits.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/lib"
cp "$script_dir/shard_swift_tests.sh" "$tmp/"
cp "$script_dir/lib/common.sh" "$tmp/lib/"
export TRACE="$tmp/trace" FIXTURE="$tmp/ids"
export PATH="$tmp/bin:$PATH"
export SWIFT_BUILD_SYSTEM=native KSWIFTK_CI_FAST_BUILD=0 SWIFT_ENABLE_COMPILE_CACHE=0
cat > "$tmp/bin/swift" <<'MOCK'
#!/usr/bin/env bash
cat "$FIXTURE"
MOCK
cat > "$tmp/swift_test.sh" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ "$1" == --skip-build && "$2" == --filter ]]
printf '%s\n' "$3" >> "$TRACE"
MOCK
chmod +x "$tmp/bin/swift"
run() {
    bash "$tmp/shard_swift_tests.sh" --mode dynamic --require-matches --list-filter '^Core\.'
}
# The first set exceeds Linux MAX_ARG_STRLEN under the old count-only cap.
# The second set exceeds 64 KiB only after UTF-8 encoding and regex escaping.
for shape in ascii escaped; do
    python3 - "$shape" "$FIXTURE" <<'PY'
import pathlib
import sys
alphabet = "a" * 360 if sys.argv[1] == "ascii" else "漢" * 80 + "(parameter:)" * 4
pathlib.Path(sys.argv[2]).write_text(
    "".join(f"Core.Suite/test{alphabet}{i:04d}()\n" for i in range(400)), encoding="utf-8")
PY
    : > "$TRACE"
    run
    python3 - "$TRACE" "$FIXTURE" <<'PY'
import pathlib
import re
import sys

patterns = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
expected = pathlib.Path(sys.argv[2]).read_text(encoding="utf-8").splitlines()
assert len(patterns) > 1, len(patterns)
seen = []
for pattern in patterns:
    assert len(pattern.encode("utf-8")) + 1 <= 64 * 1024
    literal_ids = [entry for entry in expected if re.search(pattern, entry)]
    assert 0 < len(literal_ids) <= 400
    assert len(literal_ids) == pattern.count("test")
    assert not set(seen).intersection(literal_ids)
    seen.extend(literal_ids)
assert seen == expected, (len(seen), len(expected))
PY
done
echo 'PASS escaped byte and count limits, exact ordered Unicode/parameter ID coverage'

# An oversize individual escaped identifier is an explicit error before
# any test invocation, even after ordinary earlier chunks were generated.
python3 - "$FIXTURE" <<'PY'
import pathlib
import sys
pathlib.Path(sys.argv[1]).write_text(
    "".join(f"Core.Suite/test{i:04d}()\n" for i in range(400))
    + "Core.Suite/testz" + "(" * 33000 + "()\n", encoding="utf-8")
PY
: > "$TRACE"
if run > "$tmp/error" 2>&1; then
    echo 'FAIL accepted an oversized individual escaped identifier' >&2
    exit 1
fi
grep -Fq 'escaped test identifier exceeds filter byte budget' "$tmp/error"
grep -Fq 'could not generate dynamic test filters' "$tmp/error"
[[ ! -s "$TRACE" ]]
echo 'PASS oversize individual ID fails before any test invocation'
