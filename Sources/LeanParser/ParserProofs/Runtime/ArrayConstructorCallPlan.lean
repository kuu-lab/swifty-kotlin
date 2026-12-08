import ParserProofs.ArrayConstructorCallPlan

namespace ParserProofs.Runtime.ArrayConstructorCallPlan

open ParserProofs.ArrayConstructorCallPlan

structure WordInput where
  arity : Nat
  isBuiltin : Bool
  hasSpecialCallKind : Bool
  isFunction : Bool
  isSourceBacked : Bool
  isTopLevelKotlin : Bool
  hasReceiver : Bool
  parameterCount : Nat
  hasArrayName : Bool
  returnsArray : Bool
  firstLabel : UInt8
  firstIsLambdaLiteral : Bool
  secondLabel : UInt8
  secondIsLambdaLiteral : Bool

structure WordResult where
  selected : Bool
  sizeIndex : Nat
  hasInitializer : Bool
  initializerIndex : Nat
  deferInitializer : Bool

private def label : UInt8 → ArgumentLabel
  | 1 => .size
  | 2 => .init
  | _ => .positional

-- @describe word
def run (input : WordInput) : WordResult :=
  match plan {
    arity := input.arity
    isBuiltin := input.isBuiltin
    hasSpecialCallKind := input.hasSpecialCallKind
    isFunction := input.isFunction
    isSourceBacked := input.isSourceBacked
    isTopLevelKotlin := input.isTopLevelKotlin
    hasReceiver := input.hasReceiver
    parameterCount := input.parameterCount
    hasArrayName := input.hasArrayName
    returnsArray := input.returnsArray
    first := ⟨label input.firstLabel, input.firstIsLambdaLiteral⟩
    second := ⟨label input.secondLabel, input.secondIsLambdaLiteral⟩
  } with
  | none => ⟨false, 0, false, 0, false⟩
  | some result =>
    ⟨true, result.sizeIndex, result.initializerIndex.isSome,
      result.initializerIndex.getD 0, result.deferInitializer⟩

end ParserProofs.Runtime.ArrayConstructorCallPlan
