namespace ParserProofs.ArrayConstructorCallPlan

inductive ArgumentLabel where
  | positional
  | size
  | init
  deriving DecidableEq

structure Argument where
  label : ArgumentLabel := .positional
  isLambdaLiteral : Bool := false

structure Input where
  arity : Nat
  isBuiltin : Bool := false
  hasSpecialCallKind : Bool := false
  isFunction : Bool := false
  isSourceBacked : Bool := false
  isTopLevelKotlin : Bool := false
  hasReceiver : Bool := false
  parameterCount : Nat := 0
  hasArrayName : Bool := false
  returnsArray : Bool := false
  first : Argument := {}
  second : Argument := {}

structure Plan where
  sizeIndex : Nat
  initializerIndex : Option Nat
  deferInitializer : Bool
  deriving DecidableEq

def isSourceBackedInitializer (input : Input) : Bool :=
  input.arity == 2 && !input.hasSpecialCallKind && input.isFunction &&
    input.isSourceBacked && input.isTopLevelKotlin && !input.hasReceiver &&
    input.parameterCount == input.arity && input.hasArrayName && input.returnsArray

def plan (input : Input) : Option Plan :=
  if input.isBuiltin || isSourceBackedInitializer input then
    match input.arity with
    | 1 => some ⟨0, none, false⟩
    | 2 =>
      let sizeIndex := if input.first.label == .size then 0 else
        if input.second.label == .size then 1 else 0
      let initializerIndex := if input.first.label == .init then 0 else 1
      if sizeIndex == initializerIndex then
        none
      else
        let initializer := if initializerIndex == 0 then input.first else input.second
        some ⟨sizeIndex, some initializerIndex, initializer.isLambdaLiteral⟩
    | _ => none
  else
    none

end ParserProofs.ArrayConstructorCallPlan
