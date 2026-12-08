import ParserProofs.CallableReferenceBranchAdaptation

namespace ParserProofs.Runtime.CallableReferenceBranchAdaptation

open ParserProofs.CallableReferenceBranchAdaptation

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readWord (bytes : ByteArray) (position : Nat) : Option (UInt64 × Nat) :=
  if position + 8 <= bytes.size then
    let value : Nat :=
      (bytes.get! position).toNat +
      (bytes.get! (position + 1)).toNat * 256 +
      (bytes.get! (position + 2)).toNat * 65536 +
      (bytes.get! (position + 3)).toNat * 16777216 +
      (bytes.get! (position + 4)).toNat * 4294967296 +
      (bytes.get! (position + 5)).toNat * 1099511627776 +
      (bytes.get! (position + 6)).toNat * 281474976710656 +
      (bytes.get! (position + 7)).toNat * 72057594037927936
    some (UInt64.ofNat value, position + 8)
  else
    none

def flag (word : UInt64) : Option Bool :=
  if word == 0 then some false else if word == 1 then some true else none

def decodePathNode (tag expression : UInt64) : Option PathNode :=
  match tag.toNat with
  | 0 => some (.block expression.toNat)
  | 1 => some (.blockWithoutTrailing expression.toNat)
  | 2 => some (.functionReference expression.toNat)
  | 3 => some (.propertyReference expression.toNat)
  | 4 => some (.other expression.toNat)
  | _ => none

def decodePath (bytes : ByteArray) (position count : Nat) : Option (List PathNode × Nat) := Id.run do
  let mut cursor := position
  let mut reversed : List PathNode := []
  for _ in [0:count] do
    let some (tag, afterTag) := readWord bytes cursor | return none
    let some (expression, afterExpression) := readWord bytes afterTag | return none
    let some node := decodePathNode tag expression | return none
    reversed := node :: reversed
    cursor := afterExpression
  return some (reversed.reverse, cursor)

def decodeBranch (bytes : ByteArray) (position : Nat) : Option (BranchFacts × Nat) := do
  let (sameTypeWord, afterSameType) ← readWord bytes position
  let sameType ← flag sameTypeWord
  let (functionTypeWord, afterFunctionType) ← readWord bytes afterSameType
  let isFunctionType ← flag functionTypeWord
  let (subtypeWord, afterSubtype) ← readWord bytes afterFunctionType
  let isSubtype ← flag subtypeWord
  let (pathCountWord, afterPathCount) ← readWord bytes afterSubtype
  let (path, finish) ← decodePath bytes afterPathCount pathCountWord.toNat
  return (⟨sameType, isFunctionType, isSubtype, path⟩, finish)

def decodeBranches (bytes : ByteArray) (position count : Nat) : Option (List BranchFacts × Nat) := Id.run do
  let mut cursor := position
  let mut reversed : List BranchFacts := []
  for _ in [0:count] do
    let some (branch, afterBranch) := decodeBranch bytes cursor | return none
    reversed := branch :: reversed
    cursor := afterBranch
  return some (reversed.reverse, cursor)

def parseInput (bytes : ByteArray) : Option (Bool × Nat × Nat × List BranchFacts) := do
  let (resultIsFunctionWord, afterResultKind) ← readWord bytes 0
  let resultIsFunction ← flag resultIsFunctionWord
  let (expressionCountWord, afterExpressionCount) ← readWord bytes afterResultKind
  let (typeCountWord, afterTypeCount) ← readWord bytes afterExpressionCount
  let (branchCountWord, afterBranchCount) ← readWord bytes afterTypeCount
  let (branches, finish) ← decodeBranches bytes afterBranchCount branchCountWord.toNat
  if finish != bytes.size then none else
  return (resultIsFunction, expressionCountWord.toNat, typeCountWord.toNat, branches)

def encodePlans (selected : List Plan) : Array UInt64 := Id.run do
  let mut words := #[1, UInt64.ofNat selected.length]
  for plan in selected do
    words := words.push (UInt64.ofNat plan.branchIndex)
    words := words.push (UInt64.ofNat plan.reference)
    words := words.push (UInt64.ofNat plan.wrappers.length)
    for wrapper in plan.wrappers do
      words := words.push (UInt64.ofNat wrapper)
  return words

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes with
  | none => ⟨#[0]⟩
  | some (resultIsFunction, expressionCount, typeCount, branches) =>
    ⟨encodePlans (plans resultIsFunction expressionCount typeCount branches)⟩

end ParserProofs.Runtime.CallableReferenceBranchAdaptation
