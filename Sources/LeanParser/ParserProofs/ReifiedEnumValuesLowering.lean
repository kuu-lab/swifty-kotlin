set_option warningAsError true

namespace ParserProofs.ReifiedEnumValuesLowering

inductive CalleeKind where
  | other
  | captureLoad
  | pairFirst
  deriving DecidableEq, Repr

structure CallFacts where
  argument : UInt64
  result : UInt64
  callee : CalleeKind
  argumentCount : Nat
  argumentPresent : Bool
  resultPresent : Bool
  symbolPresent : Bool
  enumValuesIntrinsic : Bool
  directLiteralPresent : Bool
  directLiteralValue : UInt64
  deriving DecidableEq, Repr

inductive InstructionFacts where
  | other
  | constInt (result value : UInt64)
  | constSymbol (result : UInt64) (isParameter : Bool)
  | copy (source destination : UInt64)
  | call (facts : CallFacts)
  deriving DecidableEq, Repr

inductive LoweringAction where
  | passThrough
  | concreteEnum
  | runtimeToken
  | keepWithDiagnostic
  | keepWithoutDiagnostic
  deriving DecidableEq, Repr

structure ActionRow where
  action : LoweringAction
  token : Option UInt64
  deriving DecidableEq, Repr

/--
Observable constant-map state. The map is represented extensionally because
only lookups participate in the lowering decision; this also makes the copy
overwrite/remove rule part of the model rather than a Swift-side invariant.
-/
structure ScanState where
  constants : UInt64 → Option UInt64
  parameterTokens : UInt64 → Bool
  parameterCaptures : UInt64 → Bool

def initialState : ScanState :=
  ⟨fun _ => none, fun _ => false, fun _ => false⟩

def writeConstant (constants : UInt64 → Option UInt64) (key value : UInt64) :
    UInt64 → Option UInt64 :=
  fun query => if query = key then some value else constants query

def eraseConstant (constants : UInt64 → Option UInt64) (key : UInt64) :
    UInt64 → Option UInt64 :=
  fun query => if query = key then none else constants query

def mark (values : UInt64 → Bool) (key : UInt64) : UInt64 → Bool :=
  fun query => if query = key then true else values query

/--
Apply the state propagation that occurs before each instruction is considered
as an enumValues call. Copies overwrite constants (or erase absent ones), but
provenance bits are only ever propagated forward and are never cleared.
-/
def propagate (state : ScanState) (instruction : InstructionFacts) : ScanState :=
  match instruction with
  | .other => state
  | .constInt result value =>
      { state with constants := writeConstant state.constants result value }
  | .constSymbol result isParameter =>
      if isParameter then
        { state with
          parameterTokens := mark state.parameterTokens result
          parameterCaptures := mark state.parameterCaptures result }
      else state
  | .copy source destination =>
      { state with
        constants :=
          match state.constants source with
          | some value => writeConstant state.constants destination value
          | none => eraseConstant state.constants destination
        parameterTokens :=
          if state.parameterTokens source then mark state.parameterTokens destination
          else state.parameterTokens
        parameterCaptures :=
          if state.parameterCaptures source then mark state.parameterCaptures destination
          else state.parameterCaptures }
  | .call facts =>
      if !facts.symbolPresent && facts.resultPresent && facts.argumentPresent &&
          state.parameterCaptures facts.argument then
        if facts.callee = .captureLoad && facts.argumentCount = 2 then
          { state with parameterCaptures := mark state.parameterCaptures facts.result }
        else if facts.callee = .pairFirst && facts.argumentCount = 1 then
          { state with parameterTokens := mark state.parameterTokens facts.result }
        else state
      else state

def isEnumValuesTarget (facts : CallFacts) : Bool :=
  facts.symbolPresent && facts.enumValuesIntrinsic &&
    facts.argumentCount = 1 && facts.argumentPresent && facts.resultPresent

/-- A constant recorded for the token expression shadows the expression's own
literal. This ordering is load-bearing for copied reified tokens. -/
def tokenFor (state : ScanState) (facts : CallFacts) : Option UInt64 :=
  match state.constants facts.argument with
  | some value => some value
  | none =>
      if facts.directLiteralPresent then some facts.directLiteralValue else none

def unresolvedAction (state : ScanState) (isInline : Bool) (facts : CallFacts)
    (token : Option UInt64) : ActionRow :=
  if state.parameterTokens facts.argument then
    if isInline then
      ⟨.keepWithoutDiagnostic, token⟩
    else
      ⟨.runtimeToken, token⟩
  else
    ⟨.keepWithDiagnostic, token⟩

def actionFor (state : ScanState) (concreteTokens : List UInt64) (isInline : Bool)
    (instruction : InstructionFacts) : ActionRow :=
  match instruction with
  | .call facts =>
      if !isEnumValuesTarget facts then
        ⟨.passThrough, none⟩
      else
        let token := tokenFor state facts
        match token with
        | some value =>
            if concreteTokens.contains value then
              ⟨.concreteEnum, token⟩
            else
              unresolvedAction state isInline facts token
        | none => unresolvedAction state isInline facts token
  | _ => ⟨.passThrough, none⟩

def scanFacts (concreteTokens : List UInt64) (isInline : Bool) :
    List InstructionFacts → ScanState → List ActionRow
  | [], _ => []
  | instruction :: rest, state =>
      let next := propagate state instruction
      actionFor next concreteTokens isInline instruction ::
        scanFacts concreteTokens isInline rest next

def scan (instructions : List InstructionFacts) (concreteTokens : List UInt64)
    (isInline : Bool) : List ActionRow :=
  scanFacts concreteTokens isInline instructions initialState

def diagnosticCount (rows : List ActionRow) : Nat :=
  (rows.filter fun row => row.action = .keepWithDiagnostic).length

theorem scanFacts_length (concreteTokens : List UInt64) (isInline : Bool)
    (instructions : List InstructionFacts) (state : ScanState) :
    (scanFacts concreteTokens isInline instructions state).length = instructions.length := by
  induction instructions generalizing state with
  | nil => rfl
  | cons instruction rest ih =>
      simp [scanFacts, ih]

theorem scan_length (instructions : List InstructionFacts) (concreteTokens : List UInt64)
    (isInline : Bool) :
    (scan instructions concreteTokens isInline).length = instructions.length := by
  simp [scan, scanFacts_length]

theorem copy_constant_observation (state : ScanState) (source destination : UInt64) :
    (propagate state (.copy source destination)).constants destination =
      state.constants source := by
  cases constantState : state.constants source <;>
    simp [propagate, writeConstant, eraseConstant, constantState]

theorem copy_preserves_existing_token_provenance (state : ScanState)
    (source destination : UInt64) (existing : state.parameterTokens destination = true) :
    (propagate state (.copy source destination)).parameterTokens destination = true := by
  by_cases sourceMarked : state.parameterTokens source = true
  · simp [propagate, sourceMarked, mark]
  · simp [propagate, sourceMarked, existing]

theorem copy_transfers_token_provenance (state : ScanState)
    (source destination : UInt64) (sourceMarked : state.parameterTokens source = true) :
    (propagate state (.copy source destination)).parameterTokens destination = true := by
  simp [propagate, sourceMarked, mark]

theorem copy_transfers_capture_provenance (state : ScanState)
    (source destination : UInt64) (sourceMarked : state.parameterCaptures source = true) :
    (propagate state (.copy source destination)).parameterCaptures destination = true := by
  simp [propagate, sourceMarked, mark]

theorem capture_load_extends_only_capture_provenance (state : ScanState)
    (argument result : UInt64) (captured : state.parameterCaptures argument = true) :
    (propagate state (.call ⟨argument, result, .captureLoad, 2, true, true, false, false, false, 0⟩)).parameterCaptures result = true := by
  simp [propagate, captured, mark]

theorem pair_first_extends_token_provenance (state : ScanState)
    (argument result : UInt64) (captured : state.parameterCaptures argument = true) :
    (propagate state (.call ⟨argument, result, .pairFirst, 1, true, true, false, false, false, 0⟩)).parameterTokens result = true := by
  simp [propagate, captured, mark]

theorem wrong_capture_arity_does_not_propagate (state : ScanState)
    (argument result : UInt64) (captured : state.parameterCaptures argument = true)
    (unmarked : state.parameterCaptures result = false) :
    (propagate state (.call ⟨argument, result, .captureLoad, 1, true, true, false, false, false, 0⟩)).parameterCaptures result = false := by
  simp [propagate, captured, unmarked]

theorem constants_shadow_direct_literal (state : ScanState) (facts : CallFacts)
    (stored : UInt64) (present : state.constants facts.argument = some stored) :
    tokenFor state facts = some stored := by
  simp [tokenFor, present]

theorem concrete_token_selects_concrete_action (state : ScanState)
    (concreteTokens : List UInt64) (isInline : Bool) (facts : CallFacts)
    (token : UInt64)
    (target : isEnumValuesTarget facts = true)
    (resolved : tokenFor state facts = some token)
    (concrete : token ∈ concreteTokens) :
    actionFor state concreteTokens isInline (.call facts) = ⟨.concreteEnum, some token⟩ := by
  simp [actionFor, target, resolved, concrete]

theorem noninline_parameter_selects_runtime_token (state : ScanState)
    (facts : CallFacts) (token : Option UInt64)
    (marked : state.parameterTokens facts.argument = true) :
    unresolvedAction state false facts token = ⟨.runtimeToken, token⟩ := by
  simp [unresolvedAction, marked]

theorem inline_parameter_keeps_call_without_diagnostic (state : ScanState)
    (facts : CallFacts) (token : Option UInt64)
    (marked : state.parameterTokens facts.argument = true) :
    unresolvedAction state true facts token = ⟨.keepWithoutDiagnostic, token⟩ := by
  simp [unresolvedAction, marked]

theorem unproven_token_keeps_call_with_diagnostic (state : ScanState)
    (isInline : Bool) (facts : CallFacts) (token : Option UInt64)
    (unmarked : state.parameterTokens facts.argument = false) :
    unresolvedAction state isInline facts token = ⟨.keepWithDiagnostic, token⟩ := by
  simp [unresolvedAction, unmarked]

end ParserProofs.ReifiedEnumValuesLowering
