import ParserProofs.LambdaCaptureEligibility

namespace ParserProofs.Runtime.LambdaCaptureEligibility

open ParserProofs.LambdaCaptureEligibility

structure DecisionInput where
  phase : UInt8
  lookupResult : UInt8
  candidate : UInt32
  ownReceiver : UInt32
  firstParameter : UInt32
  lastParameter : UInt32
  hasLocalValue : UInt8
  hasDelegateStorage : UInt8
  hasOuterReceiver : UInt8
  hasActiveReceiver : UInt8

structure DecisionResult where
  tag : UInt8

private def encode : Decision → UInt8
  | .reject => 0
  | .capture => 1
  | .sameOwnerReceiver => 2
  | .enclosingInnerInstance => 3
  | .semanticSymbol => 4
  | .reifiedToken => 5
  | .contractInitialization => 6

private def decodeSymbolKind : UInt8 → SymbolKind
  | 1 => .ordinary
  | 2 => .reifiedTypeParameter
  | _ => .missing

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  match input.phase with
  | 0 => ⟨encode (fromScope {
    candidate := input.candidate
    ownReceiver := input.ownReceiver
    firstParameter := input.firstParameter
    lastParameter := input.lastParameter
    hasLocalValue := input.hasLocalValue != 0
    hasDelegateStorage := input.hasDelegateStorage != 0
    hasOuterReceiver := input.hasOuterReceiver != 0
    hasActiveReceiver := input.hasActiveReceiver != 0
  })⟩
  | 2 => ⟨encode (fromSameOwnerReceiver (input.lookupResult != 0))⟩
  | 3 => ⟨encode (fromEnclosingInnerInstance (input.lookupResult != 0))⟩
  | 4 => ⟨encode (fromSemanticSymbol (decodeSymbolKind input.lookupResult))⟩
  | _ => ⟨255⟩

end ParserProofs.Runtime.LambdaCaptureEligibility
