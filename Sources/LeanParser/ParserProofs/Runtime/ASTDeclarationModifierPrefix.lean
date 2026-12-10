import ParserProofs.ASTDeclarationModifierPrefix

namespace ParserProofs.Runtime.ASTDeclarationModifierPrefix

open ParserProofs.ASTDeclarationModifierPrefix

structure Input where
  words : Array UInt64
  target : UInt64

structure Result where
  stopIndex : UInt64
  targetIndexPlusOne : UInt64
  modifierCount : UInt64
  repeatedCount : UInt64
  indices : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let tokens := input.words.toList.map fun word => decodeToken word.toNat
  let result := scan tokens input.target.toNat
  let indices := result.modifierIndices ++ result.repeatedIndices
  ⟨UInt64.ofNat result.stopIndex,
   UInt64.ofNat ((result.targetIndex.map (· + 1)).getD 0),
   UInt64.ofNat result.modifierIndices.length,
   UInt64.ofNat result.repeatedIndices.length,
   (indices.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.ASTDeclarationModifierPrefix
