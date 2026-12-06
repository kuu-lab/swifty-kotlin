import ParserProofs.JVMInlineArgumentPlan

namespace ParserProofs.Runtime.JVMInlineArgumentPlan

structure Input where
  values : Array UInt64

structure Result where
  words : Array UInt64

private def natAt (values : Array UInt64) (index : Nat) : Nat :=
  (values.getD index 0).toNat

private def bit (value bitIndex : Nat) : Bool :=
  (value / (2 ^ bitIndex)) % 2 == 1

private def parameterAt (values : Array UInt64) (index : Nat) : ParserProofs.JVMInlineArgumentPlan.ParameterFacts :=
  let flags := natAt values (2 + index)
  {
    isNoinline := bit flags 0
    isCrossinline := bit flags 1
    typeIsTypeParam := bit flags 2
    hasDefault := bit flags 3
    defaultIsLambdaLiteral := bit flags 4
  }

private def expressionKind (value : Nat) : ParserProofs.JVMInlineArgumentPlan.ExpressionKind :=
  match value with
  | 1 => .lambdaLiteral
  | 2 => .nameRef
  | _ => .other

private def argumentAt (values : Array UInt64) (parameterCount index : Nat) : ParserProofs.JVMInlineArgumentPlan.ArgumentFacts :=
  let base := 2 + parameterCount + index * 5
  {
    mappedParameter := if natAt values base == 0 then none else some (natAt values (base + 1))
    expressionKind := expressionKind (natAt values (base + 2))
    isShadowed := natAt values (base + 3) != 0
    hasForwardBinding := natAt values (base + 4) != 0
  }

private def explicitActionCode : ParserProofs.JVMInlineArgumentPlan.ExplicitAction → UInt64
  | .inlineLiteral => 1
  | .forwardedInlineLambda => 2
  | .ordinaryValue => 3

private def defaultActionCode : ParserProofs.JVMInlineArgumentPlan.DefaultAction → UInt64
  | .inlineLiteral => 1
  | .ordinaryValue => 2

private def errorCode : ParserProofs.JVMInlineArgumentPlan.PlanError → UInt64
  | .invalidArgumentMapping => 1
  | .duplicateArgumentMapping => 2
  | .missingDefaultExpression => 3

private def encodeExplicit (steps : List ParserProofs.JVMInlineArgumentPlan.ExplicitStep) : List UInt64 :=
  steps.foldl (fun words step =>
    words ++ [explicitActionCode step.action, UInt64.ofNat step.sourceIndex, UInt64.ofNat step.parameterIndex]) []

private def encodeDefaults (steps : List ParserProofs.JVMInlineArgumentPlan.DefaultStep) : List UInt64 :=
  steps.foldl (fun words step =>
    words ++ [defaultActionCode step.action, UInt64.ofNat step.parameterIndex]) []

private def encodeResult (result : ParserProofs.JVMInlineArgumentPlan.PlanResult) : Array UInt64 :=
  match result with
  | .invalid error => #[0, errorCode error, 0, 0]
  | .valid plan =>
    ([1, 0, UInt64.ofNat plan.explicit.length, UInt64.ofNat plan.defaults.length] ++
      encodeExplicit plan.explicit ++ encodeDefaults plan.defaults).toArray

def run (input : Input) : Result :=
  let values := input.values
  if values.size < 2 then
    ⟨#[0, 0, 0, 0]⟩
  else
    let parameterCount := natAt values 0
    let argumentCount := natAt values 1
    if values.size != 2 + parameterCount + argumentCount * 5 then
      ⟨#[0, 0, 0, 0]⟩
    else
      let parameters := (List.range parameterCount).map (parameterAt values)
      let arguments := (List.range argumentCount).map (argumentAt values parameterCount)
      ⟨encodeResult (ParserProofs.JVMInlineArgumentPlan.planInlineArguments parameters arguments)⟩

end ParserProofs.Runtime.JVMInlineArgumentPlan
