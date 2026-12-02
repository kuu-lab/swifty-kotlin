import ParserProofs.LambdaParameterRanges
import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace TypeArguments.FFI

@[export kswiftk_lean_lambda_parameter_ranges]
def lambdaParameterRangesFrom (context count : USize) (preserveEmpty : UInt8) : IO UInt64 := do
  let input := callbackInput context count
  let ranges := lambdaParameterRanges input (preserveEmpty != 0)
  for (start, finish) in ranges do
    emitLambdaParameterRange context start.toUSize finish.toUSize
  return ranges.length.toUInt64

end TypeArguments.FFI
