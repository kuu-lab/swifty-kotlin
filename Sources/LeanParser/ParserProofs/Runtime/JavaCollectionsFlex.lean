import ParserProofs.JavaCollectionsPlatform

namespace ParserProofs.Runtime.JavaCollectionsFlex

structure DecisionInput where
  nullability : UInt8
  captured : UInt8

structure DecisionResult where
  shouldFlex : UInt8

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  if ParserProofs.JavaCollectionsPlatform.shouldFlex input.nullability (input.captured == 1)
  then ⟨1⟩ else ⟨0⟩

end ParserProofs.Runtime.JavaCollectionsFlex
