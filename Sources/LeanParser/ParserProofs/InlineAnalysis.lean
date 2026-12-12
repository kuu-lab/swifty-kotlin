import ParserProofs.CoroutineReachability
import ParserProofs.TypeAliasCycles
import Std.Data.HashMap
import Std.Data.HashSet

/-!
# Inline accessor start scan (KUU-4793)

Models `inlineAccessorStartIndex` in `BuildASTPhase+PropertyParsing.swift`:
a forward search for the first `get`/`set` soft keyword that forms a real
accessor — not dotted, followed by a balanced parameter list, an optional
`: Type` annotation, and an `=` or `{` body start — plus the bare default
setter case (`set` optionally followed by one trailing semicolon when the
property declares a type).

Token classes:
- 0: other
- 1: `get` soft keyword
- 2: `set` soft keyword
- 3: `.`    4: `?.`   5: `(`   6: `)`   7: `:`   8: `=`   9: `{`
- 10: `}`   11: `;`   12: `<`  13: `>`  14: `[`  15: `]`
- 16: templateExprStart  17: templateExprEnd
- 18: `val`/`var` keyword  19: `by` soft keyword
- 20: visibility keyword (public/private/internal/protected/inline)

The scan is purely structural: no host oracles. `BracketDepth.isAtTopLevel`
counts only paren/bracket/brace, matching the host.
-/

namespace ParserProofs

/-- Depth state mirroring `BracketDepth` (angle and template tracked but
    excluded from the top-level test). -/
structure IADepth where
  paren : Nat
  bracket : Nat
  brace : Nat
  deriving Repr, DecidableEq

def IADepth.isTop (d : IADepth) : Bool :=
  d.paren == 0 && d.bracket == 0 && d.brace == 0

def IADepth.track (d : IADepth) (c : Nat) : IADepth :=
  match c with
  | 5 => { d with paren := d.paren + 1 }
  | 6 => { d with paren := d.paren - 1 }
  | 9 => { d with brace := d.brace + 1 }
  | 10 => { d with brace := d.brace - 1 }
  | 14 => { d with bracket := d.bracket + 1 }
  | 15 => { d with bracket := d.bracket - 1 }
  | _ => d

/-- Bare-setter pfx state: continuously updated as the forward scan passes
    over tokens, so no backward pass is ever needed. -/
structure IAPrefixState where
  hasValVar : Bool
  depth : IADepth
  sawColon : Bool
  sawTypeToken : Bool
  invalid : Bool  -- top-level `=` or `by` since the last val/var
  deriving Repr, DecidableEq

def iaPrefixInit : IAPrefixState :=
  { hasValVar := false, depth := ⟨0, 0, 0⟩, sawColon := false,
    sawTypeToken := false, invalid := false }

/-- Per-token update of the bare-setter pfx state, replicating
    `isBareDefaultSetter`'s forward pass. A val/var token resets the state
    (the host searches the whole pfx depth-blind for the last val/var). -/
def iaPrefixUpdate (st : IAPrefixState) (c : Nat) : IAPrefixState :=
  if c == 18 then
    { iaPrefixInit with hasValVar := true, depth := iaPrefixInit.depth.track c }
  else
    let top := st.depth.isTop
    let sawColon := st.sawColon || (top && c == 7)
    let invalid := st.invalid || (top && (c == 8 || c == 19))
    -- The host checks `sawTypeSeparator` after updating it, so the colon
    -- token itself counts as a type token; replicate exactly.
    let sawTypeToken :=
      st.sawTypeToken || (top && sawColon && c != 20)
    { st with
      depth := st.depth.track c
      sawColon := sawColon
      sawTypeToken := sawTypeToken
      invalid := invalid }

/-- Skip a balanced parenthesised group. The input list starts at the token
    AFTER the candidate keyword and the head must be `(`. Returns the
    remaining tokens after the matching `)`, or none when unbalanced. -/
def iaSkipParens : Nat → List Nat → Option (List Nat)
  | _, [] => none
  | depth, c :: rest =>
    if c == 5 then iaSkipParens (depth + 1) rest
    else if c == 6 then
      if depth == 1 then some rest else iaSkipParens (depth - 1) rest
    else iaSkipParens depth rest

/-- Scan a `: Type` annotation: consume tokens with depth tracking until a
    top-level `=` or `{` (not consumed) or the input ends. -/
def iaSkipType : IADepth → List Nat → List Nat
  | _, [] => []
  | d, c :: rest =>
    if d.isTop && (c == 8 || c == 9) then c :: rest
    else iaSkipType (d.track c) rest

/-- The outcome of evaluating one candidate position. -/
inductive IACandidate where
  | found
  | notCandidate
  | keepSearching
  deriving Repr, DecidableEq

/-- Evaluate a get/set candidate at the head position. `rest` is the token
    list after the keyword; `pfx` is the bare-setter state as updated
    through the keyword itself; `sibling` is bodyIsSiblingBlock. -/
def iaEvalCandidate (c : Nat) (rest : List Nat) (pfx : IAPrefixState) (sibling : Bool) : IACandidate :=
  -- Bare default setter: `set` at end or `set` with exactly one trailing `;`.
  if c == 2 then
    let bareShape := rest.isEmpty || rest == [11]
    if bareShape && pfx.hasValVar && pfx.sawColon && pfx.sawTypeToken && !pfx.invalid then
      .found
    else if rest.isEmpty then
      .keepSearching
    else
      iaParenCase rest sibling
  else
    iaParenCase rest sibling
where
  iaParenCase (rest : List Nat) (sibling : Bool) : IACandidate :=
    match rest with
    | 5 :: afterOpen =>
      match iaSkipParens 1 afterOpen with
      | none => .keepSearching
      | some afterClose =>
        let afterType :=
          match afterClose with
          | 7 :: typeRest => iaSkipType ⟨0, 0, 0⟩ typeRest
          | _ => afterClose
        match afterType with
        | [] => if sibling then .found else .keepSearching
        | c2 :: _ =>
          if c2 == 8 || c2 == 9 then .found else .keepSearching
    | _ => .keepSearching

/-- Main forward search. `idx` is the absolute index of the head token.
    Returns the 1-based index of the first real accessor, or 0. -/
def iaScanAux : List Nat → Nat → IAPrefixState → Bool → Nat → Nat
  | [], _, _, _, _ => 0
  | c :: rest, idx, pfx, sibling, prev =>
    let pfx' := iaPrefixUpdate pfx c
    let isAccessorKw := c == 1 || c == 2
    let dotted := prev == 3 || prev == 4
    if isAccessorKw && !dotted then
      match iaEvalCandidate c rest pfx' sibling with
      | .found => idx
      | _ => iaScanAux rest (idx + 1) pfx' sibling c
    else
      iaScanAux rest (idx + 1) pfx' sibling c

/-- Entry point: scan classified tokens, returning the 1-based accessor index
    (0 = none). `sibling` is the host's bodyIsSiblingBlock flag. -/
def iaScan (tokens : List Nat) (sibling : Bool) : Nat :=
  iaScanAux tokens 1 iaPrefixInit sibling 0

end ParserProofs

/-
KUU-4832: Lean port of `consumeInlineBody` — scanning the inline
(non-block) body of a control-flow statement in the CST parser.

Per-token input word packing:
  bits 0-3: depth class (0 none, 1 `(`, 2 `)`, 3 `[`, 4 `]`, 5 `{`, 6 `}`,
            7 templateExprStart, 8 templateExprEnd)
  bit 4:  `else` keyword
  bit 5:  `catch`/`finally` keyword
  bit 6:  `,` comma
  bit 7:  `;` semicolon
  bit 8:  shouldStop oracle
  bit 9:  leading newline
  bit 10: split oracle (shouldSplitStatementOnNewline)
  bit 11: symbol continuation oracle (is symbol && continuesExpressionBeforeNewline)
  bit 12: anonymous-function-start oracle at this position
  bit 13: context-clause-tail oracle (fixed-point input)
  bit 14: pending-infix oracle (fixed-point input)

`return` and `break` are equivalent in the source loop because the scan
loop is the final statement of `consumeInlineBody`, so the result is a
single consumed count.

Depth mirrors the CST BracketDepth: `isTopLevel` is paren/bracket/brace
all zero (angle excluded, template tracked separately).
-/
namespace ParserProofs

structure IBSState where
  paren : Nat
  bracket : Nat
  brace : Nat
  template : Nat
  nonEmpty : Bool
deriving Repr, DecidableEq

def IBSState.zero : IBSState := ⟨0, 0, 0, 0, false⟩

def IBSState.atTopLevel (s : IBSState) : Bool :=
  s.paren == 0 && s.bracket == 0 && s.brace == 0

def IBSState.track (s : IBSState) (cls : Nat) : IBSState :=
  match cls with
  | 1 => { s with paren := s.paren + 1 }
  | 2 => { s with paren := s.paren - 1 }
  | 3 => { s with bracket := s.bracket + 1 }
  | 4 => { s with bracket := s.bracket - 1 }
  | 5 => { s with brace := s.brace + 1 }
  | 6 => { s with brace := s.brace - 1 }
  | 7 => { s with template := s.template + 1 }
  | 8 => { s with template := s.template - 1 }
  | _ => s

def ibsCls (w : Nat) : Nat := w % 16
def ibsElse (w : Nat) : Bool := (w / 16) % 2 == 1
def ibsCF (w : Nat) : Bool := (w / 32) % 2 == 1
def ibsComma (w : Nat) : Bool := (w / 64) % 2 == 1
def ibsSemi (w : Nat) : Bool := (w / 128) % 2 == 1
def ibsStop (w : Nat) : Bool := (w / 256) % 2 == 1
def ibsNewline (w : Nat) : Bool := (w / 512) % 2 == 1
def ibsSplit (w : Nat) : Bool := (w / 1024) % 2 == 1
def ibsContSym (w : Nat) : Bool := (w / 2048) % 2 == 1
def ibsAnonFun (w : Nat) : Bool := (w / 4096) % 2 == 1
def ibsCtxClause (w : Nat) : Bool := (w / 8192) % 2 == 1
def ibsPendInfix (w : Nat) : Bool := (w / 16384) % 2 == 1

/-- Loop parameters (fixed per invocation). -/
structure IBSParams where
  inBlock : Bool
  stopElse : Bool
  stopCF : Bool
  stopComma : Bool

/-- One scan step: mirrors the loop iteration order exactly. -/
def ibsScanList (params : IBSParams) (words : List Nat) : List Nat → IBSState → Nat → Nat
  | [], _, acc => acc
  | w :: rest, state, acc =>
    if (state.atTopLevel && state.template == 0) && ibsStop w then acc
    else if params.stopElse && (state.atTopLevel && state.template == 0) && ibsElse w then acc
    else if params.stopComma && (state.atTopLevel && state.template == 0) && ibsComma w then acc
    else if params.stopCF && (state.atTopLevel && state.template == 0) && ibsCF w then acc
    else if params.inBlock && state.nonEmpty && (state.atTopLevel && state.template == 0) && ibsNewline w && ibsSplit w
        && !(ibsCtxClause w && ibsAnonFun w) then acc
    else
      let state' := { (state.track (ibsCls w)) with nonEmpty := true }
      if ibsSemi w && (state.atTopLevel && state.template == 0) then acc + 1
      else
        match rest with
        | [] => acc + 1
        | next :: _ =>
          if !params.inBlock && ibsNewline next then
            if !state'.atTopLevel || state'.template > 0 then
              ibsScanList params words rest state' (acc + 1)
            else if ibsContSym next then
              ibsScanList params words rest state' (acc + 1)
            else if ibsPendInfix next then
              ibsScanList params words rest state' (acc + 1)
            else acc + 1
          else
            ibsScanList params words rest state' (acc + 1)

/-- Entry point. -/
def ibsScan (params : IBSParams) (words : List Nat) : Nat :=
  ibsScanList params words words IBSState.zero 0

end ParserProofs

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

namespace ParserProofs.InlineExpansionBudget

structure Limits where
  work : Nat
  instructions : Nat
  expressions : Nat
  nesting : Nat
deriving Repr, DecidableEq

structure State where
  work : Nat
  nesting : Nat
  ancestry : List Nat
  inlineSymbols : List Nat
deriving Repr, DecidableEq

structure EnterResult where
  accepted : Bool
  state : State
deriving Repr, DecidableEq

def chargeWork (workLimit expressionLimit currentWork count expressionDelta : Nat) : Bool × Nat :=
  if count <= workLimit - currentWork && expressionDelta <= expressionLimit then
    (true, currentWork + count)
  else
    (false, currentWork)

def consumeWork (limits : Limits) (state : State) (count expressionDelta : Nat) : Bool × State :=
  let result := chargeWork limits.work limits.expressions state.work count expressionDelta
  if result.1 then
    (true, { state with work := result.2 })
  else
    (false, state)

def insertSymbol (symbol : Nat) (symbols : List Nat) : List Nat :=
  if symbols.contains symbol then symbols else symbols ++ [symbol]

def enter (limits : Limits) (state : State) (symbol bodyCount : Nat) (isInline : Bool) (expressionDelta : Nat) : EnterResult :=
  let ancestryCharge := chargeWork limits.work limits.expressions state.work state.ancestry.length expressionDelta
  if !ancestryCharge.1 then
    ⟨false, state⟩
  else
    let chargedState := { state with work := ancestryCharge.2 }
    if state.ancestry.contains symbol || state.nesting >= limits.nesting || bodyCount > limits.instructions then
      ⟨false, chargedState⟩
    else
      let bodyCharge := chargeWork limits.work limits.expressions chargedState.work (max 1 bodyCount) expressionDelta
      if !bodyCharge.1 then
        ⟨false, chargedState⟩
      else
        ⟨true, {
          work := bodyCharge.2
          nesting := state.nesting + 1
          ancestry := state.ancestry ++ [symbol]
          inlineSymbols := if isInline then insertSymbol symbol state.inlineSymbols else state.inlineSymbols
        }⟩

def leave (state : State) : State :=
  match state.ancestry with
  | [] => state
  | _ :: _ => { state with ancestry := state.ancestry.dropLast, nesting := state.nesting - 1 }

def permitsOutput (limits : Limits) (count expressionDelta : Nat) : Bool :=
  count <= limits.instructions && expressionDelta <= limits.expressions

def permitsAdditional (limits : Limits) (count outputCount expressionDelta : Nat) : Bool :=
  count + outputCount <= limits.instructions && count + expressionDelta <= limits.expressions

theorem consume_work_within_limit (limits : Limits) (state : State) (count expressionDelta : Nat)
    (within : state.work ≤ limits.work) (accepted : (consumeWork limits state count expressionDelta).1 = true) :
    (consumeWork limits state count expressionDelta).2.work ≤ limits.work := by
  unfold consumeWork chargeWork at accepted ⊢
  by_cases condition : count <= limits.work - state.work && expressionDelta <= limits.expressions
  · simp [condition] at accepted ⊢
    have both := Bool.and_eq_true_iff.mp condition
    have countWithin : count ≤ limits.work - state.work := of_decide_eq_true both.1
    have charged : count + state.work ≤ limits.work := Nat.add_le_of_le_sub within countWithin
    simpa [Nat.add_comm] using charged
  · simp [condition] at accepted

theorem leave_preserves_cumulative_state (state : State) :
    (leave state).work = state.work ∧ (leave state).inlineSymbols = state.inlineSymbols := by
  cases state
  case mk work nesting ancestry inlineSymbols =>
    cases ancestry <;> simp [leave]

theorem enter_rejects_reentry (limits : Limits) (state : State) (symbol bodyCount : Nat)
    (isInline : Bool) (expressionDelta : Nat) (member : symbol ∈ state.ancestry) :
    (enter limits state symbol bodyCount isInline expressionDelta).accepted = false := by
  unfold enter chargeWork
  by_cases chargeCondition : state.ancestry.length <= limits.work - state.work && expressionDelta <= limits.expressions
  · simp [chargeCondition, member]
  · simp [chargeCondition]


theorem enter_rejects_nesting_limit (limits : Limits) (state : State) (symbol bodyCount : Nat)
    (isInline : Bool) (expressionDelta : Nat) (atLimit : limits.nesting ≤ state.nesting) :
    (enter limits state symbol bodyCount isInline expressionDelta).accepted = false := by
  unfold enter chargeWork
  by_cases chargeCondition : state.ancestry.length <= limits.work - state.work && expressionDelta <= limits.expressions
  · simp [chargeCondition, atLimit]
  · simp [chargeCondition]

theorem enter_rejects_large_body (limits : Limits) (state : State) (symbol bodyCount : Nat)
    (isInline : Bool) (expressionDelta : Nat) (tooLarge : limits.instructions < bodyCount) :
    (enter limits state symbol bodyCount isInline expressionDelta).accepted = false := by
  unfold enter chargeWork
  by_cases chargeCondition : state.ancestry.length <= limits.work - state.work && expressionDelta <= limits.expressions
  · simp [chargeCondition, tooLarge]
  · simp [chargeCondition]

theorem enter_reentry_preserves_ancestry_charge (limits : Limits) (state : State) (symbol bodyCount : Nat)
    (isInline : Bool) (expressionDelta : Nat)
    (ancestryWithin : state.ancestry.length ≤ limits.work - state.work)
    (expressionsWithin : expressionDelta ≤ limits.expressions)
    (member : symbol ∈ state.ancestry) :
    (enter limits state symbol bodyCount isInline expressionDelta).state.work = state.work + state.ancestry.length := by
  unfold enter chargeWork
  simp [ancestryWithin, expressionsWithin, member]

theorem permits_output_bounds (limits : Limits) (count expressionDelta : Nat)
    (permitted : permitsOutput limits count expressionDelta = true) :
    count ≤ limits.instructions ∧ expressionDelta ≤ limits.expressions := by
  unfold permitsOutput at permitted
  have both := Bool.and_eq_true_iff.mp permitted
  exact ⟨of_decide_eq_true both.1, of_decide_eq_true both.2⟩

theorem permits_additional_bounds (limits : Limits) (count outputCount expressionDelta : Nat)
    (permitted : permitsAdditional limits count outputCount expressionDelta = true) :
    count + outputCount ≤ limits.instructions ∧ count + expressionDelta ≤ limits.expressions := by
  unfold permitsAdditional at permitted
  have both := Bool.and_eq_true_iff.mp permitted
  exact ⟨of_decide_eq_true both.1, of_decide_eq_true both.2⟩

end ParserProofs.InlineExpansionBudget

namespace ParserProofs.InlineMandatoryExpansion

/-- Host-decoded facts for one residual inline call. String interning and the
external-link lookup remain in Swift; this model receives only their boolean
comparisons. -/
structure IMEInput where
  hasKnown : Bool
  knownBodyless : Bool
  declaredExists : Bool
  declaredMatches : Bool
  externalMatches : Bool
  candidateCount : Nat
  uniqueCandidateBodyless : Bool

def imeKnownNameMatches (input : IMEInput) : Bool :=
  !input.declaredExists || input.declaredMatches || input.externalMatches

def imeUsesFallback (input : IMEInput) : Bool :=
  !input.hasKnown || (input.knownBodyless && !imeKnownNameMatches input)

def imeFallbackDecision (input : IMEInput) : Bool :=
  input.candidateCount == 1 && input.uniqueCandidateBodyless

def imeDecide (input : IMEInput) : Bool :=
  if input.hasKnown && !input.knownBodyless then
    false
  else if input.hasKnown && input.knownBodyless && imeKnownNameMatches input then
    true
  else
    imeFallbackDecision input

def imeRequired (input : IMEInput) : Bool :=
  (input.hasKnown && input.knownBodyless && imeKnownNameMatches input) ||
    (imeUsesFallback input && imeFallbackDecision input)

theorem imeDecide_eq_required (input : IMEInput) :
    imeDecide input = imeRequired input := by
  obtain ⟨hasKnown, knownBodyless, declaredExists, declaredMatches, externalMatches,
    candidateCount, uniqueCandidateBodyless⟩ := input
  cases hasKnown <;> cases knownBodyless <;> cases declaredExists <;>
    cases declaredMatches <;> cases externalMatches <;>
    simp [imeDecide, imeRequired, imeUsesFallback, imeFallbackDecision, imeKnownNameMatches]

theorem ime_known_nonbodyless_false (input : IMEInput)
    (known : input.hasKnown = true) (notBodyless : input.knownBodyless = false) :
    imeDecide input = false := by
  simp [imeDecide, known, notBodyless]

theorem ime_known_bodyless_name_match_true (input : IMEInput)
    (known : input.hasKnown = true) (bodyless : input.knownBodyless = true)
    (nameMatches : imeKnownNameMatches input = true) :
    imeDecide input = true := by
  simp [imeDecide, known, bodyless, nameMatches]

theorem ime_fallback_iff_unique_bodyless (input : IMEInput)
    (fallback : imeUsesFallback input = true) :
    imeDecide input = (input.candidateCount == 1 && input.uniqueCandidateBodyless) := by
  obtain ⟨hasKnown, knownBodyless, declaredExists, declaredMatches, externalMatches,
    candidateCount, uniqueCandidateBodyless⟩ := input
  cases hasKnown <;> cases knownBodyless <;> cases declaredExists <;>
    cases declaredMatches <;> cases externalMatches <;>
    simp [imeDecide, imeUsesFallback, imeFallbackDecision, imeKnownNameMatches] at fallback ⊢

end ParserProofs.InlineMandatoryExpansion

namespace ParserProofs.InlineMetadataDependencies

open CoroutineReachability (Graph Reachable blockOrder mem_blockOrder)

def isSymbol (node : UInt64) : Bool :=
  node &&& 1 == 0

private structure Snapshot where
  indices : Std.HashMap UInt64 Nat := {}
  nodes : Array UInt64 := #[0]
  rows : Array (Option (List Nat)) := #[none]
  symbols : List Nat := []
  types : List Nat := []

private def Snapshot.enqueue (snapshot : Snapshot) (node : UInt64) : Snapshot × Nat :=
  match snapshot.indices[node]? with
  | some index =>
    if isSymbol node then
      (snapshot, index)
    else
      ({snapshot with types := index :: snapshot.types}, index)
  | none =>
    let index := snapshot.nodes.size
    let snapshot := {snapshot with
      indices := snapshot.indices.insert node index
      nodes := snapshot.nodes.push node
      rows := snapshot.rows.push none}
    if isSymbol node then
      ({snapshot with symbols := index :: snapshot.symbols}, index)
    else
      ({snapshot with types := index :: snapshot.types}, index)

private def Snapshot.addRow (snapshot : Snapshot) (index : Nat) (targets : Array UInt64) : Snapshot := Id.run do
  let mut result := snapshot
  let mut row := []
  for target in targets do
    let (next, targetIndex) := result.enqueue target
    result := next
    row := targetIndex :: row
  return {result with rows := result.rows.setIfInBounds index (some row)}

def requiredSymbols (graph : Graph) (nodes : Array UInt64) : List UInt64 :=
  (blockOrder graph).filterMap fun index =>
    if index = 0 then none
    else (nodes[index]?).filter isSymbol

theorem mem_requiredSymbols {graph : Graph} {nodes : Array UInt64} {node : UInt64} :
    node ∈ requiredSymbols graph nodes ↔
      ∃ index, Reachable graph index ∧ index ≠ 0 ∧ nodes[index]? = some node ∧ isSymbol node = true := by
  simp only [requiredSymbols, List.mem_filterMap, mem_blockOrder]
  constructor
  · rintro ⟨index, reachable, output⟩
    split at output
    · contradiction
    · rename_i nonroot
      obtain ⟨lookup, symbol⟩ := Option.filter_eq_some_iff.mp output
      exact ⟨index, reachable, nonroot, Option.mem_def.mp lookup, symbol⟩
  · rintro ⟨index, reachable, nonroot, lookup, symbol⟩
    exact ⟨index, reachable, by simp [nonroot, lookup, symbol]⟩

/-- Materialize only the rows requested by the inline roots. The two LIFO
worklists preserve the order in which the caller's lazy Sema metadata is read:
symbols are marked on enqueue and always drained before expanding a type.
Type duplicates stay pending until their first expansion. -/
def collectM [Monad m] (roots : Array UInt64) (readRow : UInt64 → m (Array UInt64)) :
    m (List UInt64) := do
  let mut snapshot := ({} : Snapshot).addRow 0 roots
  repeat
    let index ← match snapshot.symbols, snapshot.types with
      | index :: rest, _ =>
        snapshot := {snapshot with symbols := rest}
        pure index
      | [], index :: rest =>
        snapshot := {snapshot with types := rest}
        pure index
      | [], [] => break
    if (snapshot.rows[index]?).join.isNone then
      let targets ← readRow snapshot.nodes[index]!
      snapshot := snapshot.addRow index targets
  return requiredSymbols (snapshot.rows.map (·.getD [])) snapshot.nodes

end ParserProofs.InlineMetadataDependencies

/-!
Inline-call graph recursion reachability.

The production input is a finite directed graph whose nodes are inline-function
table positions and whose edges are resolved direct calls.  In such a finite
graph, `¬ Acc edge node` means precisely that some forward path from `node` is
infinite; equivalently, the node can reach a closed path of length at least one.
The computation reuses the proved worklist/peeling detector from
`TypeAliasCycles`, whose orientation is already outgoing-call reachability.
-/

namespace ParserProofs.InlineRecursiveCallees

abbrev IRCGraph := ParserProofs.TypeAliasCycles.Graph

/-- Semantic property required of a node in the result: a finite-graph search
from it cannot terminate because it reaches a positive-length cycle. -/
def ircReachesPositiveCycle (graph : IRCGraph) (node : Nat) : Prop :=
  ¬ Acc (ParserProofs.TypeAliasCycles.edge graph) node

/-- Positions of all functions that reach recursion in the direct-call graph. -/
def ircRecursiveCallees (graph : IRCGraph) : List Nat :=
  ParserProofs.TypeAliasCycles.detect graph

theorem mem_ircRecursiveCallees {graph : IRCGraph} {node : Nat}
    (valid : node < graph.size) :
    node ∈ ircRecursiveCallees graph ↔ ircReachesPositiveCycle graph node := by
  exact ParserProofs.TypeAliasCycles.detect_iff_not_accessible graph node valid

theorem ircRecursiveCallees_empty :
    ircRecursiveCallees #[] = [] := by
  native_decide

end ParserProofs.InlineRecursiveCallees

namespace ParserProofs.InlineSnapshotScheduling

abbrev Symbol := UInt32
abbrev Dependency := Symbol × Bool

private inductive WorkItem where
  | visit (symbol : Symbol)
  | finish (symbol : Symbol)

private def affectedCallers (callers : Std.HashMap Symbol (List Symbol))
    (seeds : List Symbol) : Std.HashSet Symbol := Id.run do
  let mut affected : Std.HashSet Symbol := {}
  let mut pending := seeds
  repeat
    let symbol :: rest := pending | break
    pending := rest
    if !affected.contains symbol then
      affected := affected.insert symbol
      pending := (callers.getD symbol []).foldl (fun work caller => caller :: work) pending
  return affected

def schedule [Monad m] (roots : Array Symbol)
    (dependencies : Symbol → m (Array Dependency)) : m (Array Symbol) := do
  let mut pending := roots.foldr (fun symbol work => WorkItem.visit symbol :: work) []
  let mut visited : Std.HashSet Symbol := {}
  let mut reversePostorder : List Symbol := []
  let mut callers : Std.HashMap Symbol (List Symbol) := {}
  let mut seeds : List Symbol := []
  repeat
    let item :: rest := pending | break
    pending := rest
    match item with
    | .finish symbol => reversePostorder := symbol :: reversePostorder
    | .visit symbol =>
      if !visited.contains symbol then
        visited := visited.insert symbol
        let edges ← dependencies symbol
        for (callee, _) in edges do
          callers := callers.alter callee (fun previous => some (symbol :: previous.getD []))
        if edges.any Prod.snd then
          seeds := symbol :: seeds
        pending := edges.foldr (fun edge work => WorkItem.visit edge.1 :: work) (.finish symbol :: pending)
  let affected := affectedCallers callers seeds
  return (reversePostorder.foldl (fun order symbol =>
    if affected.contains symbol then symbol :: order else order) []).toArray

end ParserProofs.InlineSnapshotScheduling
