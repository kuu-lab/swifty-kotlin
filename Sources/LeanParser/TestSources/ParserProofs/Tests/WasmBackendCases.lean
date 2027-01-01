import ParserProofs.Runtime.WasmCallToSymbol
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

-- Two pairs: signed offset -1 and two payload bytes; offset 3 and empty.
-- Frame-only transport must retain the exact signed LEB encoding and order.
#guard
  let plan := run ⟨#[0xffffffffffffffff, 2, 3, 0], 11, 2⟩
  plan.valid && plan.frames == #[0x2010000, 0x20b7f4100050002, 0xb034100050000]

#guard (run ⟨#[], 11, 0⟩).valid && (run ⟨#[], 11, 0⟩).frames.isEmpty
#guard !(run ⟨#[0], 11, 0⟩).valid
#guard !(run ⟨#[0, 2], 11, 1⟩).valid
#guard !(run ⟨#[0, 0], 11, 1⟩).valid

-- Missing body emits a complete default frame; present-empty emits only
-- the zero length. Neither consumes a payload byte.
#guard
  let plan := run ⟨#[0xffffffffffffffff, 0, 2], 10, 2⟩
  plan.valid && plan.frames == #[0x3010000, 0xb0002030000, 0x10000, 0x2010002]
#guard !(run ⟨#[2], 10, 1⟩).valid
#guard !(run ⟨#[1], 10, 2⟩).valid
#guard
  let plan := run ⟨#[65536], 10, 65536⟩
  plan.valid && plan.frames == #[0x1010000, 0xffffffffffffffff, 65536, 3, 0x80, 0x80, 4]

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
#guard
  let result := WasmBoxUnboxFFI.run ⟨component "kk_box_uint_static"⟩
  result.valid && result.words == #[1] ++ component "__kk_wasm_box_uint"
#guard
  let result := WasmBoxUnboxFFI.run ⟨component "kk_unbox_int"⟩
  result.valid && result.words == #[2] ++ component "__kk_wasm_unbox_int"
#guard
  let result := WasmBoxUnboxFFI.run ⟨component "kk_box_int_static"⟩
  result.valid && result.words == #[1] ++ component "__kk_wasm_box_int"
#guard
  let result := WasmBoxUnboxFFI.run ⟨component "kk_box_unit"⟩
  result.valid && result.words == #[1] ++ component "__kk_wasm_box_unit"
#guard
  let result := WasmBoxUnboxFFI.run ⟨component "kk_box_long_nonnull_static"⟩
  result.valid && result.words == #[1] ++ component "__kk_wasm_box_long_raw"
#guard
  let result := WasmBoxUnboxFFI.run ⟨component "kk_box_ulong_static"⟩
  result.valid && result.words == #[1] ++ component "__kk_wasm_box_ulong_nullable"
#guard
  let result := WasmBoxUnboxFFI.run ⟨component "kk_box_double_nonnull_static"⟩
  result.valid && result.words == #[1] ++ component "__kk_wasm_box_double_raw"
#guard
  let result := WasmBoxUnboxFFI.run ⟨component "kk_unbox_bool_static"⟩
  result.valid && result.words == #[2] ++ component "__kk_wasm_unbox_bool"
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

section
namespace ParserProofs.Tests.WasmTableSlots

#guard ParserProofs.WasmTableSlots.wtSlotOf? (2^130) [3, 2^130, 2^130] == some 1
#guard ParserProofs.WasmTableSlots.wtSlotOf? 9 [4, 2, 4] == none
#guard ParserProofs.WasmTableSlots.wtSlotOf? 9 [] == none
#guard ParserProofs.WasmTableSlots.wtPlan [2^130, 4, 2^130, 5, 4] == [2^130, 4, 5]

private def tableWire (words : Array UInt64) : UInt64 × UInt64 × UInt64 × Array UInt64 :=
  let result := ParserProofs.Runtime.WasmTableSlots.run ⟨words⟩
  (result.valid, result.slot, result.tableCount, result.table)

#guard tableWire #[0, 9] == (1, 0, 1, #[9])
#guard tableWire #[3, 4, 2, 4, 4] == (1, 0, 3, #[4, 2, 4])
#guard tableWire #[3, 4, 2, 4, 2] == (1, 1, 3, #[4, 2, 4])
#guard tableWire #[3, 4, 2, 4, 9] == (1, 3, 4, #[4, 2, 4, 9])
#guard tableWire #[1, 0xffffffffffffffff, 0xffffffffffffffff] ==
  (1, 0, 1, #[0xffffffffffffffff])
#guard tableWire #[] == (0, 0, 0, #[])
#guard tableWire #[0] == (0, 0, 0, #[])
#guard tableWire #[0xffffffffffffffff, 0] == (0, 0, 0, #[])
#guard tableWire #[1, 2, 3, 4] == (0, 0, 0, #[])

end ParserProofs.Tests.WasmTableSlots
end

section
namespace ParserProofs.Tests.WasmBoxUnboxPrefix

#guard ParserProofs.WasmBoxUnbox.wbuHasPrefix [] []
#guard ParserProofs.WasmBoxUnbox.wbuHasPrefix [] [0, 255]
#guard ParserProofs.WasmBoxUnbox.wbuHasPrefix [0, 255] [0, 255]
#guard ParserProofs.WasmBoxUnbox.wbuHasPrefix [0, 255] [0, 255, 1]
#guard !ParserProofs.WasmBoxUnbox.wbuHasPrefix [0, 255] [0]
#guard !ParserProofs.WasmBoxUnbox.wbuHasPrefix [0, 255] [255, 0]
#guard !ParserProofs.WasmBoxUnbox.wbuHasPrefix [0] []

#guard ParserProofs.WasmBoxUnbox.wbuFamily "kk_box_".toUTF8.data.toList == .box
#guard ParserProofs.WasmBoxUnbox.wbuFamily "kk_unbox_".toUTF8.data.toList == .unbox
#guard ParserProofs.WasmBoxUnbox.wbuFamily "xkk_box_".toUTF8.data.toList == .none

#guard
  let r := ParserProofs.Runtime.WasmBoxUnboxFFI.run ⟨#[7,107,107,95,98,111,120,95]⟩
  r.valid && r.words == #[1,0]
#guard
  let r := ParserProofs.Runtime.WasmBoxUnboxFFI.run ⟨#[9,107,107,95,117,110,98,111,120,95]⟩
  r.valid && r.words == #[2,0]
#guard
  let r := ParserProofs.Runtime.WasmBoxUnboxFFI.run ⟨#[8,120,107,107,95,98,111,120,95]⟩
  r.valid && r.words == #[0,0]

end ParserProofs.Tests.WasmBoxUnboxPrefix
end
