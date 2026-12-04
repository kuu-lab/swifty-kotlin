import ParserProofs.InlineMandatoryExpansion

/-!
FFI wrapper for mandatory inline-expansion residue decisions.
Input layout: `[hasKnown, knownBodyless, declaredExists, declaredMatches,
externalMatches, candidateCount, uniqueCandidateBodyless]`. Boolean words must
be 0 or 1. Output is one word: 1 when the call is mandatory residue.
-/

namespace ParserProofs.Runtime.InlineMandatoryExpansionFFI

open ParserProofs.InlineMandatoryExpansion

@[extern "kswiftk_lean_word_plan_read_input"]
opaque imeReadInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque imeWriteOutput (context : USize) (index value : UInt64) : IO Unit

private def imeBool (context : USize) (index : Nat) : Option Bool := do
  let word := (imeReadInput context index.toUInt64).toNat
  guard (word ≤ 1)
  return word == 1

@[export kswiftk_lean_inline_mandatory_expansion_compute]
def imeCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount.toNat != 7 then
    return failure
  let some hasKnown := imeBool context 0 | return failure
  let some knownBodyless := imeBool context 1 | return failure
  let some declaredExists := imeBool context 2 | return failure
  let some declaredMatches := imeBool context 3 | return failure
  let some externalMatches := imeBool context 4 | return failure
  let candidateCount := (imeReadInput context 5).toNat
  let some uniqueCandidateBodyless := imeBool context 6 | return failure
  let input : IMEInput := {
    hasKnown := hasKnown
    knownBodyless := knownBodyless
    declaredExists := declaredExists
    declaredMatches := declaredMatches
    externalMatches := externalMatches
    candidateCount := candidateCount
    uniqueCandidateBodyless := uniqueCandidateBodyless
  }
  imeWriteOutput context 0 (if imeDecide input then 1 else 0)
  return 1

end ParserProofs.Runtime.InlineMandatoryExpansionFFI
