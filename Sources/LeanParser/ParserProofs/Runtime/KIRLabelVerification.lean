/-
Record-shaped KIR label verification for the generated word binding.
Input: inlineOnly flag, failure budget, then rows of instruction ID, kind, target bits.
Output: valid flag then the failing instruction ids.
-/
import ParserProofs.KIRLabelVerification

open ParserProofs.KIRLabelVerification

namespace ParserProofs.Runtime.KIRLabelVerification

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  failures : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def decodeRow (words : Array UInt64) (row : Nat) : Option Instruction :=
  let offset := 2 + row * 3
  let id := (wordAt words offset).toNat
  let kindWord := wordAt words (offset + 1)
  let target := wordAt words (offset + 2)
  if kindWord > 2 || target > 0xffffffff then
    none
  else
    let kind := match kindWord with
      | 0 => Kind.label
      | 1 => Kind.jump
      | _ => Kind.conditionalJump
    some ⟨id, kind, target.toUInt32.toInt32⟩

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := words.size
  let inlineOnly := wordAt words 0
  if count < 2 || (count - 2) % 3 != 0 || inlineOnly > 1 then
    ⟨0, #[]⟩
  else
    let budget := (wordAt words 1).toNat
    let rows := (count - 2) / 3
    let decoded := (List.range rows).map (decodeRow words)
    if decoded.any Option.isNone then
      ⟨0, #[]⟩
    else
      let instructions := decoded.filterMap id
      let failures := verify instructions (inlineOnly == 1) budget
      ⟨1, (failures.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.KIRLabelVerification
