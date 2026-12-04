set_option warningAsError true

namespace ParserProofs.FoldAccumulator

def classKind : UInt8 := 1
def nothingKind : UInt8 := 2

def shouldRetryWithExpected (kinds : Array UInt8) (expectedStart : Nat)
    (expectedHasTypeParameter : Bool) : Bool :=
  kinds[0]? == some classKind &&
    kinds.any (· == nothingKind) 1 expectedStart &&
    kinds[expectedStart]? == some classKind &&
    !(kinds.any (· == nothingKind) (expectedStart + 1)) &&
    !expectedHasTypeParameter

def acceptContextualInitial (hasError isSubtype : Bool) : Bool :=
  !hasError && isSubtype

theorem no_uninferred_initial_keeps_initial (kinds : Array UInt8) (expectedStart : Nat)
    (hasParameter : Bool) (h : kinds.any (· == nothingKind) 1 expectedStart = false) :
    shouldRetryWithExpected kinds expectedStart hasParameter = false := by
  simp [shouldRetryWithExpected, h]

theorem open_expected_keeps_initial (kinds : Array UInt8) (expectedStart : Nat) :
    shouldRetryWithExpected kinds expectedStart true = false := by
  simp [shouldRetryWithExpected]

theorem accepts_only_successful_compatible_inference (hasError isSubtype : Bool) :
    acceptContextualInitial hasError isSubtype = true ↔ hasError = false ∧ isSubtype = true := by
  cases hasError <;> cases isSubtype <;> decide

end ParserProofs.FoldAccumulator
