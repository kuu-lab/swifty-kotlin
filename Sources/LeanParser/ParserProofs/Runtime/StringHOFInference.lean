import ParserProofs.HOFMemberInferencePlans

namespace ParserProofs.Runtime.StringHOFInference

open ParserProofs.StringHOFInference

structure ScanInput where
  name : ByteArray
  argumentCount : UInt64
  isString : Bool
  isStringLike : Bool
  typeArgumentCount : UInt64
  hasExplicitType : Bool
  hasExpectedType : Bool

structure ScanResult where
  kind : UInt8
  parameters : UInt8
  lambdaResult : UInt8
  result : UInt8
  element : UInt8
  refineLambdaArgument : Bool
  replaceUnconstrainedResult : Bool
  invalidTransformTypeArguments : Bool

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match String.fromUTF8? input.name >>= (fun name =>
      plan name input.argumentCount.toNat input.isString input.isStringLike
        input.typeArgumentCount.toNat input.hasExplicitType input.hasExpectedType) with
  | none => ⟨0, 0, 0, 0, 0, false, false, false⟩
  | some call =>
    let kind := match call.kind with
      | .overload => 1 | .zipWithNext => 2 | .windowed => 3
    let parameters := match call.parameters with
      | .char => 0 | .indexedChar => 1 | .charPair => 2 | .charSequence => 3
    let lambdaResult := match call.lambdaResult with
      | .boolean => 0 | .nullableAny => 1 | .any => 2 | .explicit => 3
    let result := match call.result with
      | .int => 0 | .string => 1 | .list => 2 | .sequence => 3
    let element := match call.element with
      | .none => 0 | .body => 1 | .nonNullBody => 2 | .explicit => 3
    ⟨kind, parameters, lambdaResult, result, element, call.refineLambdaArgument,
      call.replaceUnconstrainedResult, call.invalidTransformTypeArguments⟩

end ParserProofs.Runtime.StringHOFInference
