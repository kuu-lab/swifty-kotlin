set_option warningAsError true

/-!
Lean model of JVM annotation-constructor argument mapping.

The host supplies the binding's explicit parameter target when one exists, the
spread bit, and an oracle bit saying whether each value-parameter symbol is
present.  The scan otherwise owns the production mapping rule: the binding
falls back to the argument position, validation is ordered as spread, range,
duplicate, then missing symbol, and the scan stops at the first invalid row.
-/
namespace ParserProofs.JVMAnnotationArgumentMapping

inductive InvalidReason where
  | spread
  | outOfRange
  | duplicate
  | missingSymbol
  deriving Repr, DecidableEq

inductive Row where
  | valid (parameter : Nat)
  | invalid (parameter : Nat) (reason : InvalidReason)
  deriving Repr, DecidableEq

def Row.isValid : Row → Bool
  | .valid _ => true
  | .invalid _ _ => false

structure Argument where
  hasBinding : Bool
  bindingParameter : Nat
  spread : Bool
  deriving Repr, DecidableEq

structure State where
  supplied : List Nat
  deriving Repr, DecidableEq

def initialState : State := ⟨[]⟩

/-- Explicit binding entries win; entries absent from the binding fall back to
    their source argument position. -/
def candidateParameter (argument : Argument) (argumentIndex : Nat) : Nat :=
  if argument.hasBinding then argument.bindingParameter else argumentIndex

/-- Validate one argument in the same precedence order as the production
    guard.  A valid row records the parameter as supplied for duplicate
    detection by later source arguments. -/
def step (parameterSymbols : List Bool) (state : State) (argumentIndex : Nat)
    (argument : Argument) : Row × State :=
  let parameter := candidateParameter argument argumentIndex
  if argument.spread then
    (.invalid parameter .spread, state)
  else if parameter >= parameterSymbols.length then
    (.invalid parameter .outOfRange, state)
  else if state.supplied.contains parameter then
    (.invalid parameter .duplicate, state)
  else if !(parameterSymbols[parameter]?.getD false) then
    (.invalid parameter .missingSymbol, state)
  else
    (.valid parameter, ⟨parameter :: state.supplied⟩)

/-- Scan arguments in source order.  Recursion continues only after a valid
    row, so the result is the valid prefix followed by at most one invalid row. -/
def scan (parameterSymbols : List Bool) : List Argument → State → Nat → List Row
  | [], _, _ => []
  | argument :: rest, state, argumentIndex =>
      let (row, next) := step parameterSymbols state argumentIndex argument
      row :: (if row.isValid then scan parameterSymbols rest next (argumentIndex + 1) else [])

def plan (parameterSymbols : List Bool) (arguments : List Argument) : List Row :=
  scan parameterSymbols arguments initialState 0

def complete (parameterSymbols : List Bool) (arguments : List Argument) : Bool :=
  let rows := plan parameterSymbols arguments
  rows.length == arguments.length && rows.all Row.isValid

theorem binding_fallback_uses_argument_position (bindingParameter argumentIndex : Nat) :
    candidateParameter ⟨false, bindingParameter, false⟩ argumentIndex = argumentIndex := by
  simp [candidateParameter]

theorem explicit_binding_overrides_argument_position (bindingParameter argumentIndex : Nat) :
    candidateParameter ⟨true, bindingParameter, false⟩ argumentIndex = bindingParameter := by
  simp [candidateParameter]

theorem spread_has_first_validation_precedence (parameterSymbols : List Bool) (state : State)
    (argumentIndex parameter : Nat) (hasBinding : Bool) :
    (step parameterSymbols state argumentIndex ⟨hasBinding, parameter, true⟩).1
      = .invalid (candidateParameter ⟨hasBinding, parameter, true⟩ argumentIndex) .spread := by
  simp [step]

theorem range_precedes_duplicate_and_missing_symbol (parameterSymbols : List Bool) (state : State)
    (argumentIndex parameter : Nat) (hasBinding : Bool)
    (hrange : candidateParameter ⟨hasBinding, parameter, false⟩ argumentIndex >= parameterSymbols.length) :
    (step parameterSymbols state argumentIndex ⟨hasBinding, parameter, false⟩).1
      = .invalid (candidateParameter ⟨hasBinding, parameter, false⟩ argumentIndex) .outOfRange := by
  simp [step, hrange]

theorem duplicate_precedes_missing_symbol (parameterSymbols : List Bool) (state : State)
    (argumentIndex parameter : Nat) (hasBinding : Bool)
    (hrange : ¬candidateParameter ⟨hasBinding, parameter, false⟩ argumentIndex >= parameterSymbols.length)
    (hin : candidateParameter ⟨hasBinding, parameter, false⟩ argumentIndex ∈ state.supplied) :
    (step parameterSymbols state argumentIndex ⟨hasBinding, parameter, false⟩).1
      = .invalid (candidateParameter ⟨hasBinding, parameter, false⟩ argumentIndex) .duplicate := by
  simp [step, hrange, hin]

theorem missing_symbol_is_reached_after_earlier_checks :
    (step [false] initialState 0 ⟨false, 0, false⟩).1 = .invalid 0 .missingSymbol := by
  simp [step, candidateParameter, initialState]

theorem scan_empty_is_empty (parameterSymbols : List Bool) (state : State) (start : Nat) :
    scan parameterSymbols [] state start = [] := by
  simp [scan]

/-- First-invalid truncation never scans beyond the input: the output is
    always a prefix-shaped result no longer than the source argument list. -/
theorem scan_length_bounded (parameterSymbols : List Bool) (arguments : List Argument) :
    ∀ state start, (scan parameterSymbols arguments state start).length ≤ arguments.length := by
  induction arguments with
  | nil =>
      intro state start
      simp [scan]
  | cons argument rest ih =>
      intro state start
      simp [scan]
      by_cases hvalid : (step parameterSymbols state start argument).1.isValid
      · simp [hvalid, ih]
      · simp [hvalid]

theorem scan_stops_at_first_duplicate_instance :
    plan [true, true]
      [⟨false, 0, false⟩, ⟨true, 0, false⟩, ⟨false, 0, false⟩]
        = [.valid 0, .invalid 0 .duplicate] := by
  native_decide

theorem invalid_final_argument_has_input_length_but_is_not_complete_instance :
    plan [true, true] [⟨false, 0, false⟩, ⟨true, 0, false⟩]
        = [.valid 0, .invalid 0 .duplicate]
      ∧ complete [true, true] [⟨false, 0, false⟩, ⟨true, 0, false⟩] = false := by
  native_decide

theorem validation_precedence_instance :
    plan [] [⟨false, 0, true⟩] = [.invalid 0 .spread]
      ∧ plan [false] [⟨false, 0, false⟩] = [.invalid 0 .missingSymbol]
      ∧ plan [true] [⟨false, 0, false⟩, ⟨true, 0, false⟩]
        = [.valid 0, .invalid 0 .duplicate] := by
  native_decide

end ParserProofs.JVMAnnotationArgumentMapping
