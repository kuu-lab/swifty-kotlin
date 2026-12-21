import ParserProofs.Runtime.WasmLoweringRuntime
import ParserProofs.Runtime.WasmSectionsRuntime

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
