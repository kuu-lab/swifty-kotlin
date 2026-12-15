import ParserProofs.JavaCollectionsPlatform

namespace ParserProofs.Runtime.JavaCollectionsFlex

structure DecisionInput where
  nullability : UInt8
  captured : Bool

structure DecisionResult where
  shouldFlex : Bool

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  ⟨ParserProofs.JavaCollectionsPlatform.shouldFlex input.nullability input.captured⟩

end ParserProofs.Runtime.JavaCollectionsFlex
