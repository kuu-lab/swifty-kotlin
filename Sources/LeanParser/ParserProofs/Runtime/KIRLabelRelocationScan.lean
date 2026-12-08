/-
Record-shaped KIR label relocation for the generated word binding.
Input: rows of (kind, target bits) pairs, the presence flag for the existing
stream's maximum label id, and that maximum's bit pattern. Output: validity
flag then one rewritten target bit pattern per input row, in order.
-/
import ParserProofs.KIRLabelRelocation

open ParserProofs.KIRLabelRelocation

namespace ParserProofs.Runtime.KIRLabelRelocationScan

structure Input where
  rows : Array UInt64
  hasExistingMax : Bool
  existingMax : UInt64

structure Result where
  valid : Bool
  targets : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

/-- Sign-extending decode of a 32-bit target pattern, matching the Swift
`Int32(bitPattern:)` interpretation of the wire words. -/
private def bitsToInt (bits : UInt64) : Int :=
  (bits.toUInt32.toInt32).toInt

/-- Two's-complement encode back to the low 32 bits. Values outside the
32-bit range wrap; those inputs overflow in the Swift implementation as
well, so the wrap is unobservable in practice. -/
private def intToBits (value : Int) : UInt64 :=
  UInt64.ofNat (value % (2^32)).toNat

private def decodeRow (words : Array UInt64) (row : Nat) : Option Row :=
  let kindWord := wordAt words (2 * row)
  let bits := wordAt words (2 * row + 1)
  if bits > 0xffffffff then
    none
  else
    match kindWord with
    | 0 => some ⟨.labelDef, bitsToInt bits⟩
    | 1 => some ⟨.jump, bitsToInt bits⟩
    | 2 => some ⟨.plainTarget, bitsToInt bits⟩
    | _ => none

-- @describe word
def run (input : Input) : Result :=
  let words := input.rows
  if words.size % 2 != 0 || input.existingMax > 0xffffffff then
    ⟨false, #[]⟩
  else
    let count := words.size / 2
    let decoded := (List.range count).map (decodeRow words)
    if decoded.any Option.isNone then
      ⟨false, #[]⟩
    else
      let rows := decoded.filterMap id
      let existingMax :=
        if input.hasExistingMax then some (bitsToInt input.existingMax) else none
      let relocated := relocate rows existingMax
      ⟨true, (relocated.map fun row => intToBits row.target).toArray⟩

end ParserProofs.Runtime.KIRLabelRelocationScan
