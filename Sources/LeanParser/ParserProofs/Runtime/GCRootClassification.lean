import ParserProofs.GCRootFramePlan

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

-- @describe scalar
def run (input : Input) : Result :=
  ⟨match classify input with
    | some false => 0
    | some true => 1
    | none => 2⟩

end ParserProofs.Runtime.GCRootClassification
