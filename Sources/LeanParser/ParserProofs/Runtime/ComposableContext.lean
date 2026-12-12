/-
Array-backed composable-context input for the generated typed word binding.
Each lambda word carries the bit layout defined in ParserProofs.ComposableContext.
-/
import ParserProofs.ComposableContext

namespace ParserProofs.Runtime.ComposableContext

structure ScanInput where
  lambdaFacts : Array UInt64
  hasFunction : Bool
  isComposable : Bool
  isReadOnly : Bool
  isSuppressed : Bool

structure ScanResult where
  allowed : Bool
  isReadOnly : Bool

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let state := ParserProofs.ComposableContext.evaluate
    input.lambdaFacts input.hasFunction input.isComposable input.isReadOnly input.isSuppressed
  ⟨state.allowed, state.isReadOnly⟩

end ParserProofs.Runtime.ComposableContext
