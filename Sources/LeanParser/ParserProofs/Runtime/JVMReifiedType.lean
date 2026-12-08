import ParserProofs.JVMReifiedType

namespace ParserProofs.Runtime.JVMReifiedType

open ParserProofs.JVMReifiedType

structure DecisionInput where
  shape : UInt8

structure DecisionResult where
  step : UInt8

private def decodeShape : UInt8 → Option Shape
  | 0 => some .concrete
  | 1 => some .plainParameter
  | 2 => some .reifiedParameter
  | 3 => some .arrayWithoutArgument
  | 4 => some .invariantArray
  | 5 => some .outArray
  | 6 => some .inArray
  | 7 => some .starArray
  | _ => none

private def stepCode : Step → UInt8
  | .reject => 0
  | .accept => 1
  | .useParameter => 2
  | .visitElement => 3

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  ⟨((decodeShape input.shape).map (stepCode ∘ decide)).getD 255⟩

end ParserProofs.Runtime.JVMReifiedType
