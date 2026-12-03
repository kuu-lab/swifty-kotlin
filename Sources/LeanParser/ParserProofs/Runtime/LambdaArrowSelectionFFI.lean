import ParserProofs.LambdaArrowSelection
import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace ParserProofs.Runtime.LambdaArrowSelectionFFI

open ParserProofs.LambdaArrowSelection
open TypeArguments.FFI

@[extern "kswiftk_lean_lambda_arrow_prefix_valid"]
opaque prefixValid (context endIndex : USize) : UInt8

@[export kswiftk_lean_lambda_arrow_selection]
def lambdaArrowSelectionFrom (context count : USize) : UInt64 :=
  let input := callbackInput context count
  let valid := fun endIndex => prefixValid context (USize.ofNat endIndex) != 0
  match lambdaArrowIndex input valid with
  | none => 0
  | some index => UInt64.ofNat (index + 1)

end ParserProofs.Runtime.LambdaArrowSelectionFFI
