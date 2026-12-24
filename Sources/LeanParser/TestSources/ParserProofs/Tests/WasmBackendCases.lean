import ParserProofs.Runtime.WasmSymbolResolutionRuntime
import ParserProofs.Runtime.WasmPrimitiveOps
import ParserProofs.Runtime.WasmSectionsRuntime
import BackendProofs.WasmRuntimeShimPlanning
import ParserProofs.Runtime.WasmLoweringRuntime

section

/- Original module: WasmMaterializedShim. -/

namespace ParserProofs.Tests.WasmMaterializedShim

open ParserProofs.Runtime.WasmMaterializedShim

example : (run ⟨1, 1, 1, 0⟩).probeOrder = 0o54321 := by decide

end ParserProofs.Tests.WasmMaterializedShim

end

section

/- Original module: WasmPrimitiveOps. -/

namespace ParserProofs.Tests.WasmPrimitiveOps

open ParserProofs.Runtime.WasmPrimitiveOps

example : plan 3 = 0x7f := by decide
example : plan 10 = 0x159 := by decide
example : plan 14 = 0x200 := by decide
example : plan 15 = 0x37d := by decide
example : plan 16 = 0x400 := by decide
#guard (run ⟨#[8, 4, 13, 8]⟩).words == #[0x157, 0x81, 0x150, 0x157]

end ParserProofs.Tests.WasmPrimitiveOps

namespace ParserProofs.Tests.WasmSectionDataInput

open ParserProofs.Runtime.WasmCodeDataSectionsFFI

-- Two pairs: signed offset -1 and two bytes; offset 3 and empty payload.
-- This covers the first and final pair, offset bit reinterpretation, and order.
#guard (encode 11 #[0xffffffffffffffff, 2, 3, 0] ⟨#[0xaa, 0xbb]⟩).map ByteArray.data ==
  some #[2, 0, 0x41, 0x7f, 0x0b, 2, 0xaa, 0xbb, 0, 0x41, 3, 0x0b, 0]

#guard (encode 11 #[] ByteArray.empty).map ByteArray.data == some #[]
#guard (encode 11 #[0] ByteArray.empty).isNone
#guard (encode 11 #[0, 2] ⟨#[0xaa]⟩).isNone
#guard (encode 11 #[0, 0] ⟨#[0xaa]⟩).isNone

end ParserProofs.Tests.WasmSectionDataInput

namespace ParserProofs.Tests.WasmFunctionNames

open ParserProofs.WasmTypeImportFunction

#guard encodeFunctionNames [] == [4, 110, 97, 109, 101, 1, 1, 0]

#guard encodeFunctionNames [[], [0xC3, 0xA9]] ==
    [4, 110, 97, 109, 101, 1, 7, 2, 0, 0, 1, 2, 0xC3, 0xA9]

end ParserProofs.Tests.WasmFunctionNames

end

section

/- Original module: WasmShimCases. -/

namespace ParserProofs.Tests.WasmShimCases

section WasmReceiverShim

open ParserProofs.WasmReceiverShim

#guard select "kotlin.Lazy" "getValue" 3 == some "kk_lazy_get_value"
#guard select "kotlin.Lazy" "getValue" 1 == none
#guard select "kotlin.Result" "equals" 2 == some "kk_runtime_result_equals"
#guard select "kotlin.collections.Map" "get" 1 == none
#guard select "example.Result" "getOrNull" 1 == none

end WasmReceiverShim

section WasmStringShim

open ParserProofs.WasmStringShim

#guard select "contains$default" 4 true == some "__kk_wasm_string_contains_char_ic"
#guard select "lastIndexOf$default" 4 true == some "__kk_wasm_string_last_index_of_char_nostart"
#guard select "startsWith$default" 5 true == some "__kk_wasm_string_starts_with_at"
#guard select "joinToString" 6 false == some "__kk_string_joinToString"
#guard select "joinToString$default" 7 false == some "__kk_wasm_join_to_string_full"
#guard select "contains" 4 true == none

end WasmStringShim

end ParserProofs.Tests.WasmShimCases

end

section

/- Original module: WasmTypedWordPlans. -/

namespace ParserProofs.Tests.WasmTypedWordPlans

open ParserProofs.Runtime

private def bytes (s : String) : Array UInt64 :=
  s.toUTF8.data.map UInt8.toUInt64

private def component (s : String) : Array UInt64 :=
  #[s.utf8ByteSize.toUInt64] ++ bytes s

#guard
  let result := WasmBoxUnboxFFI.run ⟨component "kk_box_double"⟩
  result.valid && result.words == #[1, 29] ++ bytes "__kk_wasm_box_double_nullable"
#guard !(WasmBoxUnboxFFI.run ⟨#[1, 256]⟩).valid

#guard
  let result := WasmMemberThunkFFI.run ⟨#[2] ++ component "kotlin" ++ component "Any" ++ component "equals"⟩
  result.valid && result.words == #[2] ++ bytes "__kk_wasm_identity_eq"
#guard
  let result := WasmMemberThunkFFI.run ⟨#[3] ++ component "kotlin" ++ component "Any" ++ component "equals"⟩
  result.valid && result.words.isEmpty
#guard !(WasmMemberThunkFFI.run ⟨#[0, 1, 255]⟩).valid

#guard
  let result := WasmModuleSectionsFFI.run ⟨#[0, 0xFFFFFFFFFFFFFFFF, 1, 128]⟩
  result.valid && result.words == #[1, 0, 1, 0, 65, 0, 11, 1, 128, 1]
#guard !(WasmModuleSectionsFFI.run ⟨#[1, 0xFFFFFFFFFFFFFFFF, 0, 4, 97]⟩).valid

end ParserProofs.Tests.WasmTypedWordPlans

end
