import ParserProofs.Callable

set_option warningAsError true

section

/- Original module: CallableReferenceInferenceContext. -/

namespace ParserProofs.Runtime.CallableReferenceInferenceContext

open ParserProofs.CallableReferenceInferenceContext

structure Input where
  words : Array UInt64
  nodeWordCount : UInt64
  childCount : UInt64

structure Result where
  valid : Bool
  contains : Bool
  postponed : UInt64

-- @describe word ParserProofs.Runtime.CallableReferenceInferenceContext.run
def run (input : Input) : Result :=
  let absent := (0 : UInt64) - 1
  let nodeEnd := input.nodeWordCount.toNat
  let childEnd := nodeEnd + input.childCount.toNat
  if childEnd > input.words.size then ⟨false, false, absent⟩ else
  let nodes := input.words.extract 0 nodeEnd
  let children := input.words.extract nodeEnd childEnd
  let parameters := Std.HashSet.ofArray (input.words.extract childEnd input.words.size)
  match summarize nodes children parameters with
  | some summary => ⟨true, summary.contains, summary.postponed.getD absent⟩
  | none => ⟨false, false, absent⟩

end ParserProofs.Runtime.CallableReferenceInferenceContext

end

section

/- Original module: CallableReferenceToReflection. -/

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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

-- @describe word ParserProofs.Runtime.CallableReferenceBranchAdaptation.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes with
  | none => ⟨#[0]⟩
  | some (resultIsFunction, expressionCount, typeCount, branches) =>
    ⟨encodePlans (plans resultIsFunction expressionCount typeCount branches)⟩

end ParserProofs.Runtime.CallableReferenceBranchAdaptation
end

section
namespace ParserProofs.Runtime.CallableReflectionParameters

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private def decodeBool (word : UInt64) : Bool := word != 0

private def boolFlags (values : Array UInt64) (start count : Nat) : Array Bool :=
  (List.range count).toArray.map fun index => decodeBool (inputAt values (start + index))

private def encodeNameSource : ParserProofs.CallableReflectionParameterPlan.NameSource → UInt64
  | .none => 0
  | .context => 1
  | .value => 2
  | .setter => 3

private def encodeOptionalNat : Option Nat → UInt64
  | none => 0
  | some index => UInt64.ofNat (index + 1)

-- @describe word ParserProofs.Runtime.CallableReflectionParameters.run
def run (input : Input) : Result := Id.run do
  let values := input.values
  if values.size < 11 then return ⟨0, #[]⟩
  let parameterCount := (inputAt values 0).toNat
  let receiverCount := (inputAt values 1).toNat
  let contextParameterCount := (inputAt values 2).toNat
  let contextParameterSymbolCount := (inputAt values 3).toNat
  let valueParameterSymbolCount := (inputAt values 4).toNat
  let optionalCount := (inputAt values 10).toNat
  let varargCountIndex := 11 + optionalCount
  if varargCountIndex >= values.size then return ⟨0, #[]⟩
  let varargCount := (inputAt values varargCountIndex).toNat
  if values.size != varargCountIndex + 1 + varargCount then return ⟨0, #[]⟩
  let flagsAreBoolean :=
    ((List.range optionalCount).all fun index => inputAt values (11 + index) ≤ 1) &&
    ((List.range varargCount).all fun index => inputAt values (varargCountIndex + 1 + index) ≤ 1)
  let headerBooleansAreValid := (List.range 5).all fun index => inputAt values (5 + index) ≤ 1
  if !flagsAreBoolean || !headerBooleansAreValid then return ⟨0, #[]⟩
  let planInput : ParserProofs.CallableReflectionParameterPlan.Input := {
    parameterCount,
    receiverCount,
    contextParameterCount,
    contextParameterSymbolCount,
    valueParameterSymbolCount,
    optionalFlags := boolFlags values 11 optionalCount,
    varargFlags := boolFlags values (varargCountIndex + 1) varargCount,
    isSetter := decodeBool (inputAt values 5),
    hasReceiverTargetInfo := decodeBool (inputAt values 6),
    receiverMatchesContext := decodeBool (inputAt values 7),
    isExtensionPropertyReceiver := decodeBool (inputAt values 8),
    receiverOwnerIsClassLike := decodeBool (inputAt values 9)
  }
  let rows := (ParserProofs.CallableReflectionParameterPlan.plan planInput).flatMap fun parameter =>
    #[encodeNameSource parameter.nameSource,
      encodeOptionalNat (match parameter.nameSource with
        | .context | .value => some parameter.nameIndex
        | .none | .setter => none),
      encodeOptionalNat parameter.valueParameterIndex,
      if parameter.isOptional then 1 else 0,
      if parameter.isVararg then 1 else 0,
      UInt64.ofNat parameter.kind]
  return ⟨1, rows⟩

end ParserProofs.Runtime.CallableReflectionParameters
end

end
