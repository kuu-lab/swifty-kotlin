"""Specialize fixed-width records to scalar arguments and a packed return value."""
import hashlib
import json


WIDTH = {f"UInt{bits}": bits for bits in (8, 16, 32, 64)}


def generate_scalars(operations, out):
    lean = []
    imports = []
    c = ['#include "BridgeSupport.h"']
    swift = []
    for entry in operations:
        op = entry["operation"]
        inputs = op["input"]["fields"]
        outputs = op["output"]["fields"]
        if any(typ not in WIDTH for _, typ in inputs + outputs):
            raise ValueError(f"unsupported scalar ABI for {op['function']}")
        bits = sum(WIDTH[typ] for _, typ in outputs)
        # Reserve the all-ones value for a runtime initialization failure.
        carrier = next((typ for typ, width in WIDTH.items() if width > bits), None)
        if carrier is None:
            raise ValueError(f"unsupported scalar ABI for {op['function']}")

        function = op["function"]
        feature = function.split(".")[-2]
        schema = json.dumps(["scalar-v1", op], sort_keys=True, separators=(",", ":"))
        symbol = "kswiftk_scalar_" + hashlib.sha256(schema.encode()).hexdigest()[:16]
        module = entry["module"]
        if module not in imports:
            imports.append(module)
        params = " ".join(f"({field} : {typ})" for field, typ in inputs)
        fields = ", ".join(f"{field} := {field}" for field, _ in inputs)

        offset = 0
        packed = []
        decoded = []
        for field, typ in outputs:
            value = f"result.{field}.to{carrier}"
            packed.append(f"({value} <<< {offset})" if offset else value)
            source = f"raw >> {offset}" if offset else "raw"
            decoded.append(f"{field}: {typ}(truncatingIfNeeded: {source})")
            offset += WIDTH[typ]
        # Packing inside each match arm avoids allocating the intermediate Lean record.
        result_type = op["output"]["name"]
        lean += [f"namespace ParserProofs.Runtime.{feature}",
                 f"@[inline] private def packScalar (result : {result_type}) : {carrier} :=",
                 "  " + " ||| ".join(packed),
                 f"@[export {symbol}_compute]",
                 f"def scalar {params} : {carrier} :=",
                 f"  (show {{word : {carrier} // word = packScalar ({function} {{ {fields} }})}} from by",
                 f"    unfold {function}",
                 "    try dsimp only",
                 "    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val",
                 f"end ParserProofs.Runtime.{feature}"]

        ctype = f"uint{WIDTH[carrier]}_t"
        args = ", ".join(f"uint{WIDTH[typ]}_t {field}" for field, typ in inputs)
        names = ", ".join(field for field, _ in inputs)
        c += [f"extern {ctype} {symbol}_compute({args});",
              f"{ctype} {symbol}({args}) {{",
              f"    if (!kswiftk_lean_bridge_prepare_thread()) return UINT{WIDTH[carrier]}_MAX;",
              f"    return {symbol}_compute({names});", "}"]

        types = ", ".join(typ for _, typ in inputs)
        members = ", ".join(f"row.{field}" for field, _ in inputs)
        swift += [f"struct {feature}Scalar: Sendable {{",
                  f"    private typealias Entry = @convention(c) ({types}) -> {carrier}",
                  "    private let entry: Entry",
                  "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
                  f'        guard let address = resolve("{symbol}") else {{ return nil }}',
                  "        entry = unsafeBitCast(address, to: Entry.self)", "    }",
                  f"    func call(_ row: {feature}Input) -> {feature}Result? {{",
                  f"        let raw = entry({members})",
                  "        guard raw != .max else { return nil }",
                  f"        return {feature}Result(" + ", ".join(decoded) + ")",
                  "    }", "}"]
    names = [entry["operation"]["function"].split(".")[-2] for entry in operations]
    swift += ["", "struct LeanScalarBindings: Sendable {"]
    for name in names:
        swift.append(f"    let {name[0].lower() + name[1:]}: {name}Scalar")
    swift.append("    init?(resolve: (String) -> UnsafeMutableRawPointer?) {")
    for name in names:
        member = name[0].lower() + name[1:]
        swift.append(f"        guard let {member} = {name}Scalar(resolve: resolve) else {{ return nil }}")
        swift.append(f"        self.{member} = {member}")
    swift += ["    }", "}"]
    lean_imports = ["import " + module for module in reversed(imports)]
    (out / "TypedScalar.lean").write_text("\n".join(lean_imports + lean) + "\n")
    (out / "TypedScalar.c").write_text("\n".join(c) + "\n")
    (out / "Scalar.swift").write_text("\n".join(swift) + "\n")
