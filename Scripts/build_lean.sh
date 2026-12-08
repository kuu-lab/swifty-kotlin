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
case "$(uname -s)" in
    Darwin)
        library=liblean_parser.dylib
        libraries=("$library")
        platform_flags=(-dynamiclib -mmacosx-version-min=12.0 '-Wl,-install_name,@rpath/liblean_parser.dylib' -lc++)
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
swift_identity=Sources/CompilerCore/Parser/LeanParserBuildIdentity.swift

swift_identity_source() {
    printf 'enum LeanParserBuildIdentity {\n    static let fingerprint = "%s"\n}\n' "$1"
}

source_fingerprint() {
    {
        uname -sm
        # Generated binding outputs are excluded: they are derived artifacts rewritten on every build.
        "${hash[@]}" Scripts/build_lean.sh "$binding_tools"/*.py "$binding_tools"/*.lean "$source_dir/Bridge.c" "$source_dir/BridgeSupport.h" \
            "$source_dir/lakefile.toml" "$source_dir/lake-manifest.json" "$source_dir/lean-toolchain" || return
        { find "$source_dir/ParserProofs" -type f -name '*.lean' ! -name 'TypedDispatch.lean' ! -name 'TypedScalar.lean';
            find "$source_dir/Bridge" -type f -name '*.c' ! -name 'TypedScalar.c'; } |
            LC_ALL=C sort | while IFS= read -r module; do "${hash[@]}" "$module" || exit 1; done
    } | "${hash[@]}" | cut -d ' ' -f 1
}

library_fingerprints() (
    cd "$1" && "${hash[@]}" "${libraries[@]}"
)

if [[ ${1:-} == --verify ]]; then
    for artifact in "${libraries[@]}"; do
        if [[ ! -s "$resource_dir/$artifact" ]]; then
            echo "error: Missing Lean parser resource $resource_dir/$artifact. Run bash Scripts/build_lean.sh." >&2
            exit 1
        fi
    done
    current_sources=$(source_fingerprint)
    current_libraries=$(library_fingerprints "$resource_dir")
    if [[ ! -s "$fingerprint_file" || $(<"$fingerprint_file") != "$current_sources"$'\n'"$current_libraries" ]]; then
        echo 'error: Stale Lean parser resources. Run bash Scripts/build_lean.sh to regenerate them.' >&2
        exit 1
    fi
    current_id=$("${hash[@]}" < "$fingerprint_file" | cut -d ' ' -f 1)
    if [[ ! -s "$build_id" || $(<"$build_id") != "$current_id" ||
          ! -s "$swift_identity" || $(<"$swift_identity") != "$(swift_identity_source "$current_id")" ||
          ! -s "$binding_swift" ]]; then
        echo 'error: Stale Lean parser build identity. Run bash Scripts/build_lean.sh.' >&2
        exit 1
    fi
    exit 0
fi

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
    runtime_link=("$lean_lib/libStd.a" "$lean_lib/libInit.a" "$lean_lib/libleanrt.a" "$lean_prefix/lib/libgmp.a" "$lean_prefix/lib/libuv.a")
else
    runtime_link=(-L "$lean_lib" -lleanshared "-Wl,-rpath,\$ORIGIN")
fi

build_dir=$(mktemp -d "$resource_dir/.build.XXXXXX")
trap 'rm -rf "$build_dir"' EXIT
generate_bindings() {
    local runtime_dir="$source_dir/ParserProofs/Runtime"
    local modules=()
    local describes=()
    local lean_file mod_name line spec abi fn rest
    while IFS= read -r lean_file; do
        mod_name=$(basename "$lean_file" .lean)
        local file_matches=0
        while IFS= read -r line; do
            spec=${line#-- @describe }
            read -r abi fn rest <<< "$spec"
            if [[ "$abi" != "word" && "$abi" != "scalar" ]] || [[ -n "${rest:-}" ]]; then
                echo "error: Invalid -- @describe directive in $lean_file: $line" >&2
                exit 1
            fi
            if [[ -z "${fn:-}" ]]; then
                fn="ParserProofs.Runtime.$mod_name.run"
            fi
            describes+=("#describe $abi $fn")
            file_matches=$((file_matches + 1))
        done < <(grep -E '^-- @describe ' "$lean_file" || true)
        if (( file_matches > 0 )); then
            if [[ ! "$mod_name" =~ ^[A-Za-z][A-Za-z0-9]*$ ]]; then
                echo "error: Lean runtime module name must be alphanumeric: $lean_file" >&2
                exit 1
            fi
            modules+=("ParserProofs.Runtime.$mod_name")
        fi
    done < <(find "$runtime_dir" -maxdepth 1 -type f -name '*.lean' ! -name 'TypedDispatch.lean' ! -name 'TypedScalar.lean' | LC_ALL=C sort)
    if (( ${#modules[@]} == 0 )); then
        echo "error: No -- @describe directives found under $runtime_dir" >&2
        exit 1
    fi
    (cd "$source_dir" && "$lean_prefix/bin/lake" build "${modules[@]}")
    local schema_source="$PWD/$build_dir/Describe.lean"
    {
        printf 'import Lean\n'
        printf 'import %s\n' "${modules[@]}"
        awk '!/^import Lean$/' "$binding_tools/Describe.lean"
        printf '\n'
        printf '%s\n' "${describes[@]}"
    } > "$schema_source"
    (cd "$source_dir" && "$lean_prefix/bin/lake" env "$lean_prefix/bin/lean" "$schema_source") > "$build_dir/schema.jsonl"
    python3 -B "$binding_tools/Generate.py" "$build_dir" < "$build_dir/schema.jsonl"
    cat "$build_dir/Generated.swift" "$build_dir/Scalar.swift" > "$build_dir/GeneratedLeanBindings.swift"
}
binding_output() {
    # Generated bindings are build artifacts: always install the fresh output.
    if ! cmp -s "$build_dir/$1" "$2" 2>/dev/null; then
        mv "$build_dir/$1" "$2"
    fi
}
binding_mode=${1:-}
if [[ "$binding_mode" != --generate-bindings ]]; then compiled_sources=$(source_fingerprint); fi
generate_bindings
binding_output TypedDispatch.lean "$source_dir/ParserProofs/Runtime/TypedDispatch.lean"
binding_output TypedScalar.lean "$source_dir/ParserProofs/Runtime/TypedScalar.lean"
binding_output TypedScalar.c "$source_dir/Bridge/TypedScalar.c"
binding_output GeneratedLeanBindings.swift "$binding_swift"
if [[ "$binding_mode" == --generate-bindings ]]; then exit 0; fi

library_modules=()
generated=()
for module in "$source_dir"/ParserProofs/*.lean "$source_dir"/ParserProofs/Runtime/*.lean; do
    relative=${module#"$source_dir"/}
    mod_name=${relative%.lean}
    library_modules+=("${mod_name//\//.}")
    generated+=("$source_dir/.lake/build/ir/${relative%.lean}.c")
done
(cd "$source_dir" && "$lean_prefix/bin/lake" build "${library_modules[@]}")

# Initialize every runtime module so a feature bridge in Bridge/*.c needs no edit to Bridge.c.
# Lean module initializers are idempotent, so modules that Bridge.c already initializes are harmless.
runtime_modules="$build_dir/runtime_modules.c"
{
    printf '#include "BridgeSupport.h"\n\n'
    for module in "$source_dir"/ParserProofs/Runtime/*.lean; do
        name=$(basename "$module" .lean)
        if [[ ! "$name" =~ ^[A-Za-z][A-Za-z0-9]*$ ]]; then
            echo "error: Lean runtime module name must be alphanumeric: $module" >&2
            exit 1
        fi
        printf 'extern lean_object *initialize_ParserProofs_Runtime_%s(uint8_t builtin, lean_object *world);\n' "$name"
    done
    printf '\nint kswiftk_lean_bridge_initialize_runtime_modules(void) {\n    lean_object *result;\n'
    for module in "$source_dir"/ParserProofs/Runtime/*.lean; do
        printf '    result = initialize_ParserProofs_Runtime_%s(1, lean_io_mk_world());\n' "$(basename "$module" .lean)"
        printf '    if (!lean_io_result_is_ok(result)) {\n        lean_dec_ref(result);\n        return 0;\n    }\n'
        printf '    lean_dec_ref(result);\n'
    done
    printf '    return 1;\n}\n'
} > "$runtime_modules"
bridges=()
while IFS= read -r bridge; do
    bridges+=("$bridge")
done < <(find "$source_dir/Bridge" -type f -name '*.c' | LC_ALL=C sort)

c_jobs=${LEAN_BUILD_JOBS:-}
if [[ -z "$c_jobs" ]]; then
    if command -v nproc >/dev/null 2>&1; then
        c_jobs=$(nproc)
    elif command -v sysctl >/dev/null 2>&1; then
        c_jobs=$(sysctl -n hw.logicalcpu 2>/dev/null || echo 4)
    else
        c_jobs=4
    fi
fi

c_sources=("$source_dir/Bridge.c" ${bridges[@]+"${bridges[@]}"} "$runtime_modules" "${generated[@]}")
obj_dir="$build_dir/obj"
mkdir -p "$obj_dir"
objects=()
compile_pairs="$build_dir/compile_pairs.nul"
: > "$compile_pairs"
index=0
for src in "${c_sources[@]}"; do
    obj="$obj_dir/$(printf '%05d' "$index").o"
    objects+=("$obj")
    printf '%s\0%s\0' "$src" "$obj" >> "$compile_pairs"
    index=$((index + 1))
done

compile_flags=(-fPIC -O2 "-ffile-prefix-map=$build_dir=." -I "$lean_prefix/include" -I "$source_dir")
if [[ $(uname -s) == Darwin ]]; then
    compile_flags+=(-isysroot "$sdk_root" -mmacosx-version-min=12.0)
fi

compile_script="$build_dir/compile_one.sh"
{
    printf '#!/usr/bin/env bash\nset -euo pipefail\nexec'
    for arg in "$c_compiler" "${compile_flags[@]}"; do
        printf ' %q' "$arg"
    done
    printf ' -c "$1" -o "$2"\n'
} > "$compile_script"

xargs -0 -n 2 -P "$c_jobs" bash "$compile_script" < "$compile_pairs"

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
} > "$build_dir/fingerprint"
compiled_id=$("${hash[@]}" < "$build_dir/fingerprint" | cut -d ' ' -f 1)
for artifact in "${libraries[@]}"; do
    mv "$build_dir/$artifact" "$resource_dir/$artifact"
done
printf '%s\n' "$compiled_id" > "$build_dir/build-id"
swift_identity_source "$compiled_id" > "$build_dir/LeanParserBuildIdentity.swift"
if ! cmp -s "$build_dir/LeanParserBuildIdentity.swift" "$swift_identity"; then
    mv "$build_dir/LeanParserBuildIdentity.swift" "$swift_identity"
fi
mv "$build_dir/build-id" "$build_id"
mv "$build_dir/fingerprint" "$fingerprint_file"
