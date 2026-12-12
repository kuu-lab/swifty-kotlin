import ParserProofs.AnnotatedFunctionType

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

-- @describe word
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
