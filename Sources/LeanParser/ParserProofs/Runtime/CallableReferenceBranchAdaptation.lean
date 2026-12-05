import ParserProofs.CallableReferenceBranchAdaptation

namespace ParserProofs.Runtime.CallableReferenceBranchAdaptation

open ParserProofs.CallableReferenceBranchAdaptation

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readWord (bytes : List UInt8) (position : Nat) : Option (UInt64 × Nat) :=
  if position + 8 > bytes.length then
    none
  else
    let value := ((bytes.drop position).take 8).zipIdx.foldl
      (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0
    some (UInt64.ofNat value, position + 8)

def readWords (bytes : List UInt8) (position : Nat) : Nat → Option (List UInt64 × Nat)
  | 0 => some ([], position)
  | count + 1 => do
    if count + 1 > (bytes.length - position) / 8 then none else
    let (word, next) ← readWord bytes position
    let (rest, finish) ← readWords bytes next count
    return (word :: rest, finish)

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

def decodePath (bytes : List UInt8) (position : Nat) : Nat → Option (List PathNode × Nat)
  | 0 => some ([], position)
  | count + 1 => do
    if (count + 1) * 16 > bytes.length - position then none else
    let (tag, afterTag) ← readWord bytes position
    let (expression, afterExpression) ← readWord bytes afterTag
    let node ← decodePathNode tag expression
    let (rest, finish) ← decodePath bytes afterExpression count
    return (node :: rest, finish)

def decodeBranch (bytes : List UInt8) (position : Nat) : Option (BranchFacts × Nat) := do
  let (sameTypeWord, afterSameType) ← readWord bytes position
  let sameType ← flag sameTypeWord
  let (functionTypeWord, afterFunctionType) ← readWord bytes afterSameType
  let isFunctionType ← flag functionTypeWord
  let (subtypeWord, afterSubtype) ← readWord bytes afterFunctionType
  let isSubtype ← flag subtypeWord
  let (pathCountWord, afterPathCount) ← readWord bytes afterSubtype
  let (path, finish) ← decodePath bytes afterPathCount pathCountWord.toNat
  return (⟨sameType, isFunctionType, isSubtype, path⟩, finish)

def decodeBranches (bytes : List UInt8) (position : Nat) : Nat → Option (List BranchFacts × Nat)
  | 0 => some ([], position)
  | count + 1 => do
    if (count + 1) * 32 > bytes.length - position then none else
    let (branch, afterBranch) ← decodeBranch bytes position
    let (rest, finish) ← decodeBranches bytes afterBranch count
    return (branch :: rest, finish)

def parseInput (bytes : List UInt8) : Option (Bool × Nat × Nat × List BranchFacts) := do
  let (resultIsFunctionWord, afterResultKind) ← readWord bytes 0
  let resultIsFunction ← flag resultIsFunctionWord
  let (expressionCountWord, afterExpressionCount) ← readWord bytes afterResultKind
  let (typeCountWord, afterTypeCount) ← readWord bytes afterExpressionCount
  let (branchCountWord, afterBranchCount) ← readWord bytes afterTypeCount
  let (branches, finish) ← decodeBranches bytes afterBranchCount branchCountWord.toNat
  if finish != bytes.length then none else
  return (resultIsFunction, expressionCountWord.toNat, typeCountWord.toNat, branches)

def encodePlan (plan : Plan) : Array UInt64 :=
  #[
    UInt64.ofNat plan.branchIndex,
    UInt64.ofNat plan.reference,
    UInt64.ofNat plan.wrappers.length
  ] ++ plan.wrappers.toArray.map UInt64.ofNat

def encodePlans (selected : List Plan) : Array UInt64 :=
  selected.foldl (fun words plan => words ++ encodePlan plan)
    #[1, UInt64.ofNat selected.length]

def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[0]⟩
  | some (resultIsFunction, expressionCount, typeCount, branches) =>
    ⟨encodePlans (plans resultIsFunction expressionCount typeCount branches)⟩

end ParserProofs.Runtime.CallableReferenceBranchAdaptation
