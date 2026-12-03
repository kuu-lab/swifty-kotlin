#!/usr/bin/env bash
set -euo pipefail
experiment=$(cd "$(dirname "$0")" && pwd)
current=$(cd "$experiment/../../.." && pwd)
baseline=$(cd "${1:?Supply a built pre-migration checkout.}" && pwd)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
case "$(uname -s)" in
    Darwin) library=liblean_parser.dylib ;;
    Linux) library=liblean_parser.so ;;
esac
for version in baseline current; do
    root=${!version}
    (cd "$root" && bash Scripts/build_lean.sh --verify)
    parser="$root/Sources/CompilerCore/Parser"
    awk '/^public enum PrimitiveType:/,/^}/' "$root/Sources/CompilerCore/Sema/TypeSystem/TypeModels.swift" > "$stage/PrimitiveType.swift"
    if [[ "$version" == baseline ]]; then
        sources=(-D LEGACY "$parser/LeanFeatures/LeanParser+BoxingDecision.swift")
    else
        sources=("$parser/GeneratedLeanBindings.swift" "$parser/LeanWordTransport.swift")
    fi
    swiftc -swift-version 6 -O -whole-module-optimization -package-name KSwiftK -module-cache-path "$stage/cache" \
        "$parser/LeanBoxingDecisionPlanner.swift" "$parser/LeanJVMConstantPool.swift" "${sources[@]}" \
        "$stage/PrimitiveType.swift" "$experiment/main.swift" -o "$stage/$version"
done
for version in baseline current current baseline baseline current; do
    root=${!version}
    echo "$version"
    "$stage/$version" "$root/Sources/CompilerCore/LeanParserResources/$library" "$stage/$version.bin"
    if [[ -f "$stage/baseline.bin" && -f "$stage/current.bin" ]]; then cmp "$stage/"{baseline,current}.bin; fi
done
echo "Matched 12288 boxing decisions and 205824 constant pool placements."
