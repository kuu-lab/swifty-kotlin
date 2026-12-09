/-
Record-shaped klib compatibility decision for the generated scan binding.
Input layout: [abiPresent, abiCount, abiUnits..., sigPresent, sigCount, sigUnits...].
-/
import ParserProofs.KlibCompatibility

namespace ParserProofs.Runtime.KlibCompatibility

open ParserProofs.KlibCompatibility

structure Input where
  words : Array UInt64

structure Result where
  status : UInt64
  reason : UInt64

private def readSection (words : Array UInt64) (start : Nat) : Option (List Nat) × Nat :=
  let present := words[start]!
  let count := (words[start + 1]!).toNat
  let units := ((List.range count).map fun i => words[start + 2 + i]!.toNat)
  (if present == 0 then none else some units, start + 2 + count)

-- @describe word
def run (input : Input) : Result :=
  let (abi, afterAbi) := readSection input.words 0
  let (signatures, _) := readSection input.words afterAbi
  match compatibilityDecision abi signatures with
  | .supported => ⟨0, 0⟩
  | .missingAbi => ⟨1, 1⟩
  | .invalidAbi => ⟨1, 2⟩
  | .unsupportedAbi => ⟨1, 3⟩
  | .unsupportedSignatures => ⟨1, 4⟩

end ParserProofs.Runtime.KlibCompatibility
