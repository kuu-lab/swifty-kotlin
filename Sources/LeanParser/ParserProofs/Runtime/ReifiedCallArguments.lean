import ParserProofs.InlineGenericTypePlans

namespace ParserProofs.Runtime.ReifiedCallArguments

open ParserProofs.ReifiedCallArguments

structure ScanInput where
  parameterFacts : Array UInt64
  isKotlinArrayOf : Bool

structure ScanResult where
  words : Array UInt64

private def decodeParameter (facts : Array UInt64) (index : Nat) : Parameter :=
  let offset := index * 6
  let argument := if facts[offset + 1]! == 1 then
    let intersectionSize := facts[offset + 3]!.toNat
    let intersection := if intersectionSize == 0 then none else
      some ⟨intersectionSize - 1, facts[offset + 4]!.toNat, facts[offset + 5]!.toNat⟩
    some { containsCapture := facts[offset + 2]! == 1, intersection }
  else
    none
  { isReified := facts[offset]! == 1, argument }

private def encodeDiagnostic : Option Diagnostic → UInt64
  | none => 0
  | some .capture => 1
  | some .intersection => 2

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let parameters := (List.range (input.parameterFacts.size / 6)).map (decodeParameter input.parameterFacts)
  ⟨((plan input.isKotlinArrayOf parameters).map encodeDiagnostic).toArray⟩

end ParserProofs.Runtime.ReifiedCallArguments
