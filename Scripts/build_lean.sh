#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

if command -v sha256sum >/dev/null 2>&1; then
    hash=(sha256sum)
elif command -v shasum >/dev/null 2>&1; then
    hash=(shasum -a 256)
else
    echo 'error: Install sha256sum or shasum to build and verify the Lean parser.' >&2
    exit 1
fi

lean_bin=${LEAN:-lean}
case "$lean_bin" in
    /*) ;;
    */*) lean_bin="$PWD/$lean_bin" ;;
esac

cd "$(dirname "${BASH_SOURCE[0]}")/.."
source_dir=Sources/LeanParser
binding_tools=Scripts/lean_bindings
binding_swift=Sources/CompilerCore/Parser/GeneratedLeanBindings.swift
# Argument order is the Generate.py enum-code contract.
enum_sources=(
    Sources/CompilerCore/Sema/Models/SemanticsModels.swift
    Sources/CompilerCore/AST/ASTModels.swift
    Sources/CompilerSyntaxModel/PrimitiveType.swift
    Sources/CompilerCore/Sema/NameMangler.swift
    Sources/CompilerCore/Parser/LeanFeatures/LeanFeaturesAnnotations.swift
    Sources/CompilerCore/Parser/LeanEnumModels.swift
    Sources/CompilerCore/Sema/DataFlow/DeclarationPositionValidation.swift
    Sources/CompilerCore/Parser/LeanJVMABITypes.swift
    Sources/CompilerCore/AST/ASTExprModels.swift
    Sources/CompilerCore/Sema/TypeSystem/TypeModels.swift
)
case "$(uname -s)" in
    Darwin)
        library=liblean_parser.dylib
        libraries=("$library")
        platform_flags=(-dynamiclib -mmacosx-version-min=26.0 '-Wl,-install_name,@rpath/liblean_parser.dylib' -lc++)
        ;;
    Linux)
        library=liblean_parser.so
        libraries=("$library" libleanshared.so)
        platform_flags=(-shared -lstdc++ '-Wl,-z,defs' -lm -ldl -pthread)
        ;;
    *) echo 'The Lean parser build supports macOS and Linux.' >&2; exit 1 ;;
esac

resource_dir=Sources/CompilerCore/LeanParserResources
fingerprint_file="$resource_dir/.lean-parser-fingerprint"
build_id="$resource_dir/.build-id"

hash_sorted_paths() {
    local batch=() path
    while IFS= read -r path; do
        [[ -n "$path" ]] || continue
        batch+=("$path")
        if (( ${#batch[@]} >= 256 )); then
            "${hash[@]}" "${batch[@]}" || return 1
            batch=()
        fi
    done
    if (( ${#batch[@]} > 0 )); then
        "${hash[@]}" "${batch[@]}" || return 1
    fi
}

source_fingerprint() {
    local fingerprint
    fingerprint=$({
        uname -sm || return
        # Generated binding outputs are excluded: they are derived artifacts rewritten on every build.
        # LeanParser.swift is the Swift bridge. Its transport enums live in LeanEnumModels.swift.
        "${hash[@]}" "${enum_sources[@]}" || return
        "${hash[@]}" Scripts/build_lean.sh "$binding_tools"/*.py "$binding_tools"/*.lean "$source_dir/Bridge.c" "$source_dir/BridgeSupport.h" \
            "$source_dir/lakefile.toml" "$source_dir/lake-manifest.json" "$source_dir/lean-toolchain" || return
        { python3 -B "$binding_tools/RuntimeModules.py" --source-dir "$source_dir" --exclude-generated --format paths &&
            find "$source_dir/Bridge" -type f -name '*.c' ! -name 'TypedDispatch.c' ! -name 'TypedScalar.c'; } |
            LC_ALL=C sort | hash_sorted_paths
    } | "${hash[@]}" | cut -d ' ' -f 1) || return
    printf '%s\n' "$fingerprint"
}

library_fingerprints() (
    cd "$1" && "${hash[@]}" "${libraries[@]}"
)

if [[ ${1:-} == --print-source-fingerprint ]]; then
    source_fingerprint
    exit 0
fi

if [[ ${1:-} == --verify ]]; then
    for artifact in "${libraries[@]}"; do
        if [[ ! -s "$resource_dir/$artifact" ]]; then
            echo "error: Missing Lean parser resource $resource_dir/$artifact. Run bash Scripts/build_lean.sh." >&2
            exit 1
        fi
    done
    if [[ ! -s "$binding_swift" ]]; then
        echo 'error: Missing generated Lean Swift bindings. Run bash Scripts/build_lean.sh.' >&2
        exit 1
    fi
    current_sources=$(source_fingerprint)
    current_libraries=$(library_fingerprints "$resource_dir")
    current_binding=$("${hash[@]}" "$binding_swift")
    if [[ ! -s "$fingerprint_file" || $(<"$fingerprint_file") != "$current_sources"$'\n'"$current_libraries"$'\n'"$current_binding" ]]; then
        echo 'error: Stale Lean parser resources. Run bash Scripts/build_lean.sh to regenerate them.' >&2
        exit 1
    fi
    current_id=$("${hash[@]}" < "$fingerprint_file" | cut -d ' ' -f 1)
    if [[ ! -s "$build_id" || $(<"$build_id") != "$current_id" ]]; then
        echo 'error: Stale Lean parser build identity. Run bash Scripts/build_lean.sh.' >&2
        exit 1
    fi
    exit 0
fi

# xargs -P 0 requests unbounded workers, not zero workers. Reject an
# invalid explicit limit before generating artifacts or invoking the toolchain.
case "${1:-}" in
    --generate-enum-codes|--generate-bindings|--print-compile-config-key) ;;
    *)
        if [[ -n "${LEAN_BUILD_JOBS:-}" && ! "$LEAN_BUILD_JOBS" =~ ^[1-9][0-9]*$ ]]; then
            echo 'error: LEAN_BUILD_JOBS must be a positive integer' >&2
            exit 2
        fi
        ;;
esac

c_compiler=${CC:-}
if [[ $(uname -s) == Darwin ]]; then
    sdk_root=${SDKROOT:-}
    if [[ -z "$sdk_root" ]]; then
        sdk_root=$(xcrun --sdk macosx --show-sdk-path)
    fi
    if [[ ! -f "$sdk_root/usr/include/pthread.h" ]]; then
        echo "error: Selected macOS SDK does not provide pthread.h: $sdk_root" >&2
        exit 1
    fi
    platform_flags=(-isysroot "$sdk_root" "${platform_flags[@]}")
    if [[ -z "$c_compiler" ]]; then
        c_compiler=$(xcrun --sdk macosx --find clang)
    fi
fi
c_compiler=${c_compiler:-cc}

lean_prefix=$(cd "$source_dir" && "$lean_bin" --print-prefix)
version=$(cd "$source_dir" && "$lean_bin" --version)
toolchain=$(<"$source_dir/lean-toolchain")
if [[ "$version" != "Lean (version ${toolchain##*:v},"* ]]; then
    echo "Expected $toolchain, found $version" >&2
    exit 1
fi

lean_lib="$lean_prefix/lib/lean"
if [[ "$library" == *.dylib ]]; then
    runtime_link=("$lean_lib/libStd.a" "$lean_lib/libInit.a" "$lean_lib/libleanrt.a" "$lean_lib/libcadical.a" "$lean_prefix/lib/libgmp.a" "$lean_prefix/lib/libuv.a")
else
    runtime_link=(-L "$lean_lib" -lleanshared "-Wl,-rpath,\$ORIGIN")
fi

# Bridges see the Lean FFI prototypes through GeneratedLeanFFI.h, written below from the Lean IR.
ffi_include_dir="$source_dir/.lake/build/kswiftk-ffi"
ffi_header="$ffi_include_dir/GeneratedLeanFFI.h"

set_compile_flags() {
    compile_flags=(-fPIC -O2 -I "$2/include")
    if [[ "$1" == bridge ]]; then
        compile_flags+=(-I "$source_dir" -I "$ffi_include_dir")
    fi
    if [[ $(uname -s) == Darwin ]]; then
        compile_flags+=(-isysroot "$3" -mmacosx-version-min=26.0)
    fi
}
set_compile_flags ir "$lean_prefix" "${sdk_root:-}"
ir_compile_flags=("${compile_flags[@]}")
set_compile_flags bridge "$lean_prefix" "${sdk_root:-}"
bridge_compile_flags=("${compile_flags[@]}")

compile_config_key() {
    local scope=${1:-bridge}
    local -a compile_flags=()
    if [[ "$scope" != ir && "$scope" != bridge ]]; then
        echo "error: Unknown compile config key scope: $scope" >&2
        return 1
    fi
    set_compile_flags "$scope" '<lean_prefix>' '<sdk_root>'
    local fingerprint
    fingerprint=$({
        uname -sm || return
        printf 'scope=%s\n' "$scope"
        printf 'compiler=%s\n' "$c_compiler"
        command -v "$c_compiler" 2>/dev/null || printf '%s\n' "$c_compiler"
        "$c_compiler" --version 2>/dev/null || {
            echo 'error: C compiler version probe failed; refusing a partial compile key.' >&2
            return 1
        }
        printf 'flags='
        printf ' %q' "${compile_flags[@]}"
        printf '\n'
        printf 'toolchain=%s\n' "$toolchain"
        if [[ $(uname -s) == Darwin ]]; then
            local sdk_version
            sdk_version=$(xcrun --sdk macosx --show-sdk-version 2>/dev/null) || {
                echo 'error: macOS SDK version probe failed; refusing a partial compile key.' >&2
                return 1
            }
            printf 'sdk_version=%s\n' "$sdk_version"
        fi
        printf 'lean_headers:\n'
        (
            cd "$lean_prefix/include" || return
            find . -type f -name '*.h' | LC_ALL=C sort | hash_sorted_paths
        ) || return
        if [[ "$scope" == bridge ]]; then
            printf 'source_headers:\n'
            find "$source_dir" -type f -name '*.h' ! -path "$source_dir/.lake/*" | LC_ALL=C sort | hash_sorted_paths || return
        fi
    } | "${hash[@]}" | cut -d ' ' -f 1) || return
    printf '%s\n' "$fingerprint"
}

if [[ ${1:-} == --print-compile-config-key ]]; then
    compile_config_key "${2:-bridge}"
    exit 0
fi

build_dir=$(mktemp -d "$resource_dir/.build.XXXXXX")
trap 'rm -rf "$build_dir"' EXIT
generate_enum_codes() {
    python3 -B "$binding_tools/Generate.py" --enum-codes "${enum_sources[@]}" "$build_dir"
    binding_output GeneratedEnumCodes.lean "$source_dir/ParserProofs/GeneratedEnumCodes.lean"
}
generate_bindings() {
    generate_enum_codes
    local runtime_dir="$source_dir/ParserProofs/Runtime"
    local modules=()
    local describes=()
    local module describe
    python3 -B "$binding_tools/Discover.py" --runtime-dir "$runtime_dir" \
        --modules-output "$build_dir/describe-modules.txt" \
        --describes-output "$build_dir/describe-directives.txt"
    while IFS= read -r module; do modules+=("$module"); done < "$build_dir/describe-modules.txt"
    while IFS= read -r describe; do describes+=("$describe"); done < "$build_dir/describe-directives.txt"
    (cd "$source_dir" && "$lean_prefix/bin/lake" build "${modules[@]}")
    local schema_source="$PWD/$build_dir/Describe.lean"
    {
        printf 'import Lean\n'
        printf 'import %s\n' "${modules[@]}"
        awk '!/^import Lean$/' "$binding_tools/Describe.lean"
        printf '\n'
        # Keep binding output order independent of where the functions are defined.
        printf '%s\n' "${describes[@]}" | LC_ALL=C sort -k3,3
    } > "$schema_source"
    (cd "$source_dir" && "$lean_prefix/bin/lake" env "$lean_prefix/bin/lean" "$schema_source") > "$build_dir/schema.jsonl"
    python3 -B "$binding_tools/Generate.py" "$build_dir" \
        --expected-directives "$build_dir/describe-directives.txt" < "$build_dir/schema.jsonl"
    cat "$build_dir/GeneratedEnumCodes.swift" "$build_dir/Generated.swift" "$build_dir/Scalar.swift" > "$build_dir/GeneratedLeanBindings.swift"
}
binding_output() {
    # Generated bindings are build artifacts: always install the fresh output.
    if ! cmp -s "$build_dir/$1" "$2" 2>/dev/null; then
        mv "$build_dir/$1" "$2"
    fi
}
binding_mode=${1:-}
if [[ "$binding_mode" == --generate-enum-codes ]]; then
    generate_enum_codes
    exit 0
fi
if [[ "$binding_mode" != --generate-bindings ]]; then compiled_sources=$(source_fingerprint); fi
generate_bindings
rm -f "$source_dir/ParserProofs/Runtime/TypedDispatch.lean"
for shard in 0 1 2 3 4 5 6 7; do
    binding_output "TypedDispatch${shard}.lean" "$source_dir/ParserProofs/Runtime/TypedDispatch${shard}.lean"
done
binding_output TypedDispatch.c "$source_dir/Bridge/TypedDispatch.c"
binding_output TypedScalar.lean "$source_dir/ParserProofs/Runtime/TypedScalar.lean"
binding_output TypedScalar.c "$source_dir/Bridge/TypedScalar.c"
binding_output GeneratedLeanBindings.swift "$binding_swift"
if [[ "$binding_mode" == --generate-bindings ]]; then exit 0; fi

(cd "$source_dir" && "$lean_prefix/bin/lake" build ParserRuntime)
# Finish discovery successfully before consuming the list. Process
# substitutions do not propagate the status of the producing command.
ir_paths_file="$build_dir/runtime-ir-paths.txt"
python3 -B "$binding_tools/RuntimeModules.py" --source-dir "$source_dir" --format ir > "$ir_paths_file"
generated=()
while IFS= read -r ir_path; do
    [[ -n "$ir_path" ]] && generated+=("$ir_path")
done < "$ir_paths_file"
if (( ${#generated[@]} == 0 )); then
    echo "error: No Lean runtime IR files discovered for ParserRuntime." >&2
    exit 1
fi

# Initialize every runtime module so a feature bridge in Bridge/*.c needs no edit to Bridge.c.
# Lean module initializers are idempotent, so modules that Bridge.c already initializes are harmless.
# Keep the generated translation unit at a stable path so content-addressed
# objects can be reused across builds; only this generator writes that path.
object_cache_root="$source_dir/.lake/build/kswiftk-obj"
mkdir -p "$object_cache_root"
# Bridges take their kswiftk_lean_* prototypes from the C that Lean emitted.
python3 -B "$binding_tools/FFIHeader.py" --output "$ffi_header" "${generated[@]}"
runtime_modules="$object_cache_root/runtime_modules.c"
runtime_modules_tmp="$build_dir/runtime_modules.c"
runtime_module_name() {
    name=${1##*/}
    if [[ "$name" =~ ^[A-Za-z][A-Za-z0-9]*\.lean$ ]]; then
        # The common validated filename needs no external basename process.
        name=${name%.lean}
    else
        # Retain basename and command-substitution behavior for unusual
        # filenames, including the existing validation below.
        name=$(basename "$1" .lean)
    fi
}
{
    printf '#include "BridgeSupport.h"\n\n'
    for module in "$source_dir"/ParserProofs/Runtime/*.lean; do
        runtime_module_name "$module"
        if [[ ! "$name" =~ ^[A-Za-z][A-Za-z0-9]*$ ]]; then
            echo "error: Lean runtime module name must be alphanumeric: $module" >&2
            exit 1
        fi
        printf 'extern lean_object *initialize_leanParserProofs_ParserProofs_Runtime_%s(uint8_t builtin);\n' "$name"
    done
    printf '\nint kswiftk_lean_bridge_initialize_runtime_modules(void) {\n    lean_object *result;\n'
    for module in "$source_dir"/ParserProofs/Runtime/*.lean; do
        # The original basename substitution was a printf argument: retain
        # its output even if basename fails on this independent second pass.
        runtime_module_name "$module" || :
        printf '    result = initialize_leanParserProofs_ParserProofs_Runtime_%s(1);\n' "$name"
        printf '    if (!lean_io_result_is_ok(result)) {\n        lean_dec_ref(result);\n        return 0;\n    }\n'
        printf '    lean_dec_ref(result);\n'
    done
    printf '    return 1;\n}\n'
} > "$runtime_modules_tmp"
mv "$runtime_modules_tmp" "$runtime_modules"
bridge_paths_file="$build_dir/bridge-paths.txt"
find "$source_dir/Bridge" -type f -name '*.c' | LC_ALL=C sort > "$bridge_paths_file"
bridges=()
while IFS= read -r bridge; do
    bridges+=("$bridge")
done < "$bridge_paths_file"

c_jobs=${LEAN_BUILD_JOBS:-}
if [[ -z "$c_jobs" ]]; then
    if command -v nproc >/dev/null 2>&1 && c_jobs=$(nproc) && [[ "$c_jobs" =~ ^[1-9][0-9]*$ ]]; then
        :
    elif command -v sysctl >/dev/null 2>&1 && c_jobs=$(sysctl -n hw.logicalcpu 2>/dev/null) && [[ "$c_jobs" =~ ^[1-9][0-9]*$ ]]; then
        :
    else
        c_jobs=4
    fi
fi

bridge_sources=("$source_dir/Bridge.c" ${bridges[@]+"${bridges[@]}"} "$runtime_modules")

ir_config_hash=$(compile_config_key ir)
bridge_config_hash=$(compile_config_key bridge)
ir_obj_dir="$object_cache_root/ir-$ir_config_hash"
bridge_obj_dir="$object_cache_root/bridge-$bridge_config_hash"
mkdir -p "$ir_obj_dir" "$bridge_obj_dir"
objects=()
compile_triples="$build_dir/compile_triples.nul"
object_plan="$build_dir/object_plan.tsv"
: > "$compile_triples"
missing_count=0
python3 -B - "$bridge_obj_dir" "$ir_obj_dir" "$ffi_header" "${#bridge_sources[@]}" \
    "${bridge_sources[@]}" "${generated[@]}" > "$object_plan" <<'PY'
import hashlib
import importlib.util
import os
import sys

spec = importlib.util.spec_from_file_location(
    "ffi_header", "Scripts/lean_bindings/FFIHeader.py")
if spec is None or spec.loader is None:
    raise RuntimeError("unable to load Scripts/lean_bindings/FFIHeader.py")
ffi_header_mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ffi_header_mod)

bridge_dir = sys.argv[1]
ir_dir = sys.argv[2]
with open(sys.argv[3], "rb") as header:
    ffi_header = header.read()
try:
    prototypes = ffi_header_mod.generated_prototype_lines(ffi_header.decode("utf-8"))
except UnicodeDecodeError:
    prototypes = None
bridge_count = int(sys.argv[4])
all_sources = sys.argv[5:]
wanted_by_dir = {bridge_dir: set(), ir_dir: set()}

for index, src in enumerate(all_sources):
    kind = "bridge" if index < bridge_count else "ir"
    obj_dir = bridge_dir if kind == "bridge" else ir_dir
    h = hashlib.sha256()
    h.update(f"{len(src)}:{src}\0".encode())
    if kind == "ir":
        with open(src, "rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                h.update(chunk)
    else:
        # Bridge keys also need the source text to select referenced prototypes.
        with open(src, "rb") as f:
            src_bytes = f.read()
        h.update(src_bytes)
        if prototypes is None:
            ffi_key = ffi_header
        else:
            try:
                source_text = src_bytes.decode("utf-8")
            except UnicodeDecodeError:
                ffi_key = ffi_header
            else:
                ffi_key = ffi_header_mod.referenced_prototype_key(
                    source_text, prototypes).encode("utf-8")
        h.update(b"\0ffi\0" + ffi_key)
    obj = os.path.join(obj_dir, f"{h.hexdigest()}.o")
    wanted_by_dir[obj_dir].add(obj)
    missing = "0" if (os.path.isfile(obj) and os.path.getsize(obj) > 0) else "1"
    sys.stdout.write(f"{missing}\t{kind}\t{src}\t{obj}\n")

for obj_dir, wanted in wanted_by_dir.items():
    for entry in os.listdir(obj_dir):
        if not entry.endswith(".o"):
            continue
        path = os.path.join(obj_dir, entry)
        if os.path.isfile(path) and path not in wanted:
            os.remove(path)
PY
while IFS=$'\t' read -r is_missing kind src obj; do
    objects+=("$obj")
    if [[ "$is_missing" == "1" ]]; then
        printf '%s\0%s\0%s\0' "$kind" "$src" "$obj" >> "$compile_triples"
        missing_count=$((missing_count + 1))
    fi
done < "$object_plan"

compile_script="$build_dir/compile_one.sh"
{
    printf '#!/usr/bin/env bash\nset -euo pipefail\nkind="$1"\nsrc="$2"\nobj="$3"\noutput_tmp="$obj.tmp.$$"\n'
    # The compiler writes into the persistent cache only through this
    # process-owned temporary path. Graceful interruption must not strand it.
    printf '%s\n' 'cleanup_temp() { rm -f "$output_tmp"; }' 'trap cleanup_temp EXIT'
    printf '%s\n' 'trap "exit 143" TERM' 'trap "exit 130" INT'
    printf 'if [[ "$kind" == ir ]]; then\n    cmd=('
    for arg in "$c_compiler" "${ir_compile_flags[@]}"; do
        printf ' %q' "$arg"
    done
    printf ' )\nelse\n    cmd=('
    for arg in "$c_compiler" "${bridge_compile_flags[@]}"; do
        printf ' %q' "$arg"
    done
    printf ' )\nfi\n'
    printf 'if "${cmd[@]}" -c "$src" -o "$output_tmp"; then\n'
    printf '    mv "$output_tmp" "$obj"\n'
    printf 'else\n    status=$?\n    exit "$status"\nfi\n'
} > "$compile_script"

if (( missing_count > 0 )); then
    xargs -0 -n 3 -P "$c_jobs" bash "$compile_script" < "$compile_triples"
fi
printf 'Lean parser C objects: %d reused, %d compiled\n' \
    "$((${#objects[@]} - missing_count))" "$missing_count"

for old_object_dir in "$object_cache_root"/*; do
    [[ -d "$old_object_dir" && "$old_object_dir" != "$ir_obj_dir" && "$old_object_dir" != "$bridge_obj_dir" ]] || continue
    rm -rf "$old_object_dir"
done

"$c_compiler" "${objects[@]}" "${runtime_link[@]}" "${platform_flags[@]}" -o "$build_dir/$library"
if [[ "$library" == *.so ]]; then
    cp "$lean_lib/libleanshared.so" "$build_dir/"
fi
cp "$lean_prefix/LICENSE" "$resource_dir/Lean-LICENSE"
cp "$lean_prefix/LICENSES" "$resource_dir/Lean-LICENSES"
if [[ $(source_fingerprint) != "$compiled_sources" ]]; then
    echo 'Lean parser sources changed during the build. Run bash Scripts/build_lean.sh again.' >&2
    exit 1
fi
{
    printf '%s\n' "$compiled_sources"
    library_fingerprints "$build_dir"
    "${hash[@]}" "$binding_swift"
} > "$build_dir/fingerprint"
compiled_id=$("${hash[@]}" < "$build_dir/fingerprint" | cut -d ' ' -f 1)
for artifact in "${libraries[@]}"; do
    mv "$build_dir/$artifact" "$resource_dir/$artifact"
done
printf '%s\n' "$compiled_id" > "$build_dir/build-id"
mv "$build_dir/build-id" "$build_id"
mv "$build_dir/fingerprint" "$fingerprint_file"
