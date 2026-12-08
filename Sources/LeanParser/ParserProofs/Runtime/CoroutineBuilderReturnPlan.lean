import ParserProofs.CoroutineBuilderReturnPlan

namespace ParserProofs.Runtime.CoroutineBuilderReturnPlan

open ParserProofs.CoroutineBuilderReturnPlan

structure Input where
  isAsync : UInt8
  isNullableTimeout : UInt8
  isLambdaLiteral : UInt8
  hasLambdaBodyType : UInt8
  hasFunctionValueReturnType : UInt8

structure Result where
  bodySource : UInt8
  returnAction : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let body := selectBody (input.isLambdaLiteral == 1) (input.hasLambdaBodyType == 1)
    (input.hasFunctionValueReturnType == 1)
  ⟨(match body with | .missing => 0 | .lambdaBody => 1 | .functionValue => 2),
    (match returnAction (input.isAsync == 1) (input.isNullableTimeout == 1) body with
      | .fallback => 0 | .body => 1 | .nullableBody => 2 | .deferred => 3)⟩

end ParserProofs.Runtime.CoroutineBuilderReturnPlan
