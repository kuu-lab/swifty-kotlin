import ParserProofs.InlineAnalysis

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.InlineMandatoryExpansion

open ParserProofs.InlineMandatoryExpansion

private def input (hasKnown body declaredExists declaredMatches externalMatches : Bool)
    (candidateCount : Nat) (uniqueBody : Bool) : IMEInput :=
  { hasKnown := hasKnown, knownBodyless := body, declaredExists := declaredExists,
    declaredMatches := declaredMatches, externalMatches := externalMatches,
    candidateCount := candidateCount, uniqueCandidateBodyless := uniqueBody }

#guard imeDecide (input true false true true false 1 true) == false
#guard imeDecide (input true true true true false 0 false) == true
#guard imeDecide (input true true false false false 0 false) == true
#guard imeDecide (input true true true false true 0 false) == true
#guard imeDecide (input true true true false false 1 true) == true
#guard imeDecide (input true true true false false 1 false) == false
#guard imeDecide (input true true true false false 2 true) == false
#guard imeDecide (input false false false false false 1 true) == true
#guard imeDecide (input false false false false false 0 false) == false

end ParserProofs.Tests.InlineMandatoryExpansion
end

section
namespace ParserProofs.Tests.InlineMetadataDependencies

open ParserProofs.InlineMetadataDependencies

private def row (node : UInt64) : StateM (Array UInt64) (Array UInt64) := do
  modify (·.push node)
  return match node with
  | 0 => #[1]
  | 2 => #[0, 3, 4, 1]
  | 4 => #[2, 3]
  | 1 => #[5, 6]
  | 3 => #[1]
  | 5 => #[1, 5]
  | _ => #[]

example : (Id.run ((collectM #[0, 2, 0] row).run #[]) ==
    ([0, 2, 4, 6], #[2, 4, 0, 1, 6, 5, 3])) = true := by native_decide

example : (Id.run ((collectM #[] row).run #[]) == ([], #[])) = true := by native_decide

end ParserProofs.Tests.InlineMetadataDependencies
end
