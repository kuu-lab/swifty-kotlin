import ParserProofs.CoroutineBuilderReturnPlan

namespace ParserProofs.Runtime.CoroutineBuilderReturnPlan

open ParserProofs.CoroutineBuilderReturnPlan

structure Input where
  isAsync : Bool
  isNullableTimeout : Bool
  isLambdaLiteral : Bool
  hasLambdaBodyType : Bool
  hasFunctionValueReturnType : Bool

structure Result where
  bodySource : BodySource
  returnAction : ReturnAction

-- @describe scalar
def run (input : Input) : Result :=
  let body := selectBody input.isLambdaLiteral input.hasLambdaBodyType
    input.hasFunctionValueReturnType
  ⟨body, returnAction input.isAsync input.isNullableTimeout body⟩

end ParserProofs.Runtime.CoroutineBuilderReturnPlan
