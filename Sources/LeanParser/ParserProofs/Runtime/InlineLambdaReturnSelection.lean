import ParserProofs.InlineLambdaReturnSelection

namespace ParserProofs.Runtime.InlineLambdaReturnSelection

structure SelectionInput where
  symbols : Array UInt64
  hasInvokedSymbol : Bool
  invokedSymbol : UInt64

structure SelectionResult where
  indexPlusOne : UInt64

-- @describe word
def run (input : SelectionInput) : SelectionResult :=
  let invoked := if input.hasInvokedSymbol then some input.invokedSymbol else none
  match ParserProofs.InlineLambdaReturnSelection.select input.symbols invoked with
  | some index => ⟨UInt64.ofNat (index + 1)⟩
  | none => ⟨0⟩

end ParserProofs.Runtime.InlineLambdaReturnSelection
