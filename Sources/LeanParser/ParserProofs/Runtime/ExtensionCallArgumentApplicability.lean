/- Typed word-ABI bridge for one extension-call argument applicability step. -/
import ParserProofs.ExtensionCallApplicability

namespace ParserProofs.Runtime.ExtensionCallArgumentApplicability

open ParserProofs.ExtensionCallApplicability

structure Input where
  stage : UInt8
  shape : UInt8
  mappingFound : Bool
  rawTypeFound : Bool
  lambdaParametersEmpty : Bool
  lambdaParameterCount : UInt64
  expectedIsFunctionType : Bool
  expectedFunctionParamCount : UInt64
  expectedSAMFunctionFound : Bool
  expectedSAMFunctionParamCount : UInt64
  expectedIsAny : Bool
  expectedIsError : Bool
  expectedContainsAnyTypeParam : Bool
  hasActualType : Bool
  actualIsError : Bool
  actualIsAny : Bool
  actualContainsAnyTypeParam : Bool
  parameterContainsAnyTypeParam : Bool
  isSpread : Bool
  subtypeMatch : Bool
  conversionAvailable : Bool
  integerLiteralFits : Bool
  actualIsFunctionType : Bool
  parameterSAMFunctionFound : Bool

structure Result where
  action : UInt8

def decodeShape : UInt8 → ArgumentShape
  | 1 => .lambda
  | 2 => .callableRef
  | _ => .normal

def decodeStage : UInt8 → OracleStage
  | 1 => .expectedSAM
  | 2 => .subtype
  | 3 => .conversion
  | 4 => .integerLiteral
  | 5 => .parameterSAM
  | _ => .initial

def encodeAction : ArgumentAction → UInt8
  | .accept => 0
  | .reject => 1
  | .needExpectedSAM => 2
  | .needSubtype => 3
  | .needConversion => 4
  | .needIntegerLiteral => 5
  | .needParameterSAM => 6

-- @describe word
def run (input : Input) : Result :=
  let facts : ArgumentFacts := {
    shape := decodeShape input.shape
    mappingFound := input.mappingFound
    rawTypeFound := input.rawTypeFound
    lambdaParametersEmpty := input.lambdaParametersEmpty
    lambdaParameterCount := input.lambdaParameterCount.toNat
    expectedIsFunctionType := input.expectedIsFunctionType
    expectedFunctionParamCount := input.expectedFunctionParamCount.toNat
    expectedSAMFunctionFound := input.expectedSAMFunctionFound
    expectedSAMFunctionParamCount := input.expectedSAMFunctionParamCount.toNat
    expectedIsAny := input.expectedIsAny
    expectedIsError := input.expectedIsError
    expectedContainsAnyTypeParam := input.expectedContainsAnyTypeParam
    hasActualType := input.hasActualType
    actualIsError := input.actualIsError
    actualIsAny := input.actualIsAny
    actualContainsAnyTypeParam := input.actualContainsAnyTypeParam
    parameterContainsAnyTypeParam := input.parameterContainsAnyTypeParam
    isSpread := input.isSpread
    subtypeMatch := input.subtypeMatch
    conversionAvailable := input.conversionAvailable
    integerLiteralFits := input.integerLiteralFits
    actualIsFunctionType := input.actualIsFunctionType
    parameterSAMFunctionFound := input.parameterSAMFunctionFound
  }
  ⟨encodeAction (argumentActionAtStage (decodeStage input.stage) facts)⟩

end ParserProofs.Runtime.ExtensionCallArgumentApplicability
