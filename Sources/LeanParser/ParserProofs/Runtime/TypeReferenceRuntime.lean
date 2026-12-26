import ParserProofs.TypeReferencePlans

set_option warningAsError true

section

/- Original module: AnnotatedFunctionType. -/

namespace ParserProofs.Runtime.AnnotatedFunctionType

open ParserProofs.AnnotatedFunctionType

structure PlanInput where
  hasExtension : Bool
  contextKind : UInt8
  contextCount : UInt64
  classifierKind : UInt8
  arity : UInt64
  argumentCount : UInt64

structure PlanResult where
  outcome : UInt8
  contextEnd : UInt64 := 0
  receiverIndex : UInt64 := 0
  parameterStart : UInt64 := 0
  returnIndex : UInt64 := 0
  isContextDiagnostic : Bool := false

-- @describe word ParserProofs.Runtime.AnnotatedFunctionType.run
def run (input : PlanInput) : PlanResult :=
  let context : ContextArgument :=
    match input.contextKind with
    | 0 => .absent
    | 1 => .missing
    | 2 => .invalid
    | _ => .count input.contextCount.toNat
  let classifier : Classifier :=
    match input.classifierKind with
    | 0 => .other
    | 1 => .functionType
    | 2 => .negativeArity
    | _ => .functionN input.arity.toNat
  match decide input.hasExtension context classifier input.argumentCount.toNat with
  | .unchanged => { outcome := 0 }
  | .normalize layout => ⟨1, layout.contextEnd.toUInt64,
      (layout.receiverIndex.map Nat.toUInt64).getD (~~~(0 : UInt64)),
      layout.parameterStart.toUInt64, layout.returnIndex.toUInt64, false⟩
  | .missingContextCount => { outcome := 2, isContextDiagnostic := true }
  | .invalidContextCount => { outcome := 3, isContextDiagnostic := true }
  | .requiresFunctionN hasContext => { outcome := 4, isContextDiagnostic := hasContext }
  | .contextCountExceedsArity => { outcome := 5, isContextDiagnostic := true }
  | .wrongArgumentCount hasContext => { outcome := 6, isContextDiagnostic := hasContext }
  | .missingReceiver => { outcome := 7 }
  | .extensionOnFunctionZero => { outcome := 8 }

end ParserProofs.Runtime.AnnotatedFunctionType

end

section

/- Original module: NamedTypeScan. -/

/-
Record-shaped named type scan for the generated word binding.
Input is the flattened (class, width) token pairs; an odd word count is
invalid and yields success = 0 with zeroed fields.
-/

namespace ParserProofs.Runtime.NamedTypeScan

open ParserProofs

structure Input where
  pairs : Array UInt64

structure Result where
  success : UInt8
  consumed : UInt64
  nullable : UInt8
  segments : UInt64

private def pairAt (pairs : Array UInt64) (index : Nat) : Nat × Nat :=
  let c := (pairs[2 * index]?).getD 0
  let w := (pairs[2 * index + 1]?).getD 0
  (c.toNat, w.toNat)

-- @describe word ParserProofs.Runtime.NamedTypeScan.run
def run (input : Input) : Result :=
  if input.pairs.size % 2 != 0 then ⟨0, 0, 0, 0⟩ else
  let count := input.pairs.size / 2
  let tokens := (List.range count).map fun i => pairAt input.pairs i
  let outcome := ntScan tokens
  ⟨(if outcome.success then 1 else 0),
   UInt64.ofNat outcome.consumed,
   (if outcome.nullable then 1 else 0),
   UInt64.ofNat outcome.segments⟩

end ParserProofs.Runtime.NamedTypeScan

end

section

/- Original module: NullableTypeRef. -/

namespace ParserProofs.Runtime.NullableTypeRef

open ParserProofs.NullableTypeRef

structure ScanInput where
  leafKind : UInt8
  annotationDepth : UInt8
  grouped : Bool
  nullable : Bool
  isSuspend : Bool
  hasContextReceivers : Bool
  innerNullable : Bool
  innerSuspend : Bool

structure ScanResult where
  action : UInt8
  nullable : Bool
  isSuspend : Bool
  annotations : Array UInt64

private def actionCode : LeafAction → UInt8
  | .reject => 0
  | .reuseRoot => 1
  | .reuseLeaf => 2
  | .replaceLeaf => 3

-- @describe word ParserProofs.Runtime.NullableTypeRef.run
def run (input : ScanInput) : ScanResult :=
  let kind : LeafKind := match input.leafKind with
    | 0 => .missing
    | 1 => .nullableType
    | _ => .intersection
  let modifiers : Modifiers :=
    ⟨input.grouped, input.nullable, input.isSuspend, input.hasContextReceivers⟩
  let depth := input.annotationDepth.toNat
  let action := leafAction modifiers kind depth input.innerNullable
  ⟨actionCode action, input.nullable || input.innerNullable, input.isSuspend || input.innerSuspend,
    (annotationOrder action depth).toArray.map UInt64.ofNat⟩

end ParserProofs.Runtime.NullableTypeRef

end
