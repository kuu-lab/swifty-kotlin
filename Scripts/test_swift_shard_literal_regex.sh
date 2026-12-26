#!/usr/bin/env bash
# Regex escapes must survive transport to dynamic test discovery unchanged.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/lib" "$tmp/bin"
cp "$script_dir/shard_swift_tests.sh" "$tmp/"
cp "$script_dir/lib/common.sh" "$tmp/lib/"
export PATH="$tmp/bin:$PATH" SHARD_REGEX_LOG="$tmp/calls"
export SWIFT_BUILD_SYSTEM=native KSWIFTK_CI_FAST_BUILD=0 SWIFT_ENABLE_COMPILE_CACHE=0
cat > "$tmp/bin/swift" <<'STUB'
#!/usr/bin/env bash
set -eu
[[ "$*" == 'test list --skip-build --build-system native' ]]
printf '%s\n' \
  'Core.Suite/keep()' \
  'CoreXSuite/other()' \
  'Core.Suite/skip.name()' \
  'Core.Suite/skipXname()'
STUB
cat > "$tmp/swift_test.sh" <<'STUB'
#!/usr/bin/env bash
set -eu
[[ "$1" == --skip-build && "$2" == --filter ]]
printf '%s\n' "$3" > "$SHARD_REGEX_LOG"
STUB
chmod +x "$tmp/bin/swift"
for exclude in '/skip\.name' '/skip\.name\('; do
    bash "$tmp/shard_swift_tests.sh" --mode dynamic --require-matches \
   --list-filter '^Core\.Suite/' --list-exclude "$exclude" \
   > "$tmp/output" 2>&1 || { cat "$tmp/output" >&2; exit 1; }
python3 - "$SHARD_REGEX_LOG" <<'PY'
import re, sys
from pathlib import Path
pattern = re.compile(Path(sys.argv[1]).read_text().strip())
discovered = ['Core.Suite/keep()', 'CoreXSuite/other()', 'Core.Suite/skip.name()', 'Core.Suite/skipXname()']
selected = [name for name in discovered if pattern.search(name)]
assert selected == ['Core.Suite/keep()', 'Core.Suite/skipXname()'], selected
PY
done
echo 'Dynamic shard filter/exclusion regex escapes preserved.'
