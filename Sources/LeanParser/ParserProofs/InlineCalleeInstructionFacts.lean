import Std.Data.HashMap

set_option warningAsError true

namespace ParserProofs.InlineCalleeInstructionFacts

inductive Event where
  | mergeWrite (expr : UInt64)
  | returnUnit
  | returnValue
  | returnIfEqual
  | nonLocalReturn (targetKind targetSymbol : UInt64)
  deriving Repr, DecidableEq

structure ScanState where
  mergeWriteCounts : Std.HashMap UInt64 Nat := {}
  inlineReturnCount : Nat := 0
  hasValueReturn : Bool := false
  hasReturnIfEqual : Bool := false
  bodyOwnsNonLocalReturn : Bool := false

def step (functionSymbol : UInt64) (state : ScanState) : Event → ScanState
  | .mergeWrite expr =>
    { state with mergeWriteCounts := state.mergeWriteCounts.insert expr ((state.mergeWriteCounts[expr]?.getD 0) + 1) }
  | .returnUnit =>
    { state with inlineReturnCount := state.inlineReturnCount + 1 }
  | .returnValue =>
    { state with inlineReturnCount := state.inlineReturnCount + 1, hasValueReturn := true }
  | .returnIfEqual =>
    { state with inlineReturnCount := state.inlineReturnCount + 1, hasReturnIfEqual := true }
  | .nonLocalReturn targetKind targetSymbol =>
    { state with bodyOwnsNonLocalReturn := state.bodyOwnsNonLocalReturn || (targetKind == 1 && targetSymbol == functionSymbol) }

def scan (functionSymbol : UInt64) (events : Array Event) : ScanState :=
  events.foldl (step functionSymbol) {}

def mergeSlotExprs (state : ScanState) : Array UInt64 :=
  state.mergeWriteCounts.toList.foldl (fun slots (expr, count) =>
    if count > 1 then slots.push expr else slots) #[]

theorem step_return_unit_increments (functionSymbol : UInt64) (state : ScanState) :
    (step functionSymbol state .returnUnit).inlineReturnCount = state.inlineReturnCount + 1 := by
  rfl

theorem step_return_value_sets_value_flag (functionSymbol : UInt64) (state : ScanState) :
    (step functionSymbol state .returnValue).hasValueReturn = true := by
  rfl

theorem step_return_if_equal_sets_flag (functionSymbol : UInt64) (state : ScanState) :
    (step functionSymbol state .returnIfEqual).hasReturnIfEqual = true := by
  rfl

theorem step_non_local_return_requires_own_function (functionSymbol target : UInt64)
    (state : ScanState) :
    (step functionSymbol state (.nonLocalReturn 1 target)).bodyOwnsNonLocalReturn =
      (state.bodyOwnsNonLocalReturn || target == functionSymbol) := by
  simp [step]

example : (mergeSlotExprs (scan 7 #[.mergeWrite 4, .mergeWrite 5, .mergeWrite 4])).contains 4 = true := by
  native_decide

example : (mergeSlotExprs (scan 7 #[.mergeWrite 4, .mergeWrite 5])).contains 4 = false := by
  native_decide

example : (scan 7 #[.returnUnit, .returnValue, .returnIfEqual]).inlineReturnCount = 3 := by
  native_decide

example : (scan 7 #[.returnValue]).hasValueReturn = true := by
  native_decide

example : (scan 7 #[.returnIfEqual]).hasReturnIfEqual = true := by
  native_decide

example : (scan 7 #[.nonLocalReturn 1 7]).bodyOwnsNonLocalReturn = true := by
  native_decide

example : (scan 7 #[.nonLocalReturn 1 8, .nonLocalReturn 2 7]).bodyOwnsNonLocalReturn = false := by
  native_decide

end ParserProofs.InlineCalleeInstructionFacts
