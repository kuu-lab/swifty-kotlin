#!/usr/bin/env bash
# Manual domain consolidation must not rewrite inactive binding directives.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PYTHONPATH="$scripts" python3 - <<'PY'
from merge_lean_domains import describe_names, explicit_describe

source = '''namespace ParserProofs.Runtime.Fixture
def payload : String := r#"
-- @describe word
more literal text
"#
/-
/- nested -/
-- @describe scalar
more comment text
-/
def run : Nat := 42
  -- @describe scalar
-- @describe word
end ParserProofs.Runtime.Fixture
-- @describe scalar ParserProofs.Runtime.Other.run
'''

assert describe_names(source, "Fixture") == [
    "word ParserProofs.Runtime.Fixture.run",
    "scalar ParserProofs.Runtime.Other.run",
]
expected = source.replace(
    "-- @describe word\nend ParserProofs.Runtime.Fixture",
    "-- @describe word ParserProofs.Runtime.Fixture.run\nend ParserProofs.Runtime.Fixture",
)
assert explicit_describe(source, "Fixture") == expected
assert explicit_describe(source.rstrip("\n"), "Fixture") == expected.rstrip("\n")
print("Lean domain active describe directives passed")
PY
