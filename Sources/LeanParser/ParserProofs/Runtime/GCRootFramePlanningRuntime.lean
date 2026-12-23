import ParserProofs.CoroutineGC

set_option warningAsError true

namespace ParserProofs.Runtime.GCRootClassification

open ParserProofs.GCRootFramePlan

structure Input where
  source : UInt8
  kind : UInt8
  nullability : UInt8
  isThreadLocal : UInt8

structure Result where
  decision : UInt8

def decodeNullability : UInt8 → Option PrimitiveNullability
  | 0 => some .nonNull
  | 1 => some .nullable
  | 2 => some .platformType
  | _ => none

def decodeType (kind nullability : UInt8) : Option RootType :=
  match kind with
  | 0 => some .unknown
  | 1 => some .error
  | 2 => some .unit
  | 3 => some .nullableUnit
  | 4 => some .platformUnit
  | 5 => some .nothing
  | 6 => some .any
  | 7 => some .stringStruct
  | 8 => (decodeNullability nullability).map .primitive
  | 9 => some .classType
  | 10 => some .typeParam
  | 11 => some .functionType
  | 12 => some .intersection
  | 13 => some .kClassType
  | _ => none

def decodeSymbol : UInt8 → Option SymbolKind
  | 0 => some .unknown
  | 1 => some .object
  | 2 => some .property
  | 3 => some .field
  | 4 => some .backingField
  | 5 => some .other
  | _ => none

def classify (input : Input) : Option Bool :=
  match input.source with
  | 0 => (decodeType input.kind input.nullability).map isReferenceType
  | 1 => (decodeType input.kind input.nullability).map (isDeclaredGlobalRoot (input.isThreadLocal != 0))
  | 2 => (decodeSymbol input.kind).map (isUndeclaredGlobalRoot (input.isThreadLocal != 0))
  | _ => none

-- @describe scalar ParserProofs.Runtime.GCRootClassification.run
def run (input : Input) : Result :=
  ⟨match classify input with
    | some false => 0
    | some true => 1
    | none => 2⟩

end ParserProofs.Runtime.GCRootClassification

namespace ParserProofs.Runtime.GCRootFramePlanScan

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

private def invalid : Result := ⟨0, #[]⟩

private def scanInstructions (values : Array UInt64) (instructionCount cursor : Nat) :
    Option (ParserProofs.GCRootFramePlan.ExpressionSet × Nat) := Id.run do
  let mut expressions := ParserProofs.GCRootFramePlan.emptyExpressionSet
  let mut cursor := cursor
  for _ in [0:instructionCount] do
    if cursor >= values.size then return none
    let header := inputAt values cursor
    let kind := (header >>> 32).toUInt32
    let fieldCount := (header &&& 0xffffffff).toNat
    cursor := cursor + 1
    if fieldCount > values.size - cursor ||
        !ParserProofs.GCRootFramePlan.acceptsInstruction kind fieldCount then
      return none
    for _ in [0:fieldCount] do
      expressions := ParserProofs.GCRootFramePlan.addEligibleExpression expressions (inputAt values cursor)
      cursor := cursor + 1
  return some (expressions, cursor)

-- @describe word ParserProofs.Runtime.GCRootFramePlanScan.run
def run (input : Input) : Result := Id.run do
  let values := input.values
  if values.size < 2 then return invalid
  let parameterCount := (inputAt values 0).toNat
  if parameterCount > values.size - 2 then return invalid
  let instructionCountOffset := parameterCount + 1
  let instructionCount := (inputAt values instructionCountOffset).toNat
  let instructionOffset := instructionCountOffset + 1
  if instructionCount > values.size - instructionOffset then return invalid
  for ordinal in [0:parameterCount] do
    if inputAt values (ordinal + 1) > 4294967295 then return invalid
  match scanInstructions values instructionCount instructionOffset with
  | none => return invalid
  | some (collected, cursor) =>
    if cursor != values.size then return invalid
    let expressionIDs := ParserProofs.GCRootFramePlan.sortedExpressions collected
    let mut output := #[UInt64.ofNat expressionIDs.size]
    for expressionID in expressionIDs do
      output := output.push expressionID.toUInt64
    for ordinal in [0:parameterCount] do
      output := output.push (UInt64.ofNat (ParserProofs.GCRootFramePlan.parameterSlot ordinal))
    for ordinal in [0:expressionIDs.size] do
      output := output.push (UInt64.ofNat
        (ParserProofs.GCRootFramePlan.expressionSlot parameterCount ordinal))
    return ⟨1, output⟩

end ParserProofs.Runtime.GCRootFramePlanScan
