import ParserProofs.JVMBranchPatch

set_option warningAsError true

namespace ParserProofs.Runtime.JVMBranchPatchFFI

open ParserProofs.JVMBranchPatch

/-- Valid operands occupy at most 32 bits. The next value marks a rejected patch. -/
@[export kswiftk_lean_jvm_branch_patch_compute]
def compute (codeSize opcodePC targetPC : UInt64) (wide : Bool) : UInt64 :=
  let width : Width := if wide then .wide else .short
  let target := if targetPC == 18446744073709551615 then none else some targetPC.toNat
  match plan width codeSize.toNat opcodePC.toNat target with
  | some operand => UInt64.ofNat operand
  | none => 4294967296

end ParserProofs.Runtime.JVMBranchPatchFFI
