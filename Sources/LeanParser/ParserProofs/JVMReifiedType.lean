set_option warningAsError true

namespace ParserProofs.JVMReifiedType

inductive Shape where
  | concrete
  | plainParameter
  | reifiedParameter
  | arrayWithoutArgument
  | invariantArray
  | outArray
  | inArray
  | starArray

inductive Step where
  | reject
  | accept
  | useParameter
  | visitElement
  deriving DecidableEq

def decide : Shape → Step
  | .plainParameter | .arrayWithoutArgument => .reject
  | .concrete | .inArray | .starArray => .accept
  | .reifiedParameter => .useParameter
  | .invariantArray | .outArray => .visitElement

theorem visitsElementExactlyForCovariantOrInvariantArrays (shape : Shape) :
    decide shape = .visitElement ↔ shape = .invariantArray ∨ shape = .outArray := by
  cases shape <;> simp [decide]

theorem usesMarkerExactlyAtReifiedParameter (shape : Shape) :
    decide shape = .useParameter ↔ shape = .reifiedParameter := by
  cases shape <;> simp [decide]

theorem rejectsExactlyPlainParameterOrMissingArrayArgument (shape : Shape) :
    decide shape = .reject ↔ shape = .plainParameter ∨ shape = .arrayWithoutArgument := by
  cases shape <;> simp [decide]

end ParserProofs.JVMReifiedType
