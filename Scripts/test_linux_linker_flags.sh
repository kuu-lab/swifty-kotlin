#!/usr/bin/env bash
# Verify Linux lld flag selection and opt-out behavior in Scripts/lib/common.sh.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$script_dir/lib/common.sh"

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

assert_eq() {
    local actual="$1"
    local expected="$2"
    local label="$3"
    if [[ "$actual" != "$expected" ]]; then
        echo "FAIL ($label): expected '$expected', got '$actual'" >&2
        exit 1
    fi
}

run_helper() {
    local PATH="$1"
    local host_os="$2"
    local use_lld="$3"
    local mode="$4"
    shift 4
    flags=()
    KSWIFTK_HOST_OS="$host_os" KSWIFTK_USE_LLD="$use_lld" \
        kswiftk_append_linux_linker_flags flags "$mode" "$@"
}

# 1. Unversioned ld.lld on PATH -> -Xswiftc -use-ld=lld
mkdir -p "$scratch/unversioned"
printf '#!/usr/bin/env bash\nexit 0\n' > "$scratch/unversioned/ld.lld"
chmod +x "$scratch/unversioned/ld.lld"

run_helper "$scratch/unversioned" Linux 1 build
assert_eq "${flags[*]}" "-Xswiftc -use-ld=lld" "unversioned ld.lld"

# 2. Only versioned ld.lld-N on PATH -> selects highest version with --ld-path
mkdir -p "$scratch/versioned"
for ver in 16 18; do
    printf '#!/usr/bin/env bash\nexit 0\n' > "$scratch/versioned/ld.lld-$ver"
    chmod +x "$scratch/versioned/ld.lld-$ver"
done

run_helper "$scratch/versioned" Linux 1 build
assert_eq "${flags[*]}" "-Xswiftc -use-ld=lld -Xswiftc --ld-path=$scratch/versioned/ld.lld-18" "versioned ld.lld-18"

# 3. No lld available -> graceful no-op
mkdir -p "$scratch/empty"
run_helper "$scratch/empty" Linux 1 build
assert_eq "${flags[*]-}" "" "missing lld fallback"

# 4. Explicit opt-out via KSWIFTK_USE_LLD=0 -> no-op
run_helper "$scratch/unversioned" Linux 0 build
assert_eq "${flags[*]-}" "" "KSWIFTK_USE_LLD=0 opt-out"

# 5. Non-Linux host -> no-op
run_helper "$scratch/unversioned" Darwin 1 build
assert_eq "${flags[*]-}" "" "Darwin no-op"

# 6. mode=list -> no-op (swift test list does not accept linker flags)
run_helper "$scratch/unversioned" Linux 1 list
assert_eq "${flags[*]-}" "" "mode=list no-op"

# 7. Explicit caller -use-ld override -> preserved without appending lld
run_helper "$scratch/unversioned" Linux 1 build -Xswiftc -use-ld=bfd
assert_eq "${flags[*]-}" "" "caller -use-ld=bfd override"

echo "test_linux_linker_flags.sh: all assertions passed."
