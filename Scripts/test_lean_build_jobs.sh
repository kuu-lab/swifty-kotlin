#!/usr/bin/env bash
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/repo/Scripts" "$tmp/repo/Sources/LeanParser" "$tmp/bin"
cp "$repo_root/Scripts/build_lean.sh" "$tmp/repo/Scripts/"
cat > "$tmp/bin/lean" <<'STUB'
#!/usr/bin/env bash
touch "$TRACE"
exit 42
STUB
cat > "$tmp/bin/uname" <<'STUB'
#!/usr/bin/env bash
echo Linux
STUB
chmod +x "$tmp/bin/lean" "$tmp/bin/uname"
export PATH="$tmp/bin:$PATH" TRACE="$tmp/trace" LEAN="$tmp/bin/lean"
for invalid in 0 -1 01 abc 1.5; do
    rm -f "$TRACE"
    status=0
    LEAN_BUILD_JOBS="$invalid" bash "$tmp/repo/Scripts/build_lean.sh" >"$tmp/out" 2>&1 || status=$?
    if [[ "$status" != 2 || -e "$TRACE" ]]; then
        echo "Invalid job count $invalid reached the Lean producer or returned wrong status: $status" >&2
        exit 1
    fi
    grep -F 'LEAN_BUILD_JOBS must be a positive integer' "$tmp/out"
done
# Valid and default job counts still reach toolchain setup; enum-only does not
# launch the C worker pool, so it need not validate that unrelated setting.
for valid in 2 ''; do
    rm -f "$TRACE"
    status=0
    LEAN_BUILD_JOBS="$valid" bash "$tmp/repo/Scripts/build_lean.sh" >"$tmp/out" 2>&1 || status=$?
    [[ "$status" == 42 && -e "$TRACE" ]]
done
rm -f "$TRACE"
status=0
LEAN_BUILD_JOBS=0 bash "$tmp/repo/Scripts/build_lean.sh" --generate-enum-codes >"$tmp/out" 2>&1 || status=$?
[[ "$status" == 42 && -e "$TRACE" ]]
echo 'Lean C worker limits validated before producer work'
