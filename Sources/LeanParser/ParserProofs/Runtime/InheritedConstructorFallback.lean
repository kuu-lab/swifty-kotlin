import ParserProofs.ClassConstructorCandidates

namespace ParserProofs.Runtime.InheritedConstructorFallback

open ParserProofs.ClassConstructorCandidates

structure ScanInput where
  words : Array UInt64
  hasViableInherited : UInt8

structure ScanResult where
  words : Array UInt64

/-
One membership flag per candidate, in resolution order. Output contains the positions
that remain eligible after probing the inherited constructor tier.
-/
-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let mut retained := #[]
  for i in [:input.words.size] do
    if keepOuterFallback (input.hasViableInherited != 0) (input.words[i]! != 0) then
      retained := retained.push i.toUInt64
  return ⟨retained⟩

end ParserProofs.Runtime.InheritedConstructorFallback
