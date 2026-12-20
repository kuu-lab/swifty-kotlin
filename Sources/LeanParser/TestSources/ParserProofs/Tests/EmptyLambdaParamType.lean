import ParserProofs.Runtime.TypeSAMSubtypeRuntime

set_option warningAsError true

namespace TypeArguments.FFI

def emptyLambdaParamTypeInput (kinds : List Kind) : Input :=
  { count := kinds.length
    read := fun index => { kind := kinds[index]?.getD .eof } }

theorem emptyLambdaParamTypeScanSkipsNestedArrowThenFindsFirstTopLevelArrow :
    findEmptyLambdaParamTypeArrow
      (emptyLambdaParamTypeInput
        [.identifier, .openParen, .identifier, .colon, .arrow, .identifier, .closeParen,
          .colon, .arrow, .identifier, .colon, .arrow])
      0 {} false 13 = some 8 := by
  rfl

theorem emptyLambdaParamTypeScanFindsFirstTopLevelArrow :
    findEmptyLambdaParamTypeArrow
      (emptyLambdaParamTypeInput
        [.identifier, .colon, .arrow, .identifier, .colon, .arrow])
      0 {} false 7 = some 2 := by
  rfl

theorem emptyLambdaParamTypeScanRejectsNonAdjacentArrow :
    findEmptyLambdaParamTypeArrow
      (emptyLambdaParamTypeInput [.identifier, .colon, .identifier, .arrow])
      0 {} false 5 = none := by
  rfl

end TypeArguments.FFI
