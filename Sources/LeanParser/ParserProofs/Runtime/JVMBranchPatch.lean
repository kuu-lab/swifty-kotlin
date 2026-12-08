/-
Record-shaped JVM branch patch operand selection for the generated scalar binding.
-/
import ParserProofs.JVMBranchPatch

namespace ParserProofs.Runtime.JVMBranchPatch

open ParserProofs.JVMBranchPatch

structure Input where
  codeSize : UInt64
  opcodePC : UInt64
  targetPC : UInt64
  wide : UInt8

structure Result where
  operand : UInt64

-- @describe word
def run (input : Input) : Result :=
  let width : Width := if input.wide != 0 then .wide else .short
  let target := if input.targetPC == 18446744073709551615 then none else some input.targetPC.toNat
  match plan width input.codeSize.toNat input.opcodePC.toNat target with
  | some operand => ⟨UInt64.ofNat operand⟩
  | none => ⟨4294967296⟩

end ParserProofs.Runtime.JVMBranchPatch
