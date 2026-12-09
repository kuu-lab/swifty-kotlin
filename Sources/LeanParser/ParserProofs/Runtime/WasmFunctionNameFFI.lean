import ParserProofs.WasmFunctionName

set_option warningAsError true

namespace ParserProofs.Runtime.WasmFunctionNameFFI

open ParserProofs.WasmFunctionName

@[extern "kswiftk_lean_wasm_function_name_query"]
opaque query (context : USize) (kind : UInt8) (endOffset : UInt64) : UInt64

private def Query.tag : ParserProofs.WasmFunctionName.Query → UInt8
  | .namespaceSeparator => 0
  | .syntheticIDSuffix => 1
  | .numberSuffix => 2
  | .syntheticPrefix => 3

@[export kswiftk_lean_wasm_function_name_end]
def compute (context : USize) (endOffset : UInt64) : UInt64 :=
  demangledEnd (fun kind endOffset =>
    let result := query context (Query.tag kind) endOffset
    if result == 18446744073709551615 then none else some result) endOffset

end ParserProofs.Runtime.WasmFunctionNameFFI
