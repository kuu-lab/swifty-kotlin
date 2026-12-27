#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts" "$tmp/.github/workflows" "$tmp/.github/actions/local"
cp "$script_dir/check_action_pins.py" "$tmp/Scripts/"
check() { python3 "$tmp/Scripts/check_action_pins.py"; }
workflow="$tmp/.github/workflows/pins.yml"
action="$tmp/.github/actions/local/action.yaml"
sha=0123456789abcdef0123456789abcdef01234567
cat > "$workflow" <<YAML
name: pin check
jobs:
  smoke:
    runs-on: ubuntu-latest
    steps:
      - uses : actions/checkout@$sha
      - 'uses'  : 'actions/checkout@$sha' # pinned
      - "uses" : "actions/checkout@$sha"
      - 'uses' : ./.github/actions/local
        with:
          uses-extra : unrelated@text
          unused_uses : unrelated@text
      - name: "uses: descriptive text only"
        run: echo hello
      # - "uses" : actions/checkout@v4
YAML
cat > "$action" <<YAML
name: local
description: local example
runs:
  using: composite
  steps:
    - "uses" : 'actions/checkout@$sha'
YAML
check
echo 'PASS pinned plain/quoted keys and local action'
for key in "uses" "'uses'" '"uses"'; do
  for spacing in "" " " "  "; do
    cat > "$workflow" <<YAML
name: pin check
jobs:
  smoke:
    runs-on: ubuntu-latest
    steps:
      - $key$spacing: actions/checkout@v4
YAML
    if check > "$tmp/rejected.log" 2>&1; then
        echo "FAIL accepted unpinned $key$spacing mapping key" >&2
        exit 1
    fi
    grep -Fq '.github/workflows/pins.yml:6: remote uses must end in a full 40-character commit SHA: actions/checkout@v4' "$tmp/rejected.log"
  done
done
# Non-list job-level reusable workflow mapping and composite action mapping.
cat > "$workflow" <<'YAML'
name: pin check
jobs:
  smoke:
    'uses'  : example/repo/.github/workflows/build.yml@main
YAML
cat > "$action" <<'YAML'
name: local
description: local example
runs:
  using: composite
  steps:
    - "uses" : actions/checkout@v4
YAML
if check > "$tmp/rejected.log" 2>&1; then
    echo 'FAIL accepted unpinned reusable/composite action' >&2
    exit 1
fi
grep -Fq '.github/workflows/pins.yml:4: remote uses must end in a full 40-character commit SHA: example/repo/.github/workflows/build.yml@main' "$tmp/rejected.log"
grep -Fq '.github/actions/local/action.yaml:6: remote uses must end in a full 40-character commit SHA: actions/checkout@v4' "$tmp/rejected.log"
echo 'PASS quoted unpinned step, reusable workflow and composite action diagnostics'
