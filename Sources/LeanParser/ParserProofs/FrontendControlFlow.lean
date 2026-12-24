import Std.Data.HashMap.Lemmas

-- Original module: ParserProofs.BlockNormalization
set_option warningAsError true

namespace ParserProofs.BlockNormalization

inductive InstructionKind where
  | beginBlock | endBlock | returnUnit | returnValue | other
deriving DecidableEq, Repr

def isBlock : InstructionKind → Bool
  | .beginBlock | .endBlock => true
  | _ => false

def isReturn : InstructionKind → Bool
  | .returnUnit | .returnValue => true
  | _ => false

def terminates (xs : List InstructionKind) : Bool :=
  match xs.getLast? with
  | some instruction => isReturn instruction
  | none => false

def kept (xs : List InstructionKind) : List InstructionKind :=
  xs.filter (fun instruction => !isBlock instruction)

def normalize (xs : List InstructionKind) : List InstructionKind :=
  let result := kept xs
  if terminates result then result else result ++ [.returnUnit]


def indexedKept (xs : List InstructionKind) : List (InstructionKind × Nat) :=
  xs.zipIdx.filter (fun pair => !isBlock pair.1)

def plannedEntries (xs : List InstructionKind) : List Nat :=
  (indexedKept xs).map (fun pair => pair.2 + 1)

def outputEntries (xs : List InstructionKind) : List Nat :=
  if terminates (kept xs) then plannedEntries xs else plannedEntries xs ++ [0]

def instructionAtEntry (xs : List InstructionKind) (entry : Nat) : InstructionKind :=
  if entry = 0 then .returnUnit else (xs[entry - 1]?).getD .other

def applyEntries (xs : List InstructionKind) (entries : List Nat) : List InstructionKind :=
  entries.map (instructionAtEntry xs)

theorem apply_indexed_entries (xs : List InstructionKind) (pairs : List (InstructionKind × Nat))
    (valid : ∀ pair ∈ pairs, xs[pair.2]? = some pair.1) :
    pairs.map (fun pair => instructionAtEntry xs (pair.2 + 1)) = pairs.map Prod.fst := by
  induction pairs with
  | nil => rfl
  | cons pair rest ih =>
    have headLookup := valid pair (by simp)
    have positive : pair.2 + 1 ≠ 0 := by omega
    have tailValid : ∀ q ∈ rest, xs[q.2]? = some q.1 := by
      intro q member
      exact valid q (by simp [member])
    simp only [List.map_cons]
    rw [ih tailValid]
    simp [instructionAtEntry, headLookup]


theorem zipIdx_filtered_fst (xs : List InstructionKind) :
    (xs.zipIdx.filter (fun pair => !isBlock pair.1)).map Prod.fst = kept xs := by
  unfold kept
  change (xs.zipIdx.filter ((fun instruction => !isBlock instruction) ∘ Prod.fst)).map Prod.fst = xs.filter (fun instruction => !isBlock instruction)
  rw [← List.filter_map]
  simp

theorem apply_planned_entries_eq_kept (xs : List InstructionKind) :
    applyEntries xs (plannedEntries xs) = kept xs := by
  unfold applyEntries plannedEntries indexedKept kept
  rw [List.map_map]
  change (xs.zipIdx.filter (fun pair => !isBlock pair.1)).map (fun pair => instructionAtEntry xs (pair.2 + 1)) = xs.filter (fun instruction => !isBlock instruction)
  have applied :
      (xs.zipIdx.filter (fun pair => !isBlock pair.1)).map (fun pair => instructionAtEntry xs (pair.2 + 1)) =
        (xs.zipIdx.filter (fun pair => !isBlock pair.1)).map Prod.fst := by
    apply apply_indexed_entries
    intro pair member
    have inZip := (List.mem_filter.mp member).1
    exact List.mk_mem_zipIdx_iff_getElem?.mp inZip
  exact applied.trans (zipIdx_filtered_fst xs)

theorem apply_output_entries_eq_normalize (xs : List InstructionKind) :
    applyEntries xs (outputEntries xs) = normalize xs := by
  unfold outputEntries normalize
  by_cases terminal : terminates (kept xs)
  · simp [terminal, apply_planned_entries_eq_kept]
  · simp [terminal]
    unfold applyEntries
    rw [List.map_append]
    have keptEquality := apply_planned_entries_eq_kept xs
    unfold applyEntries at keptEquality
    rw [keptEquality]
    simp [instructionAtEntry]

theorem kept_no_blocks (xs : List InstructionKind) :
    ∀ instruction ∈ kept xs, isBlock instruction = false := by
  intro instruction member
  have h := List.mem_filter.mp member
  simpa [Bool.not_eq_true'] using h.2


theorem kept_preserves_instruction_order (xs : List InstructionKind) :
    List.Sublist (kept xs) xs := by
  exact List.filter_sublist

theorem normalize_no_blocks (xs : List InstructionKind) :
    ∀ instruction ∈ normalize xs, isBlock instruction = false := by
  intro instruction member
  unfold normalize at member
  by_cases terminal : terminates (kept xs)
  · simp [terminal] at member
    exact kept_no_blocks xs instruction member
  · simp [terminal] at member
    cases member with
    | inl keptMember => exact kept_no_blocks xs instruction keptMember
    | inr appended =>
      simp [appended, isBlock]

theorem normalize_terminates (xs : List InstructionKind) :
    terminates (normalize xs) = true := by
  unfold normalize
  by_cases terminal : terminates (kept xs) = true
  · rw [ite_eq_left terminal]
    exact terminal
  · rw [ite_eq_right terminal]
    unfold terminates
    rw [List.getLast?_append]
    simp [isReturn]

theorem kept_normalize (xs : List InstructionKind) :
    kept (normalize xs) = normalize xs := by
  apply List.filter_eq_self.mpr
  intro instruction member
  have noBlock := normalize_no_blocks xs instruction member
  simp [noBlock]

theorem normalize_idempotent (xs : List InstructionKind) :
    normalize (normalize xs) = normalize xs := by
  show (let result := kept (normalize xs)
        if terminates result then result else result ++ [.returnUnit]) = normalize xs
  rw [kept_normalize]
  have terminal := normalize_terminates xs
  simp [terminal]

end ParserProofs.BlockNormalization

-- Original module: ParserProofs.CatchParameter
/-
  CatchParameter.lean — Lean model of `parseCatchParameter`'s boundary decisions
  (BuildASTPhase+ExpressionParserControlFlow.swift).

  The scan classifies the token region after `catch` into boundaries: leading
  annotations (width oracle from the host annotation parser), the parameter
  name, the `:` and type reference (host-parsed, width oracle), and the final
  paren-depth skip that always consumes to the matching close paren.
  Diagnostics decisions (which of the three PARSE-0028/0020 diagnostics fire)
  are part of the model; their ranges are computed by the host replay.

  Token classes: 0 other, 1 lParen, 2 rParen, 3 at, 4 colon, 5 identifier.
-/

namespace ParserProofs

structure CPInput where
  tokens : List Nat
  annotationWidth : Nat
  typeWidth : Nat      -- tokens actually consumed by the host type parse
  typeSuccess : Bool   -- whether the host type parse produced a type
  deriving Repr

structure CPOutcome where
  hasOpenParen : Bool
  namePresent : Bool
  colonPresent : Bool
  diagDeclare : Bool   -- "Expected exception variable declaration (after 'catch')"
  diagExpectColon : Bool  -- "Expected ':' and exception type after catch parameter name."
  diagExpectType : Bool   -- "Expected type after ':'."
  diagExpectClose : Bool  -- "Expected ')' after catch parameter."
  consumed : Nat       -- total tokens consumed including the final paren skip
  deriving Repr, DecidableEq

/-- The closing-paren skip: consume with depth tracking until depth zero. -/
def cpSkipParens : Nat → List Nat → Nat → Nat
  | _, [], acc => acc
  | depth, t :: rest, acc =>
    let depth' := if t == 1 then depth + 1 else if t == 2 then depth - 1 else depth
    if depth' == 0 then acc + 1
    else cpSkipParens depth' rest (acc + 1)

def catchParamScan (input : CPInput) : CPOutcome :=
  let toks := input.tokens
  match toks with
  | t :: _ =>
    if t != 1 then
      { hasOpenParen := false, namePresent := false, colonPresent := false,
        diagDeclare := true, diagExpectColon := false, diagExpectType := false,
        diagExpectClose := false, consumed := 0 }
    else
      let afterAnnot := 1 + input.annotationWidth
      let nameTok := toks[afterAnnot]?.getD 0
      let namePresent := nameTok == 5
      let afterName := if namePresent then afterAnnot + 1 else afterAnnot
      let colonTok := if namePresent then toks[afterName]?.getD 0 else 0
      let colonPresent := namePresent && colonTok == 4
      let typeEnd :=
        if colonPresent then afterName + 1 + input.typeWidth
        else afterName
      let closeTok := toks[typeEnd]?.getD 0
      let expectClose := closeTok != 2
      let rest := toks.drop typeEnd
      let consumed := typeEnd + cpSkipParens 1 rest 0
      { hasOpenParen := true,
        namePresent,
        colonPresent,
        diagDeclare := !namePresent,
        diagExpectColon := namePresent && !colonPresent,
        diagExpectType := colonPresent && !input.typeSuccess,
        diagExpectClose := expectClose,
        consumed }
  | [] =>
    { hasOpenParen := false, namePresent := false, colonPresent := false,
      diagDeclare := true, diagExpectColon := false, diagExpectType := false,
      diagExpectClose := false, consumed := 0 }

end ParserProofs

-- Original module: ParserProofs.CleanupObservationalEquiv
-- KUU-4889: observational equivalence for cleanup transformations. Execution
-- is modeled as a sequence of observable side effects terminated by a
-- control outcome — normal return, throw, or non-local return to a target.
-- Two runs are observationaly equivalent when their effect sequences and
-- outcomes coincide; a transformation that reorders, drops, duplicates, or
-- re-runs effects or changes the outcome is detectable. The proof examples
-- cover competing throw/return cleanups, multiple effects, and protected
-- regions.

namespace ParserProofs

/-- Control outcomes of a run. -/
inductive ControlOutcome where
  | normalReturn
  | throwIt
  | nonLocalReturn (target : Nat)
  deriving DecidableEq, Repr

/-- A run: observable effects in order, then the control outcome. -/
structure Run where
  effects : List Nat
  outcome : ControlOutcome
  deriving DecidableEq, Repr

/-- Observational equivalence is equality of the observable trace. -/
def obsEquiv (a b : Run) : Prop := a = b

/-- A cleanup appends its own effects and possibly replaces the outcome. -/
structure Cleanup where
  effects : List Nat
  /-- `some r` overrides the outcome (e.g. a non-local return); `none`
      propagates the incoming outcome. -/
  override : Option ControlOutcome

/-- Run a protected body then its cleanup: effects concatenate in order and
    the cleanup's override wins when present. -/
def runWithCleanup (body : Run) (cleanup : Cleanup) : Run :=
  { effects := body.effects ++ cleanup.effects
    outcome := cleanup.override.getD body.outcome }

-- ---------------------------------------------------------------------------
-- Proof example 1: throw and return competing in cleanup. A cleanup that
-- overrides a throw with a non-local return produces a different observable
-- outcome than one that propagates the throw — the two transformations are
-- distinguishable.
-- ---------------------------------------------------------------------------

theorem throw_override_distinguishable :
    let body : Run := ⟨[1], .throwIt⟩
    let swallowing : Cleanup := ⟨[2], some (.nonLocalReturn 0)⟩
    let propagating : Cleanup := ⟨[2], none⟩
    runWithCleanup body swallowing ≠ runWithCleanup body propagating := by
  simp [runWithCleanup]

/-- Both transformations preserve effect ORDER even when the outcome
    differs: the body's effects precede the cleanup's. -/
theorem cleanup_effect_order (body : Run) (cleanup : Cleanup) :
    (runWithCleanup body cleanup).effects = body.effects ++ cleanup.effects := rfl

-- ---------------------------------------------------------------------------
-- Proof example 2: multiple effects. Duplicating a cleanup effect is
-- observable — execution counts cannot change unnoticed.
-- ---------------------------------------------------------------------------

theorem duplicated_effect_detectable :
    let body : Run := ⟨[1, 2], .normalReturn⟩
    let once : Cleanup := ⟨[3], none⟩
    let twice : Cleanup := ⟨[3, 3], none⟩
    runWithCleanup body once ≠ runWithCleanup body twice := by
  simp [runWithCleanup]

/-- Reordering two distinct effects is observable. -/
theorem reordered_effects_detectable :
    let forward : Run := ⟨[1, 2], .normalReturn⟩
    let backward : Run := ⟨[2, 1], .normalReturn⟩
    ¬obsEquiv forward backward := by
  simp [obsEquiv]

-- ---------------------------------------------------------------------------
-- Proof example 3: protected regions. A throw inside the protected region
-- still runs the cleanup exactly once — the cleanup effects are observed
-- after the body's, and the throw propagates when not overridden.
-- ---------------------------------------------------------------------------

theorem protected_throw_runs_cleanup_once :
    runWithCleanup ⟨[10], .throwIt⟩ ⟨[20], none⟩ = ⟨[10, 20], .throwIt⟩ := rfl

/-- A normal return through the same shape observes the same single cleanup
    execution. -/
theorem protected_return_runs_cleanup_once :
    runWithCleanup ⟨[10], .normalReturn⟩ ⟨[20], none⟩ = ⟨[10, 20], .normalReturn⟩ := rfl

/-- A non-local return out of the protected region is not re-targeted by a
    propagating cleanup. -/
theorem nonlocal_return_target_preserved (target : Nat) :
    runWithCleanup ⟨[], .nonLocalReturn target⟩ ⟨[5], none⟩
      = ⟨[5], .nonLocalReturn target⟩ := rfl

-- ---------------------------------------------------------------------------
-- Observational equivalence is an equivalence relation.
-- ---------------------------------------------------------------------------

theorem obsEquiv_refl (a : Run) : obsEquiv a a := rfl

theorem obsEquiv_symm {a b : Run} : obsEquiv a b → obsEquiv b a := Eq.symm

theorem obsEquiv_trans {a b c : Run} : obsEquiv a b → obsEquiv b c → obsEquiv a c := Eq.trans

end ParserProofs

-- Original module: ParserProofs.ContinuationBoundary
/-!
# Statement continuation boundary decision (KUU-4772)

Models the combination logic of `isContinuationBoundary` in
`BuildASTPhase+BodyParsing.swift`: whether a statement group ending at a
newline must merge with the next line. Expensive context-dependent sub-checks
(pending infix operator, control-flow condition, unattached annotation,
anonymous-function continuation, newline-continuation classification,
declaration assignment, trailing lambda) are supplied as oracle bits; the
label/annotation boundary patterns, the unclosed-delimiter depth scan, the
do-while prefix scan, and the branch ordering/short-circuit structure are
decided here.

Token classes:
- 0: other        1: `@`      2: `for`    3: `while`   4: `do`
- 5: `(`          6: `,`      7: `)`      8: `]`       9: `{`
- 10: `=`         11: labelName token        12: binary operator (except `>`)
- 13: `>`         14: `fun`   15: declaration modifier keyword
- 16: `[`         17: templateExprStart      18: templateExprEnd
- 19: `}`

Each token word is `class + 256 * isBinaryOperator` — the binary-operator flag
is separate because `=`/`.`/`->`/keywords like `catch` count as line-end
continuation operators while carrying their own class meaning elsewhere.

Oracle bits (LSB first):
- 0: endsWithPendingInfixOperator
- 1: endsWithControlFlowCondition
- 2: endsWithUnattachedAnnotation
- 3: isContextualAnonymousFunctionContinuation
- 4: retired (formerly isDoWhileExpressionPrefix; now scanned from token classes)
- 5: continuesExpressionBeforeNewline(nextFirst)
- 6: isDeclarationAssignmentContinuation
- 7: canAcceptTrailingLambda
- 8: allowsContextualAnonymousFunctionContinuation (host parameter)
-/

namespace ParserProofs

/-- One-pass scan facts for the previous statement group. Delimiter depth
    uses the same saturating counter rules as the original scan; the last two
    token words are retained for the line-end checks, and a small state machine
    recognizes the do-while prefix. -/
structure CBPreviousScan where
  last : Nat
  penultimate : Nat
  parens : Nat
  brackets : Nat
  braces : Nat
  templates : Nat
  doWhileState : Nat

def CBPreviousScan.hasUnclosed (scan : CBPreviousScan) : Bool :=
  scan.parens > 0 || scan.brackets > 0 || scan.braces > 0 || scan.templates > 0

def CBPreviousScan.hasDoWhilePrefix (scan : CBPreviousScan) : Bool :=
  scan.doWhileState == 2

def cbStepDoWhileState (state tokenClass : Nat) : Nat :=
  match state with
  | 0 =>
    if tokenClass == 4 then 2
    else if tokenClass == 11 then 1
    else 3
  | 1 => if tokenClass == 1 then 0 else 3
  | _ => state

def cbStepPreviousScan (scan : CBPreviousScan) (token : Nat) : CBPreviousScan :=
  let scan := { scan with
    penultimate := scan.last
    last := token
    doWhileState := cbStepDoWhileState scan.doWhileState (token % 256) }
  match token % 256 with
  | 5 => { scan with parens := scan.parens + 1 }
  | 7 => { scan with parens := scan.parens - 1 }
  | 16 => { scan with brackets := scan.brackets + 1 }
  | 8 => { scan with brackets := scan.brackets - 1 }
  | 9 => { scan with braces := scan.braces + 1 }
  | 19 => { scan with braces := scan.braces - 1 }
  | 17 => { scan with templates := scan.templates + 1 }
  | 18 => { scan with templates := scan.templates - 1 }
  | _ => scan

/-- Depth and token-tail scan for unclosed statement delimiters:
    paren/bracket/brace/template (angle deliberately ignored, matching the host). -/
def cbScanPrevious (prevClasses : List Nat) : CBPreviousScan :=
  prevClasses.foldl cbStepPreviousScan ⟨0, 0, 0, 0, 0, 0, 0⟩

def cbHasUnclosedDelimiter (prevClasses : List Nat) : Bool :=
  (cbScanPrevious prevClasses).hasUnclosed

/-- Whether the previous statement prefix is zero or more `label@` pairs
    followed by `do`. Token words carry operator flags in their high bits, so
    only the low byte is compared by the scan state machine. -/
def cbIsDoWhileExpressionPrefix (prevClasses : List Nat) : Bool :=
  (cbScanPrevious prevClasses).hasDoWhilePrefix

def cbBit (oracle : Nat) (n : Nat) : Bool :=
  (oracle / (2 ^ n)) % 2 == 1

/-- Line-end continuation: the last token is a binary operator other than
    `>` (unless it is part of a trailing `@label` reference), or `(` / `,`. -/
def cbLineEndContinues (prevLast prevPrev : Nat) : Bool :=
  let lastClass := prevLast % 256
  let lastIsBinop := prevLast / 256 == 1
  let endsWithLabelRef := lastClass == 11 && (prevPrev % 256) == 1
  (!endsWithLabelRef && lastIsBinop && lastClass != 13) || lastClass == 5 || lastClass == 6

/-- The boundary combination with the previous-group scan facts supplied by the
    caller. `prevLast`/`prevPrev` are the classes of the last two previous-group
    tokens (0 when absent); `nextFirst`/`nextSecond` the first two next-line
    tokens (0 when absent). -/
def cbDecideWithUnclosed (prevLast prevPrev : Nat) (hasUnclosed isDoWhilePrefix : Bool)
    (nextFirst nextSecond oracle : Nat) : Bool :=
  -- 1. `@label` followed by a loop keyword continues.
  if (prevLast % 256) == 1 && (prevPrev % 256) == 11 && (nextFirst == 2 || nextFirst == 3 || nextFirst == 4) then
    true
  -- 2. Line-end continuation tokens: binary operators except `>`, `(`,
  -- and `,`. Token words carry the operator flag in the high bits.
  else if cbLineEndContinues prevLast prevPrev then
    true
  -- 3. Unclosed delimiters force a merge.
  else if hasUnclosed then
    true
  -- 4. Host-context oracle continuations.
  else if cbBit oracle 0 || cbBit oracle 1 || cbBit oracle 2 then
    true
  -- 5. No next token: no continuation.
  else if nextFirst == 0 then
    false
  -- 6. Contextual anonymous function after `)`.
  else if cbBit oracle 8 && (prevLast % 256) == 7 && (nextFirst == 14 || nextFirst == 15) && cbBit oracle 3 then
    true
  -- 7. do-while prefix.
  else if nextFirst == 3 && isDoWhilePrefix then
    true
  -- 8. A label starting the next line is a hard boundary.
  else if (nextFirst % 256) == 11 && nextSecond == 1 then
    false
  -- 9. Next-line continuation tokens.
  else if cbBit oracle 5 || nextFirst == 6 || nextFirst == 7 || nextFirst == 8 then
    true
  -- 10. Declaration assignment continuation.
  else if (nextFirst % 256) == 10 && cbBit oracle 6 then
    true
  -- 11. Trailing lambda.
  else if nextFirst == 9 && cbBit oracle 7 then
    true
  else
    false

/-- The boundary combination. `prevLast`/`prevPrev` are the classes of the
    last two previous-group tokens (0 when absent); `nextFirst`/`nextSecond`
    the first two next-line tokens (0 when absent). -/
def cbDecide (prevClasses : List Nat) (prevLast prevPrev nextFirst nextSecond oracle : Nat) : Bool :=
  let scan := cbScanPrevious prevClasses
  cbDecideWithUnclosed prevLast prevPrev scan.hasUnclosed scan.hasDoWhilePrefix
    nextFirst nextSecond oracle

end ParserProofs

-- Original module: ParserProofs.ControlFlowBlocks
set_option warningAsError true

namespace ParserProofs.ControlFlowBlocks

inductive FlowKind where
  | other
  | label
  | jump
  | conditionalJump
  | terminal
  | blockMarker
deriving Repr, DecidableEq

structure FlowInstruction where
  kind : FlowKind
  target : Nat
deriving Repr, DecidableEq

def putLabel (entries : List (Nat × Nat)) (label index : Nat) : List (Nat × Nat) :=
  if entries.any (fun entry => entry.1 = label) then
    entries.map (fun entry => if entry.1 = label then (label, index) else entry)
  else
    entries ++ [(label, index)]

def labelEntries (instructions : List FlowInstruction) : List (Nat × Nat) :=
  instructions.zipIdx.foldl (fun entries pair =>
    if pair.1.kind = .label then putLabel entries pair.1.target pair.2 else entries) []

def lookupLabel (entries : List (Nat × Nat)) (label : Nat) : Option Nat :=
  (entries.find? (fun entry => entry.1 = label)).map Prod.snd

def isBranch (kind : FlowKind) : Bool :=
  kind = .jump || kind = .conditionalJump

def startsBlock (kind : FlowKind) : Bool :=
  kind = .label

def stopsLinearFlow (kind : FlowKind) : Bool :=
  kind = .jump || kind = .terminal

def endsFallthrough (kind : FlowKind) : Bool :=
  stopsLinearFlow kind || kind = .conditionalJump

def isLeader (previous current : FlowKind) : Bool :=
  startsBlock current || endsFallthrough previous

def markInstruction (entries : List (Nat × Nat)) (marks : List Bool)
    (instruction : FlowInstruction) (index : Nat) : List Bool :=
  let markedLabel :=
    if startsBlock instruction.kind then marks.set index true else marks
  let markedTarget :=
    if isBranch instruction.kind then
      match lookupLabel entries instruction.target with
      | some targetIndex => markedLabel.set targetIndex true
      | none => markedLabel
    else
      markedLabel
  if endsFallthrough instruction.kind then markedTarget.set (index + 1) true else markedTarget

def leaderMarks (instructions : List FlowInstruction) : List Bool :=
  let entries := labelEntries instructions
  let initial := (List.replicate instructions.length false).set 0 true
  instructions.zipIdx.foldl (fun marks pair => markInstruction entries marks pair.1 pair.2) initial

private def putLabelMap (m : Std.HashMap Nat Nat) (pair : FlowInstruction × Nat) :
    Std.HashMap Nat Nat :=
  if pair.1.kind = .label then m.insert pair.1.target pair.2 else m

private def buildLabelMap (instructions : List FlowInstruction) : Std.HashMap Nat Nat :=
  instructions.zipIdx.foldl putLabelMap {}

private theorem lookupLabel_putLabel (entries : List (Nat × Nat)) (label index k : Nat) :
    lookupLabel (putLabel entries label index) k =
      if label = k then some index else lookupLabel entries k := by
  simp only [putLabel, lookupLabel]
  by_cases hany : entries.any (fun entry => decide (entry.1 = label)) = true
  · simp only [hany, ↓reduceIte]
    induction entries with
    | nil => simp at hany
    | cons entry rest ih =>
      rcases entry with ⟨l, i⟩
      simp only [List.map_cons, List.find?_cons]
      by_cases hll : l = label
      · subst hll
        by_cases hlk : l = k
        · subst hlk; simp
        · simp only [hlk, decide_false, ↓reduceIte]
          by_cases hrest : rest.any (fun entry => decide (entry.1 = l)) = true
          · rw [ih hrest]
            simp [hlk]
          · simp only [List.any_eq_true, not_exists, not_and, decide_eq_true_eq] at hrest
            have hnomap : (rest.map (fun e => if e.1 = l then (l, index) else e)).find? (fun e => decide (e.1 = k)) =
                rest.find? (fun e => decide (e.1 = k)) := by
              clear ih hany hlk
              induction rest with
              | nil => rfl
              | cons e es ihes =>
                have hne : e.1 ≠ l := hrest e (by simp)
                simp only [List.map_cons, hne, ↓reduceIte, List.find?_cons]
                cases hdec : decide (e.1 = k)
                · exact ihes (fun x hx => hrest x (by simp [hx]))
                · rfl
            simp [hnomap]
      · simp only [hll, ↓reduceIte]
        have hrest : rest.any (fun entry => decide (entry.1 = label)) = true := by
          simpa [hll] using hany
        by_cases hlk : l = k
        · subst hlk; simp [Ne.symm hll]
        · simp only [hlk, decide_false]
          exact ih hrest
  · simp only [hany, Bool.false_eq_true, ↓reduceIte]
    simp only [List.any_eq_true, not_exists, not_and, decide_eq_true_eq] at hany
    induction entries with
    | nil =>
      by_cases hlk : label = k <;> simp [hlk]
    | cons entry rest ih =>
      rcases entry with ⟨l, i⟩
      have hne : l ≠ label := hany (l, i) (by simp)
      simp only [List.cons_append, List.find?_cons]
      by_cases hlk : l = k
      · subst hlk
        simp [Ne.symm hne]
      · simp only [hlk, decide_false]
        exact ih (fun x hx => hany x (by simp [hx]))

private theorem buildLabelMap_eq_lookupLabel (pairs : List (FlowInstruction × Nat))
    (m : Std.HashMap Nat Nat) (entries : List (Nat × Nat))
    (hinv : ∀ k, m[k]? = lookupLabel entries k) :
    ∀ k, (pairs.foldl putLabelMap m)[k]? =
      lookupLabel (pairs.foldl (fun es pair =>
        if pair.1.kind = .label then putLabel es pair.1.target pair.2 else es) entries) k := by
  induction pairs generalizing m entries with
  | nil => exact hinv
  | cons pair rest ih =>
    simp only [List.foldl_cons, putLabelMap]
    by_cases hlab : pair.1.kind = .label
    · simp only [hlab, ↓reduceIte]
      apply ih
      intro k
      rw [Std.HashMap.getElem?_insert, lookupLabel_putLabel, hinv k]
      by_cases hk : pair.1.target = k <;> simp [hk]
    · simp only [hlab, ↓reduceIte]
      exact ih m entries hinv

private def markInstructionArr (entries : Std.HashMap Nat Nat) (marks : Array Bool)
    (instruction : FlowInstruction) (index : Nat) : Array Bool :=
  let markedLabel :=
    if startsBlock instruction.kind then marks.setIfInBounds index true else marks
  let markedTarget :=
    if isBranch instruction.kind then
      match entries[instruction.target]? with
      | some targetIndex => markedLabel.setIfInBounds targetIndex true
      | none => markedLabel
    else
      markedLabel
  if endsFallthrough instruction.kind then markedTarget.setIfInBounds (index + 1) true else markedTarget

private theorem toList_setIfInBounds_eq_set (arr : Array Bool) (i : Nat) (v : Bool) :
    (arr.setIfInBounds i v).toList = arr.toList.set i v := by
  by_cases h : i < arr.size
  · simp [Array.setIfInBounds, h]
  · simp [Array.setIfInBounds, h, List.set_eq_of_length_le (by rw [Array.length_toList]; exact Nat.le_of_not_lt h)]

private theorem markInstructionArr_toList (entries : Std.HashMap Nat Nat)
    (listEntries : List (Nat × Nat))
    (hinv : ∀ k, entries[k]? = lookupLabel listEntries k)
    (marks : Array Bool) (instruction : FlowInstruction) (index : Nat) :
    (markInstructionArr entries marks instruction index).toList =
      markInstruction listEntries marks.toList instruction index := by
  simp only [markInstructionArr, markInstruction, hinv]
  have h1 : (if startsBlock instruction.kind = true then marks.setIfInBounds index true else marks).toList =
      (if startsBlock instruction.kind = true then marks.toList.set index true else marks.toList) := by
    split <;> simp
  have h2 : ∀ (a : Array Bool),
      (if isBranch instruction.kind = true then
        match lookupLabel listEntries instruction.target with
        | some targetIndex => a.setIfInBounds targetIndex true
        | none => a
       else a).toList =
      (if isBranch instruction.kind = true then
        match lookupLabel listEntries instruction.target with
        | some targetIndex => a.toList.set targetIndex true
        | none => a.toList
       else a.toList) := by
    intro a
    split
    · cases lookupLabel listEntries instruction.target <;> simp
    · rfl
  have h3 : ∀ (a : Array Bool),
      (if endsFallthrough instruction.kind = true then a.setIfInBounds (index + 1) true else a).toList =
      (if endsFallthrough instruction.kind = true then a.toList.set (index + 1) true else a.toList) := by
    intro a
    split <;> simp
  rw [h3, h2, h1]

private def leaderMarksFast (instructions : List FlowInstruction) : List Bool :=
  let entries := buildLabelMap instructions
  let initial := (Array.replicate instructions.length false).setIfInBounds 0 true
  (instructions.zipIdx.foldl (fun marks pair => markInstructionArr entries marks pair.1 pair.2) initial).toList

@[csimp] private theorem leaderMarks_eq_fast : @leaderMarks = @leaderMarksFast := by
  funext instructions
  symm
  simp only [leaderMarks, leaderMarksFast]
  have hinv : ∀ k, (buildLabelMap instructions)[k]? = lookupLabel (labelEntries instructions) k := by
    exact buildLabelMap_eq_lookupLabel instructions.zipIdx {} [] (by intro k; simp [lookupLabel])
  have hfold : ∀ (pairs : List (FlowInstruction × Nat)) (marks : Array Bool),
      (pairs.foldl (fun m pair => markInstructionArr (buildLabelMap instructions) m pair.1 pair.2) marks).toList =
        pairs.foldl (fun m pair => markInstruction (labelEntries instructions) m pair.1 pair.2) marks.toList := by
    intro pairs
    induction pairs with
    | nil => intro marks; rfl
    | cons pair rest ih =>
      intro marks
      simp only [List.foldl_cons, ih, markInstructionArr_toList _ _ hinv]
  rw [hfold, toList_setIfInBounds_eq_set]
  simp

def assignBlocksAux (instructions : List FlowInstruction) (marks : List Bool)
    (index current : Nat) : List Nat :=
  match instructions with
  | [] => []
  | _ :: rest =>
    let assigned :=
      if index = 0 then 0
      else if marks.getD index false then current + 1
      else current
    assigned :: assignBlocksAux rest marks (index + 1) assigned

def blockAssignments (instructions : List FlowInstruction) : List Nat :=
  assignBlocksAux instructions (leaderMarks instructions) 0 0

private def assignBlocksFastGo (instructions : List FlowInstruction) (marks : List Bool)
    (index current : Nat) (revAcc : List Nat) : List Nat :=
  match instructions with
  | [] => revAcc.reverse
  | _ :: rest =>
    let (mark, nextMarks) := match marks with
      | [] => (false, [])
      | m :: ms => (m, ms)
    let assigned :=
      if index = 0 then 0
      else if mark then current + 1
      else current
    assignBlocksFastGo rest nextMarks (index + 1) assigned (assigned :: revAcc)

private def blockAssignmentsFast (instructions : List FlowInstruction) : List Nat :=
  assignBlocksFastGo instructions (leaderMarks instructions) 0 0 []

private theorem assignBlocksFastGo_eq (instructions : List FlowInstruction) (marks : List Bool)
    (index current : Nat) (revAcc : List Nat) :
    assignBlocksFastGo instructions (marks.drop index) index current revAcc =
      revAcc.reverse ++ assignBlocksAux instructions marks index current := by
  induction instructions generalizing index current revAcc with
  | nil => simp [assignBlocksFastGo, assignBlocksAux]
  | cons _ rest ih =>
    simp only [assignBlocksFastGo, assignBlocksAux]
    by_cases hlt : index < marks.length
    · have hdrop : marks.drop index = marks[index] :: marks.drop (index + 1) :=
        List.drop_eq_getElem_cons hlt
      have hget : marks.getD index false = marks[index] := by
        simp [List.getD_eq_getElem?_getD, hlt]
      rw [hdrop, hget]
      dsimp only
      have h := ih (index + 1)
        (if index = 0 then 0 else if marks[index] then current + 1 else current)
        ((if index = 0 then 0 else if marks[index] then current + 1 else current) :: revAcc)
      simpa [List.reverse_cons, List.append_assoc] using h
    · have hdrop : marks.drop index = [] := List.drop_eq_nil_of_le (by omega)
      have hdrop_next : marks.drop (index + 1) = [] := List.drop_eq_nil_of_le (by omega)
      have hget : marks.getD index false = false := by
        have hnone : marks[index]? = none := List.getElem?_eq_none (by omega)
        simp [List.getD_eq_getElem?_getD, hnone]
      rw [hdrop, hget]
      dsimp only
      have h := ih (index + 1)
        (if index = 0 then 0 else current)
        ((if index = 0 then 0 else current) :: revAcc)
      rw [hdrop_next] at h
      simpa [List.reverse_cons, List.append_assoc] using h

@[csimp] private theorem blockAssignments_eq_fast : @blockAssignments = @blockAssignmentsFast := by
  funext instructions
  symm
  simpa [blockAssignmentsFast, blockAssignments] using
    assignBlocksFastGo_eq instructions (leaderMarks instructions) 0 0 []

def blockCount (assignments : List Nat) : Nat :=
  match assignments.getLast? with
  | some last => last + 1
  | none => 0

def insertUnique (value : Nat) (values : List Nat) : List Nat :=
  if values.contains value then values else values ++ [value]

def dedupePreserve (values : List Nat) : List Nat :=
  values.foldl (fun unique value => insertUnique value unique) []

def successorsFor (entries : List (Nat × Nat)) (assignments : List Nat)
    (instruction : FlowInstruction) (block totalBlocks : Nat) : List Nat :=
  let targeted :=
    match instruction.kind with
    | .jump | .conditionalJump =>
      match lookupLabel entries instruction.target with
      | some targetIndex =>
        if targetIndex < assignments.length then [assignments.getD targetIndex 0] else []
      | none => []
    | _ => []
  let withFallthrough :=
    match instruction.kind with
    | .jump => targeted
    | .conditionalJump =>
      if block + 1 < totalBlocks then targeted ++ [block + 1] else targeted
    | .terminal => []
    | _ =>
      if block + 1 < totalBlocks then [block + 1] else []
  dedupePreserve withFallthrough

def isBlockEnd (assignments : List Nat) (index block : Nat) : Bool :=
  index + 1 = assignments.length || assignments.getD (index + 1) 0 != block

def controlFlowEdges (instructions : List FlowInstruction) : List (Nat × Nat) :=
  let entries := labelEntries instructions
  let assignments := blockAssignments instructions
  let totalBlocks := blockCount assignments
  instructions.zipIdx.foldl (fun edges pair =>
    let block := assignments.getD pair.2 0
    if isBlockEnd assignments pair.2 block then
      edges ++ (successorsFor entries assignments pair.1 block totalBlocks).map (fun successor => (block, successor))
    else
      edges) []

theorem assignBlocksAux_length (instructions : List FlowInstruction) (marks : List Bool)
    (index current : Nat) :
    (assignBlocksAux instructions marks index current).length = instructions.length := by
  induction instructions generalizing index current with
  | nil => simp [assignBlocksAux]
  | cons head tail ih => simp [assignBlocksAux, ih]

theorem block_assignments_length (instructions : List FlowInstruction) :
    (blockAssignments instructions).length = instructions.length := by
  simp [blockAssignments, assignBlocksAux_length]

theorem block_assignments_cover_instructions (instructions : List FlowInstruction) :
    ∀ index, index < instructions.length → (blockAssignments instructions)[index]?.isSome := by
  intro index within
  have lengthEquality := block_assignments_length instructions
  have withinAssigned : index < (blockAssignments instructions).length := by
    simpa [lengthEquality] using within
  apply Option.isSome_iff_exists.mpr
  exact ⟨
    (blockAssignments instructions)[index]'withinAssigned,
    List.getElem?_eq_some_iff.mpr ⟨withinAssigned, rfl⟩
  ⟩


theorem jump_target_included (entries : List (Nat × Nat)) (assignments : List Nat)
    (target targetIndex block totalBlocks : Nat)
    (found : lookupLabel entries target = some targetIndex)
    (valid : targetIndex < assignments.length) :
    assignments.getD targetIndex 0 ∈ successorsFor entries assignments ⟨.jump, target⟩ block totalBlocks := by
  simp [successorsFor, dedupePreserve, insertUnique, found, valid]

theorem jump_without_label_empty (entries : List (Nat × Nat)) (assignments : List Nat)
    (target block totalBlocks : Nat)
    (missing : lookupLabel entries target = none) :
    successorsFor entries assignments ⟨.jump, target⟩ block totalBlocks = [] := by
  simp [successorsFor, dedupePreserve, missing]

theorem conditional_target_included (entries : List (Nat × Nat)) (assignments : List Nat)
    (target targetIndex block totalBlocks : Nat)
    (found : lookupLabel entries target = some targetIndex)
    (valid : targetIndex < assignments.length) :
    assignments.getD targetIndex 0 ∈ successorsFor entries assignments ⟨.conditionalJump, target⟩ block totalBlocks := by
  by_cases fallsThrough : block + 1 < totalBlocks
  · simp [successorsFor, dedupePreserve, insertUnique, found, valid, fallsThrough]
    by_cases same : block + 1 = assignments[targetIndex]
    · simp [same]
    · simp [same]
  · simp [successorsFor, dedupePreserve, insertUnique, found, valid, fallsThrough]

theorem conditional_without_label_only_fallthrough (entries : List (Nat × Nat)) (assignments : List Nat)
    (target block totalBlocks successor : Nat)
    (missing : lookupLabel entries target = none) :
    successor ∈ successorsFor entries assignments ⟨.conditionalJump, target⟩ block totalBlocks → successor = block + 1 := by
  intro membership
  by_cases fallsThrough : block + 1 < totalBlocks
  · simp [successorsFor, dedupePreserve, insertUnique, missing, fallsThrough] at membership
    exact membership
  · simp [successorsFor, dedupePreserve, insertUnique, missing, fallsThrough] at membership

theorem non_branch_successor_is_only_fallthrough (entries : List (Nat × Nat)) (assignments : List Nat)
    (target block totalBlocks successor : Nat) :
    successor ∈ successorsFor entries assignments ⟨.other, target⟩ block totalBlocks → successor = block + 1 := by
  intro membership
  by_cases fallsThrough : block + 1 < totalBlocks
  · simp [successorsFor, dedupePreserve, insertUnique, fallsThrough] at membership
    exact membership
  · simp [successorsFor, dedupePreserve, insertUnique, fallsThrough] at membership

theorem label_successor_is_only_fallthrough (entries : List (Nat × Nat)) (assignments : List Nat)
    (target block totalBlocks successor : Nat) :
    successor ∈ successorsFor entries assignments ⟨.label, target⟩ block totalBlocks → successor = block + 1 := by
  intro membership
  by_cases fallsThrough : block + 1 < totalBlocks
  · simp [successorsFor, dedupePreserve, insertUnique, fallsThrough] at membership
    exact membership
  · simp [successorsFor, dedupePreserve, insertUnique, fallsThrough] at membership

theorem terminal_successors_empty (entries : List (Nat × Nat)) (assignments : List Nat)
    (target block totalBlocks : Nat) :
    successorsFor entries assignments ⟨.terminal, target⟩ block totalBlocks = [] := by
  rfl

end ParserProofs.ControlFlowBlocks

-- Original module: ParserProofs.DoBodyScan
/-
KUU-4834: Lean port of the brace-less `do` body scan in
`appendDoWhileBody` — how many tokens the body consumes before
stopping at a top-level `while`, a statement boundary, or EOF.

Per-token input word packing:
  bits 0-2: depth class (0 none, 1 `(`, 2 `)`, 3 `[`, 4 `]`, 5 `{`, 6 `}`)
  bit 3: `while` keyword
  bit 4: `;` semicolon
  bit 5: shouldStop oracle (shouldStopStatementBefore)
  bit 6: leading newline
  bit 7: split oracle (shouldSplitStatementOnNewline)

Depth state mirrors the CST BracketDepth as used by this loop:
`isTopLevel` is paren == 0 && bracket == 0 && brace == 0.
-/
namespace ParserProofs

structure DBSState where
  paren : Nat
  bracket : Nat
  brace : Nat
  nonEmpty : Bool
deriving Repr, DecidableEq

def DBSState.zero : DBSState := ⟨0, 0, 0, false⟩

def DBSState.atTopLevel (s : DBSState) : Bool :=
  s.paren == 0 && s.bracket == 0 && s.brace == 0

def DBSState.track (s : DBSState) (cls : Nat) : DBSState :=
  match cls with
  | 1 => { s with paren := s.paren + 1 }
  | 2 => { s with paren := s.paren - 1 }
  | 3 => { s with bracket := s.bracket + 1 }
  | 4 => { s with bracket := s.bracket - 1 }
  | 5 => { s with brace := s.brace + 1 }
  | 6 => { s with brace := s.brace - 1 }
  | _ => s

def dbsCls (w : Nat) : Nat := w % 8
def dbsWhile (w : Nat) : Bool := (w / 8) % 2 == 1
def dbsSemi (w : Nat) : Bool := (w / 16) % 2 == 1
def dbsStop (w : Nat) : Bool := (w / 32) % 2 == 1
def dbsNewline (w : Nat) : Bool := (w / 64) % 2 == 1
def dbsSplit (w : Nat) : Bool := (w / 128) % 2 == 1

/-- Scan over the remaining token words. `acc` is the number of tokens
    consumed so far; returns the total consumed when the loop stops. -/
def dbsScanList : List Nat → DBSState → Nat → Nat
  | [], _, acc => acc
  | w :: rest, state, acc =>
    if state.atTopLevel && state.nonEmpty && dbsWhile w then acc
    else if dbsStop w then acc
    else if state.atTopLevel && state.nonEmpty && dbsNewline w && dbsSplit w then acc
    else if dbsSemi w && state.atTopLevel then acc + 1
    else dbsScanList rest { (state.track (dbsCls w)) with nonEmpty := true } (acc + 1)

/-- Entry point: scan a body region and return tokens consumed. -/
def dbsScanBody (words : List Nat) : Nat :=
  dbsScanList words DBSState.zero 0

/-- The scan never consumes more tokens than the input provides. -/
theorem dbsScanList_bounded (l : List Nat) (state : DBSState) (acc : Nat) :
    dbsScanList l state acc ≤ acc + l.length := by
  induction l generalizing state acc with
  | nil => simp [dbsScanList]
  | cons w rest ih =>
    unfold dbsScanList
    have hlen : (w :: rest).length = rest.length + 1 := rfl
    split
    · omega
    · split
      · omega
      · split
        · omega
        · split
          · omega
          · have h := ih { (state.track (dbsCls w)) with nonEmpty := true } (acc + 1)
            omega

theorem dbsScanBody_bounded (words : List Nat) :
    dbsScanBody words ≤ words.length := by
  have h := dbsScanList_bounded words DBSState.zero 0
  simpa [dbsScanBody] using h

end ParserProofs

-- Original module: ParserProofs.DoWhileScan
/-
KUU-4779: Lean port of `findDoWhileConditionKeyword` —
scanning a do-body region for the top-level `while` keyword.

Token classes (input encoding):
  0: other
  1: `while` keyword
  2: `<`          3: `>`
  4: `(`          5: `)`
  6: `[`          7: `]`
  8: `{`          9: `}`
 10: templateExprStart
 11: templateExprEnd

The scan mirrors Swift exactly: depth counters clamp at zero,
`angle` participates in the top-level test, `template` depth is
tested separately, and the very first token can never match
(`sawBodyToken` starts false).
-/
namespace ParserProofs

structure DWSState where
  angle : Nat
  paren : Nat
  bracket : Nat
  brace : Nat
  template : Nat
  sawBody : Bool
deriving Repr, DecidableEq

def DWSState.zero : DWSState := ⟨0, 0, 0, 0, 0, false⟩

def DWSState.track (state : DWSState) (cls : Nat) : DWSState :=
  match cls with
  | 2  => { state with angle := state.angle + 1 }
  | 3  => { state with angle := state.angle - 1 }
  | 4  => { state with paren := state.paren + 1 }
  | 5  => { state with paren := state.paren - 1 }
  | 6  => { state with bracket := state.bracket + 1 }
  | 7  => { state with bracket := state.bracket - 1 }
  | 8  => { state with brace := state.brace + 1 }
  | 9  => { state with brace := state.brace - 1 }
  | 10 => { state with template := state.template + 1 }
  | 11 => { state with template := state.template - 1 }
  | _  => state

def DWSState.atTopLevel (state : DWSState) : Bool :=
  state.angle == 0 && state.paren == 0 && state.bracket == 0 && state.brace == 0

/-- One scan step over the token array. Returns `some idx` when the
    top-level `while` is found at `idx`, `none` when the input ends. -/
def dwsScan (classes : Nat → Nat) (count : Nat) : Nat → DWSState → Nat → Option Nat
  | 0, _, _ => none
  | fuel + 1, state, idx =>
    if idx >= count then none
    else
      let cls := classes idx
      if cls == 1 && state.atTopLevel && state.template == 0 && state.sawBody then
        some idx
      else
        dwsScan classes count fuel { (state.track cls) with sawBody := true } (idx + 1)

/-- Entry point: scan from `startIndex` with fresh depth. -/
def dwsFindWhile (classes : Nat → Nat) (count startIndex : Nat) : Option Nat :=
  dwsScan classes count (count + 1) DWSState.zero startIndex

end ParserProofs

-- Original module: ParserProofs.ExceptionGuard
-- KUU-4923: JVM exception table protection ranges and handler priority.
-- Decides, per handler, whether it becomes an exception-table entry, is
-- dropped as an empty range, or makes the table unresolvable.

namespace ParserProofs

structure ExceptionHandlerInput where
  startPc : Option Nat
  endPc : Option Nat
  handlerPc : Option Nat
  typeIndex : Nat

structure ExceptionTableEntry where
  startPc : Nat
  endPc : Nat
  handlerPc : Nat
  typeIndex : Nat

/-- A handler is unresolvable when any label is missing or its range is inverted. -/
def errored (h : ExceptionHandlerInput) : Bool :=
  match h.startPc, h.endPc, h.handlerPc with
  | some s, some e, some _ => decide (e < s)
  | _, _, _ => true

/-- The entry a handler contributes, if any. Empty ranges contribute nothing. -/
def keepOf (h : ExceptionHandlerInput) : Option ExceptionTableEntry :=
  match h.startPc, h.endPc, h.handlerPc with
  | some s, some e, some hp =>
    if s < e then some ⟨s, e, hp, h.typeIndex⟩ else none
  | _, _, _ => none

/-- The exception table plan: unresolvable when any handler errors, otherwise
    the kept entries in input order, which is the JVM catch-matching priority. -/
def planTable (handlers : List ExceptionHandlerInput) : Option (List ExceptionTableEntry) :=
  if handlers.any errored then none
  else some (handlers.filterMap keepOf)

theorem keepOf_some_range_nonempty (h : ExceptionHandlerInput) (entry : ExceptionTableEntry)
    (hkeep : keepOf h = some entry) : entry.startPc < entry.endPc := by
  simp only [keepOf] at hkeep
  split at hkeep
  · split at hkeep
    · next hlt =>
      simp only [Option.some.injEq] at hkeep
      subst hkeep
      exact hlt
    · simp at hkeep
  · simp at hkeep

theorem planTable_entries_have_nonempty_ranges (handlers : List ExceptionHandlerInput)
    (out : List ExceptionTableEntry) (hplan : planTable handlers = some out)
    (entry : ExceptionTableEntry) (hmem : entry ∈ out) : entry.startPc < entry.endPc := by
  simp only [planTable] at hplan
  split at hplan
  · simp at hplan
  · simp only [Option.some.injEq] at hplan
    subst hplan
    rw [List.mem_filterMap] at hmem
    obtain ⟨h, _, hkeep⟩ := hmem
    exact keepOf_some_range_nonempty h entry hkeep

/-- Kept entries appear in input order, preserving the JVM handler priority. -/
theorem planTable_entries_in_input_order (handlers : List ExceptionHandlerInput)
    (out : List ExceptionTableEntry) (hplan : planTable handlers = some out) :
    out = handlers.filterMap keepOf := by
  simp only [planTable] at hplan
  split at hplan
  · simp at hplan
  · exact (Option.some.inj hplan).symm

/-- The table is unresolvable exactly when some handler is unresolvable. -/
theorem planTable_none_iff_exists_errored (handlers : List ExceptionHandlerInput) :
    planTable handlers = none ↔ handlers.any errored = true := by
  unfold planTable
  split <;> rename_i h
  · constructor
    · intro
      exact h
    · intro
      rfl
  · constructor
    · intro hc
      simp at hc
    · intro hh
      exact absurd hh h

/-- A fully resolved empty range is dropped, not an error. -/
theorem empty_range_is_dropped (s : Nat) (hp : Nat) (t : Nat) :
    keepOf ⟨some s, some s, some hp, t⟩ = none ∧ errored ⟨some s, some s, some hp, t⟩ = false := by
  constructor
  · simp [keepOf]
  · simp [errored]

end ParserProofs

-- Original module: ParserProofs.FinallyCleanupPlan
namespace ParserProofs

def cleanupIndices (scopes : List Bool) (cutoff : Nat) : List Nat :=
  (List.range scopes.length).filter fun i =>
    decide (i ≥ cutoff) && scopes.getD i true == false

theorem cleanup_index_in_range (scopes : List Bool) (cutoff index : Nat)
    (h : index ∈ cleanupIndices scopes cutoff) :
    index < scopes.length := by
  simp [cleanupIndices, List.mem_filter] at h
  exact h.1

theorem cleanup_index_after_destination (scopes : List Bool) (cutoff index : Nat)
    (h : index ∈ cleanupIndices scopes cutoff) :
    index ≥ cutoff := by
  simp [cleanupIndices, List.mem_filter] at h
  exact h.2.1

theorem cleanup_index_is_nonfunction (scopes : List Bool) (cutoff index : Nat)
    (h : index ∈ cleanupIndices scopes cutoff) :
    scopes.getD index true = false := by
  simp [cleanupIndices, List.mem_filter] at h
  exact h.2.2

theorem cleanup_indices_nodup (scopes : List Bool) (cutoff : Nat) :
    (cleanupIndices scopes cutoff).Nodup := by
  exact List.Nodup.sublist List.filter_sublist (List.nodup_range : (List.range scopes.length).Nodup)

theorem cleanup_indices_covers_all_exited (scopes : List Bool) (cutoff index : Nat)
    (hrange : index < scopes.length) (hafter : index ≥ cutoff)
    (hnonfn : scopes.getD index true = false) :
    index ∈ cleanupIndices scopes cutoff := by
  simp only [cleanupIndices, List.mem_filter, List.mem_range, decide_eq_true_eq,
    Bool.and_eq_true, beq_iff_eq]
  exact ⟨hrange, hafter, hnonfn⟩

end ParserProofs

-- Original module: ParserProofs.ForHeaderBoundary
/-!
KUU-4785: Lean port of the `for` header boundary scan.

Token bits: 0 `in`, 1 `(`, 2 `)`, 3 `[`, 4 `]`, 5 `<`, 6 `>`, 7 `>=`, 8 `,`.
Input is the token suffix after any already-consumed loop-variable prefix. The
scan reports the first outer `in` or `)` boundary and every outer comma. AST
construction, type parsing, diagnostics, and expression parsing remain in Swift.
-/
namespace ParserProofs

def fhBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def fhIn (w : Nat) : Bool := fhBit w 0
def fhLParen (w : Nat) : Bool := fhBit w 1
def fhRParen (w : Nat) : Bool := fhBit w 2
def fhLBracket (w : Nat) : Bool := fhBit w 3
def fhRBracket (w : Nat) : Bool := fhBit w 4
def fhLessThan (w : Nat) : Bool := fhBit w 5
def fhGreaterThan (w : Nat) : Bool := fhBit w 6
def fhGreaterOrEqual (w : Nat) : Bool := fhBit w 7
def fhComma (w : Nat) : Bool := fhBit w 8

inductive FHStop where
  | eof
  | inKeyword
  | rparen
deriving DecidableEq, Repr

structure FHScanResult where
  stop : FHStop
  stopOffset : Nat
  commaOffsets : List Nat
deriving DecidableEq, Repr

/-- Scan with signed delimiter depth. A negative depth is intentionally not
    saturated: unmatched closing delimiters must not make a later outer token
    appear nested. -/
def fhScanForHeader : List Nat → Int → Nat → List Nat → FHScanResult
  | [], _, offset, commas =>
    { stop := .eof, stopOffset := offset, commaOffsets := commas.reverse }
  | w :: rest, depth, offset, commas =>
    if fhIn w && depth == 0 then
      { stop := .inKeyword, stopOffset := offset, commaOffsets := commas.reverse }
    else if fhRParen w && depth == 0 then
      { stop := .rparen, stopOffset := offset, commaOffsets := commas.reverse }
    else
      let nextDepth :=
        if fhLParen w || fhLBracket w || fhLessThan w then depth + 1
        else if fhRParen w || fhRBracket w || fhGreaterThan w || fhGreaterOrEqual w then depth - 1
        else depth
      let nextCommas := if fhComma w && depth == 0 then offset :: commas else commas
      fhScanForHeader rest nextDepth (offset + 1) nextCommas

def fhScanForHeaderBoundary (suffix : List Nat) : FHScanResult :=
  fhScanForHeader suffix 0 0 []

theorem fh_empty_stops_at_eof :
    fhScanForHeaderBoundary [] = { stop := .eof, stopOffset := 0, commaOffsets := [] } := by
  decide

theorem fh_nested_in_is_not_outer_boundary :
    fhScanForHeaderBoundary [2 ^ 1, 2 ^ 0, 2 ^ 2, 2 ^ 0] =
      { stop := .inKeyword, stopOffset := 3, commaOffsets := [] } := by
  decide

theorem fh_nested_comma_is_not_reported :
    fhScanForHeaderBoundary [2 ^ 1, 2 ^ 8, 2 ^ 2, 2 ^ 0] =
      { stop := .inKeyword, stopOffset := 3, commaOffsets := [] } := by
  decide

theorem fh_outer_comma_position_is_preserved :
    fhScanForHeaderBoundary [2 ^ 8, 0, 2 ^ 0] =
      { stop := .inKeyword, stopOffset := 2, commaOffsets := [0] } := by
  decide

end ParserProofs

-- Original module: ParserProofs.LoopExitInitialization
-- KUU-4843: the definite-initialization merge at loop exits. A variable is
-- confirmed initialized after the loop only when it is initialized on every
-- reachable exit — normal fall-through, break, and the iteration back-edge
-- alike. The proofs pin that a single uninitialized or absent exit defeats
-- confirmation, and that the empty exit list confirms nothing.

namespace ParserProofs

/-- Per-exit evidence: the variable is present with the same symbol on this
    exit and carries the initialized flag. -/
def exitInitialized (present initialized : Bool) : Bool :=
  present && initialized

/-- The merge decision for one variable: every reachable exit must show the
    variable initialized. Unreachable exits never appear in the list, so the
    empty list — no reachable exit at all — is vacuously all-initialized, and
    the production caller treats it as "no confirmation" by not merging. -/
def confirmedAtExits (exits : List Bool) : Bool :=
  exits.all id

/-- A single uninitialized exit defeats confirmation. -/
theorem uninitialized_exit_defeats (before : List Bool) (after : List Bool) :
    confirmedAtExits (before ++ [false] ++ after) = false := by
  simp [confirmedAtExits]

/-- An exit where the variable is absent (different or missing symbol) is
    encoded as `false` — absence defeats confirmation exactly like an
    uninitialized present variable. -/
theorem absent_exit_defeats :
    exitInitialized false true = false ∧ exitInitialized false false = false := by
  simp [exitInitialized]

/-- All-initialized exits confirm. -/
theorem all_initialized_confirms (exits : List Bool) (h : ∀ e ∈ exits, e = true) :
    confirmedAtExits exits = true := by
  simp only [confirmedAtExits, List.all_eq_true]
  intro e hmem
  exact h e hmem

/-- The empty exit list is vacuously confirming at this level — the
    reachability handling lives in the caller, which never merges without
    exits. The decision itself is total. -/
theorem empty_exits_vacuous :
    confirmedAtExits [] = true := rfl

/-- The cons rule: a variable is confirmed exactly when the first exit shows
    it initialized AND the rest confirm. -/
theorem cons_rule (head : Bool) (tail : List Bool) :
    confirmedAtExits (head :: tail) = (head && confirmedAtExits tail) := by
  cases head <;> simp [confirmedAtExits]

/-- The decision is conservative in the exits: if the remaining exits already
    defeat confirmation, adding more exits cannot restore it. -/
theorem tail_defeats_whole (head : Bool) (tail : List Bool)
    (h : confirmedAtExits tail = false) :
    confirmedAtExits (head :: tail) = false := by
  rw [cons_rule, h]
  cases head <;> simp

end ParserProofs

-- Original module: ParserProofs.TailScan
/-
KUU-4774: Lean port of the branch, stop, newline-continuation, and
progress decisions in `KotlinParser.parseTail`.

The Swift parser still owns token consumption, recursive block parsing, CST
node construction, and diagnostics.  This module composes the existing Lean
lookahead verdicts (encoded here as oracle bits) with the small amount of
tail-scan state needed to choose the next control-flow action.

Token bits (word 1):
  0 `@`, 1 `=`, 2 `:`, 3 `by`, 4 `this`, 5 `companion`, 6 `object`,
  7 `{`, 8 `;`, 9 `where`, 10 leading newline, 11 `.`, 12 `?.`,
  13 `try`, 14 eof
The same encoding is used for the next token (word 2); only the fields
needed by a given mode are meaningful.

State bits (word 3):
  0 inBlock, 1 allowsDeclarationAssignment, 2 allowsClassHeaderColon,
  3 allowsClassDelegation, 4 allowsWhereClauseContinuation,
  5 allowsFunctionWhereClause, 6 allowsPropertyDelegation,
  7 allowsDeclaredTypeColon, 8 stopsAtFunctionDelegation,
  9 sawAssignment, 10 sawSupertypeColon, 11 sawByKeyword,
  12 sawTryKeyword, 13 functionTypeNameAfterAnnotation,
  14 childrenNonEmpty, 15 progress, 16 atTopLevel, 17 angleZero,
  18 lastConsumedDot, 19 lastConsumedQuestionDot, 20 lastConsumedObject,
  21 expectsTypeName, 22 canStartTypeName, 23 annotationComplete,
  24 postConsumeStillGrouped

Oracle bits (word 4), all produced by existing Lean parser decisions:
  0 explicitBackingFieldStart, 1 continuesAfterPreviousToken,
  2 endsWithPendingInfixOperator, 3 endsWithControlFlowCondition,
  4 shouldStopStatementBefore, 5 objectExpressionStart,
  6 genuineDeclarationBoundary, 7 startsGenuineDeclaration,
  8 delegateBraceContinues, 9 continuesExpressionAfterConsumedToken,
  10 continuesExpressionBeforeNextToken, 11 consumedTokensEndWithContextClause,
  12 anonymousFunctionExpressionStart
-/
namespace ParserProofs

inductive PTSAction where
  | none
  | break
  | stopUnexpectedBy
  | consumeFunctionAnnotation
  | consumeGenericAnnotation
  | consumeDelegateBrace
  | parseInnerBlock
  | parseOuterBlock
  | consumeToken
  | continue
  | returnImmediately
  | forceConsume
deriving Repr, DecidableEq

def ptsEncodeAction : PTSAction → Nat
  | .none => 0
  | .break => 1
  | .stopUnexpectedBy => 2
  | .consumeFunctionAnnotation => 3
  | .consumeGenericAnnotation => 4
  | .consumeDelegateBrace => 5
  | .parseInnerBlock => 6
  | .parseOuterBlock => 7
  | .consumeToken => 8
  | .continue => 9
  | .returnImmediately => 10
  | .forceConsume => 11

structure PTSInput where
  tokAt : Bool := false
  tokAssign : Bool := false
  tokColon : Bool := false
  tokBy : Bool := false
  tokThis : Bool := false
  tokCompanion : Bool := false
  tokObject : Bool := false
  tokLBrace : Bool := false
  tokSemicolon : Bool := false
  tokWhere : Bool := false
  tokLeadingNewline : Bool := false
  nextObject : Bool := false
  nextAssign : Bool := false
  nextColon : Bool := false
  nextBy : Bool := false
  nextWhere : Bool := false
  nextLeadingNewline : Bool := false
  inBlock : Bool := false
  allowDeclarationAssignment : Bool := false
  allowClassHeaderColon : Bool := false
  allowClassDelegation : Bool := false
  allowWhereClauseContinuation : Bool := false
  allowFunctionWhereClause : Bool := false
  allowPropertyDelegation : Bool := false
  allowDeclaredTypeColon : Bool := false
  stopsAtFunctionDelegation : Bool := false
  sawAssignment : Bool := false
  sawSupertypeColon : Bool := false
  sawByKeyword : Bool := false
  functionTypeNameAfterAnnotation : Bool := false
  childrenNonEmpty : Bool := false
  progress : Bool := false
  atTopLevel : Bool := false
  angleZero : Bool := false
  lastConsumedDot : Bool := false
  lastConsumedQuestionDot : Bool := false
  lastConsumedObject : Bool := false
  expectsTypeName : Bool := false
  canStartTypeName : Bool := false
  annotationComplete : Bool := false
  postConsumeStillGrouped : Bool := false
  explicitBackingFieldStart : Bool := false
  continuesAfterPreviousToken : Bool := false
  endsWithPendingInfix : Bool := false
  endsWithControlFlowCondition : Bool := false
  shouldStop : Bool := false
  objectExpressionStart : Bool := false
  genuineDeclarationBoundary : Bool := false
  startsGenuineDeclaration : Bool := false
  delegateBraceContinues : Bool := false
  continuesAfterConsumed : Bool := false
  continuesBeforeNext : Bool := false
  consumedContextClause : Bool := false
  anonymousFunctionStart : Bool := false
deriving Repr, DecidableEq

def ptsBackingFieldStop (i : PTSInput) : Bool :=
  i.allowPropertyDelegation && i.atTopLevel && i.angleZero &&
    !i.sawAssignment && i.explicitBackingFieldStart &&
    !i.lastConsumedDot && !i.lastConsumedQuestionDot

def ptsFunctionAnnotation (i : PTSInput) : Bool :=
  i.stopsAtFunctionDelegation && i.atTopLevel && !i.sawAssignment &&
    i.tokAt && i.expectsTypeName && i.annotationComplete

def ptsCompanionBoundary (i : PTSInput) : Bool :=
  i.stopsAtFunctionDelegation && i.atTopLevel && !i.sawAssignment &&
    !i.expectsTypeName && i.tokCompanion && i.nextObject

def ptsUnexpectedBy (i : PTSInput) : Bool :=
  i.stopsAtFunctionDelegation && i.atTopLevel && !i.sawAssignment &&
    i.tokBy && !i.canStartTypeName

def ptsThisNewlineStop (i : PTSInput) : Bool :=
  !i.inBlock && i.childrenNonEmpty && i.atTopLevel &&
    i.tokLeadingNewline && i.tokThis &&
    !i.continuesAfterPreviousToken &&
    !i.endsWithPendingInfix && !i.endsWithControlFlowCondition

def ptsDeclarationBoundaryStop (i : PTSInput) : Bool :=
  i.atTopLevel && i.shouldStop && !i.objectExpressionStart &&
    i.genuineDeclarationBoundary

def ptsGenericAnnotation (i : PTSInput) : Bool :=
  i.atTopLevel && i.tokAt && !i.startsGenuineDeclaration &&
    i.annotationComplete

def ptsDelegateBrace (i : PTSInput) : Bool :=
  i.tokLBrace && i.atTopLevel &&
    ((i.allowClassDelegation && i.sawSupertypeColon) ||
      (i.allowPropertyDelegation && i.sawAssignment)) &&
    i.delegateBraceContinues

def ptsInnerBlock (i : PTSInput) : Bool :=
  i.tokLBrace && i.inBlock && i.atTopLevel

def ptsOuterBlock (i : PTSInput) : Bool :=
  i.tokLBrace && i.atTopLevel

/-- Ordered pre-consumption decision.  This is the branch priority used by
    `parseTail`: explicit backing fields and function-signature boundaries
    win before generic declaration-boundary and brace handling. -/
def ptsPreAction (i : PTSInput) : PTSAction :=
  if ptsBackingFieldStop i then .break
  else if ptsFunctionAnnotation i then .consumeFunctionAnnotation
  else if ptsCompanionBoundary i then .returnImmediately
  else if ptsUnexpectedBy i then .stopUnexpectedBy
  else if ptsThisNewlineStop i then .break
  else if ptsDeclarationBoundaryStop i then .break
  else if ptsGenericAnnotation i then .consumeGenericAnnotation
  else if ptsDelegateBrace i then .consumeDelegateBrace
  else if ptsInnerBlock i then .parseInnerBlock
  else if ptsOuterBlock i then .parseOuterBlock
  else .consumeToken

def ptsConsumedTokenContinues (i : PTSInput) : Bool :=
  i.continuesAfterConsumed ||
    (i.allowFunctionWhereClause && !i.sawAssignment && i.tokWhere)

def ptsNextTokenContinues (i : PTSInput) : Bool :=
  i.continuesBeforeNext ||
    (i.allowDeclarationAssignment && !i.sawAssignment && i.nextAssign) ||
    (i.allowPropertyDelegation && !i.sawAssignment && i.nextBy) ||
    (i.allowFunctionWhereClause && !i.sawAssignment && i.nextWhere) ||
    (i.allowClassHeaderColon && i.nextColon) ||
    (i.allowDeclaredTypeColon && !i.sawAssignment &&
      (!i.sawByKeyword || i.lastConsumedObject) && i.nextColon) ||
    (i.allowClassDelegation && i.sawSupertypeColon && i.nextBy) ||
    (i.allowWhereClauseContinuation && i.nextWhere) ||
    i.endsWithPendingInfix || i.endsWithControlFlowCondition

def ptsContextFunctionContinues (i : PTSInput) : Bool :=
  i.consumedContextClause && i.anonymousFunctionStart

/-- Post-consumption decision.  Newline continuation deliberately gives the
    consumed token priority over the next token, and both expression
    continuations priority over the context-clause/anonymous-function case. -/
def ptsPostAction (i : PTSInput) : PTSAction :=
  if i.tokSemicolon && i.atTopLevel then .break
  else if !i.inBlock && i.nextLeadingNewline then
    if i.postConsumeStillGrouped then .continue
    else if ptsConsumedTokenContinues i then
      if i.startsGenuineDeclaration && !i.objectExpressionStart then .break
      else .continue
    else if ptsNextTokenContinues i then .continue
    else if ptsContextFunctionContinues i then .continue
    else .break
  else .continue

/-- End-of-loop progress decision.  A completely unproductive scan consumes
    one token unless the current token is already a statement stop. -/
def ptsFinalAction (i : PTSInput) : PTSAction :=
  if !i.progress && !i.shouldStop then .forceConsume else .none

/-- Actions whose contract consumes input or a parsed block. -/
def ptsActionMakesProgress : PTSAction → Bool
  | .consumeFunctionAnnotation => true
  | .consumeGenericAnnotation => true
  | .consumeDelegateBrace => true
  | .parseInnerBlock => true
  | .parseOuterBlock => true
  | .consumeToken => true
  | .forceConsume => true
  | _ => false

theorem pts_pre_backing_priority (i : PTSInput) (h : ptsBackingFieldStop i) :
    ptsPreAction i = .break := by
  simp [ptsPreAction, h]

theorem pts_pre_function_annotation_priority (i : PTSInput)
    (h0 : ¬ptsBackingFieldStop i) (h1 : ptsFunctionAnnotation i) :
    ptsPreAction i = .consumeFunctionAnnotation := by
  simp [ptsPreAction, h0, h1]

theorem pts_pre_declaration_boundary_stop (i : PTSInput)
    (h0 : ¬ptsBackingFieldStop i)
    (h1 : ¬ptsFunctionAnnotation i)
    (h2 : ¬ptsCompanionBoundary i)
    (h3 : ¬ptsUnexpectedBy i)
    (h4 : ¬ptsThisNewlineStop i)
    (h5 : ptsDeclarationBoundaryStop i) :
    ptsPreAction i = .break := by
  simp [ptsPreAction, h0, h1, h2, h3, h4, h5]

theorem pts_pre_delegate_brace_before_block (i : PTSInput)
    (h0 : ¬ptsBackingFieldStop i)
    (h1 : ¬ptsFunctionAnnotation i)
    (h2 : ¬ptsCompanionBoundary i)
    (h3 : ¬ptsUnexpectedBy i)
    (h4 : ¬ptsThisNewlineStop i)
    (h5 : ¬ptsDeclarationBoundaryStop i)
    (h6 : ¬ptsGenericAnnotation i)
    (h7 : ptsDelegateBrace i) :
    ptsPreAction i = .consumeDelegateBrace := by
  simp [ptsPreAction, h0, h1, h2, h3, h4, h5, h6, h7]

theorem pts_pre_block_priority (i : PTSInput)
    (h0 : ¬ptsBackingFieldStop i)
    (h1 : ¬ptsFunctionAnnotation i)
    (h2 : ¬ptsCompanionBoundary i)
    (h3 : ¬ptsUnexpectedBy i)
    (h4 : ¬ptsThisNewlineStop i)
    (h5 : ¬ptsDeclarationBoundaryStop i)
    (h6 : ¬ptsGenericAnnotation i)
    (h7 : ¬ptsDelegateBrace i)
    (h8 : ptsInnerBlock i) :
    ptsPreAction i = .parseInnerBlock := by
  simp [ptsPreAction, h0, h1, h2, h3, h4, h5, h6, h7, h8]

theorem pts_pre_default_consumes (i : PTSInput)
    (h0 : ¬ptsBackingFieldStop i)
    (h1 : ¬ptsFunctionAnnotation i)
    (h2 : ¬ptsCompanionBoundary i)
    (h3 : ¬ptsUnexpectedBy i)
    (h4 : ¬ptsThisNewlineStop i)
    (h5 : ¬ptsDeclarationBoundaryStop i)
    (h6 : ¬ptsGenericAnnotation i)
    (h7 : ¬ptsDelegateBrace i)
    (h8 : ¬ptsInnerBlock i)
    (h9 : ¬ptsOuterBlock i) :
    ptsPreAction i = .consumeToken := by
  simp [ptsPreAction, h0, h1, h2, h3, h4, h5, h6, h7, h8, h9]

/-- The default pre-loop action consumes one token, so a non-stopping scan
    always makes progress. -/
theorem pts_pre_default_progress (i : PTSInput)
    (h : ptsPreAction i = .consumeToken) :
    ptsActionMakesProgress (ptsPreAction i) := by
  simp [h, ptsActionMakesProgress]

/-- Block actions consume at least the opening brace through the recursive
    Swift parser, so they also satisfy the loop-progress contract. -/
theorem pts_pre_block_progress (i : PTSInput) :
    ptsPreAction i = .parseInnerBlock → ptsActionMakesProgress (ptsPreAction i) := by
  intro h
  simp [h, ptsActionMakesProgress]

theorem pts_post_semicolon_stops (i : PTSInput)
    (hsemi : i.tokSemicolon) (htop : i.atTopLevel) :
    ptsPostAction i = .break := by
  simp [ptsPostAction, hsemi, htop]

theorem pts_post_grouped_newline_continues (i : PTSInput)
    (hsemi : ¬(i.tokSemicolon && i.atTopLevel))
    (hin : ¬i.inBlock) (hnl : i.nextLeadingNewline) (hgroup : i.postConsumeStillGrouped) :
    ptsPostAction i = .continue := by
  simp [ptsPostAction, hsemi, hin, hnl, hgroup]

theorem pts_post_consumed_continuation_priority (i : PTSInput)
    (hsemi : ¬(i.tokSemicolon && i.atTopLevel))
    (hin : ¬i.inBlock) (hnl : i.nextLeadingNewline)
    (hgroup : ¬i.postConsumeStillGrouped)
    (hcont : ptsConsumedTokenContinues i)
    (hdecl : ¬(i.startsGenuineDeclaration && !i.objectExpressionStart)) :
    ptsPostAction i = .continue := by
  simp [ptsPostAction, hsemi, hin, hnl, hgroup, hcont, hdecl]

theorem pts_post_consumed_continuation_declaration_stops (i : PTSInput)
    (hsemi : ¬(i.tokSemicolon && i.atTopLevel))
    (hin : ¬i.inBlock) (hnl : i.nextLeadingNewline)
    (hgroup : ¬i.postConsumeStillGrouped)
    (hcont : ptsConsumedTokenContinues i)
    (hdecl : i.startsGenuineDeclaration && !i.objectExpressionStart) :
    ptsPostAction i = .break := by
  simp [ptsPostAction, hsemi, hin, hnl, hgroup, hcont, hdecl]

theorem pts_post_next_token_continuation (i : PTSInput)
    (hsemi : ¬(i.tokSemicolon && i.atTopLevel))
    (hin : ¬i.inBlock) (hnl : i.nextLeadingNewline)
    (hgroup : ¬i.postConsumeStillGrouped)
    (hconsumed : ¬ptsConsumedTokenContinues i)
    (hnext : ptsNextTokenContinues i) :
    ptsPostAction i = .continue := by
  simp [ptsPostAction, hsemi, hin, hnl, hgroup, hconsumed, hnext]

theorem pts_post_hard_newline_stops (i : PTSInput)
    (hsemi : ¬(i.tokSemicolon && i.atTopLevel))
    (hin : ¬i.inBlock) (hnl : i.nextLeadingNewline)
    (hgroup : ¬i.postConsumeStillGrouped)
    (hconsumed : ¬ptsConsumedTokenContinues i)
    (hnext : ¬ptsNextTokenContinues i)
    (hcontext : ¬ptsContextFunctionContinues i) :
    ptsPostAction i = .break := by
  simp [ptsPostAction, hsemi, hin, hnl, hgroup, hconsumed, hnext, hcontext]

theorem pts_final_force_only_without_progress (i : PTSInput) :
    ptsFinalAction i = .forceConsume ↔ !i.progress && !i.shouldStop := by
  unfold ptsFinalAction
  split <;> simp_all

theorem pts_final_progress_is_noop (i : PTSInput) (h : i.progress) :
    ptsFinalAction i = .none := by
  simp [ptsFinalAction, h]

/-- Decode the FFI bit packing into the structured decision input. -/
def ptsBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def ptsDecodeInput (token next state oracle : Nat) : PTSInput := {
  tokAt := ptsBit token 0
  tokAssign := ptsBit token 1
  tokColon := ptsBit token 2
  tokBy := ptsBit token 3
  tokThis := ptsBit token 4
  tokCompanion := ptsBit token 5
  tokObject := ptsBit token 6
  tokLBrace := ptsBit token 7
  tokSemicolon := ptsBit token 8
  tokWhere := ptsBit token 9
  tokLeadingNewline := ptsBit token 10
  nextObject := ptsBit next 6
  nextAssign := ptsBit next 1
  nextColon := ptsBit next 2
  nextBy := ptsBit next 3
  nextWhere := ptsBit next 9
  nextLeadingNewline := ptsBit next 10
  inBlock := ptsBit state 0
  allowDeclarationAssignment := ptsBit state 1
  allowClassHeaderColon := ptsBit state 2
  allowClassDelegation := ptsBit state 3
  allowWhereClauseContinuation := ptsBit state 4
  allowFunctionWhereClause := ptsBit state 5
  allowPropertyDelegation := ptsBit state 6
  allowDeclaredTypeColon := ptsBit state 7
  stopsAtFunctionDelegation := ptsBit state 8
  sawAssignment := ptsBit state 9
  sawSupertypeColon := ptsBit state 10
  sawByKeyword := ptsBit state 11
  functionTypeNameAfterAnnotation := ptsBit state 13
  childrenNonEmpty := ptsBit state 14
  progress := ptsBit state 15
  atTopLevel := ptsBit state 16
  angleZero := ptsBit state 17
  lastConsumedDot := ptsBit state 18
  lastConsumedQuestionDot := ptsBit state 19
  lastConsumedObject := ptsBit state 20
  expectsTypeName := ptsBit state 21
  canStartTypeName := ptsBit state 22
  annotationComplete := ptsBit state 23
  postConsumeStillGrouped := ptsBit state 24
  explicitBackingFieldStart := ptsBit oracle 0
  continuesAfterPreviousToken := ptsBit oracle 1
  endsWithPendingInfix := ptsBit oracle 2
  endsWithControlFlowCondition := ptsBit oracle 3
  shouldStop := ptsBit oracle 4
  objectExpressionStart := ptsBit oracle 5
  genuineDeclarationBoundary := ptsBit oracle 6
  startsGenuineDeclaration := ptsBit oracle 7
  delegateBraceContinues := ptsBit oracle 8
  continuesAfterConsumed := ptsBit oracle 9
  continuesBeforeNext := ptsBit oracle 10
  consumedContextClause := ptsBit oracle 11
  anonymousFunctionStart := ptsBit oracle 12
}

def ptsDecision (mode : Nat) (input : PTSInput) : PTSAction :=
  match mode with
  | 0 => ptsPreAction input
  | 1 => ptsPostAction input
  | 2 => ptsFinalAction input
  | _ => .none

theorem pts_decode_zero_is_default (token next oracle : Nat) :
    (ptsDecodeInput token next 0 oracle).inBlock = false := by
  rfl

end ParserProofs

-- Original module: ParserProofs.ThrownChannelPlan
namespace ParserProofs.ThrownChannelPlan

inductive Plan where
  | missingSlot
  | storeResult
  | storeCopyTarget
  | branchOnNonzero
  deriving DecidableEq

def plan (hasSlot hasResult hasCopyTarget : Bool) : Plan :=
  if !hasSlot then .missingSlot
  else if !hasResult then .branchOnNonzero
  else if hasCopyTarget then .storeCopyTarget
  else .storeResult

theorem missing_slot_iff (hasSlot hasResult hasCopyTarget : Bool) :
    plan hasSlot hasResult hasCopyTarget = .missingSlot ↔ hasSlot = false := by
  cases hasSlot <;> cases hasResult <;> cases hasCopyTarget <;> decide

theorem store_result_iff (hasSlot hasResult hasCopyTarget : Bool) :
    plan hasSlot hasResult hasCopyTarget = .storeResult ↔
      hasSlot = true ∧ hasResult = true ∧ hasCopyTarget = false := by
  cases hasSlot <;> cases hasResult <;> cases hasCopyTarget <;> decide

theorem store_copy_target_iff (hasSlot hasResult hasCopyTarget : Bool) :
    plan hasSlot hasResult hasCopyTarget = .storeCopyTarget ↔
      hasSlot = true ∧ hasResult = true ∧ hasCopyTarget = true := by
  cases hasSlot <;> cases hasResult <;> cases hasCopyTarget <;> decide

theorem branch_iff (hasSlot hasResult hasCopyTarget : Bool) :
    plan hasSlot hasResult hasCopyTarget = .branchOnNonzero ↔
      hasSlot = true ∧ hasResult = false := by
  cases hasSlot <;> cases hasResult <;> cases hasCopyTarget <;> decide

inductive Edge where
  | normal
  | thrown
  deriving DecidableEq

/-- The operand is the raw word loaded from the throw slot. -/
def outgoingEdge (route : Plan) (thrownWord : UInt64) : Option Edge :=
  match route with
  | .branchOnNonzero => some (if thrownWord = 0 then .normal else .thrown)
  | _ => none

theorem normal_edge_iff (route : Plan) (thrownWord : UInt64) :
    outgoingEdge route thrownWord = some .normal ↔
      route = .branchOnNonzero ∧ thrownWord = 0 := by
  cases route <;> by_cases h : thrownWord = 0 <;> simp [outgoingEdge, h]

theorem thrown_edge_iff (route : Plan) (thrownWord : UInt64) :
    outgoingEdge route thrownWord = some .thrown ↔
      route = .branchOnNonzero ∧ thrownWord ≠ 0 := by
  cases route <;> by_cases h : thrownWord = 0 <;> simp [outgoingEdge, h]

end ParserProofs.ThrownChannelPlan

-- Original module: ParserProofs.TrailingLambdaAcceptance
/-
KUU-4775: Lean port of `BuildASTPhase.canAcceptTrailingLambda`.

Per-token input bits:
  0 `(`, 1 `)`, 2 `[`, 3 `]`, 4 `{`, 5 `}`, 6 `<`, 7 `>`,
  8 identifier-like (identifier, backticked identifier, or soft keyword),
  9 `val`, 10 `var`, 11 `object`, 12 `fun`, 13 `class`, 14 `interface`,
  15 `try`, 16 `do`, 17 `when`, 18 `suspend`, 19 soft keyword `init`

The scans mirror the previous Swift implementation: forward depth is the
bracket/brace/paren part of BracketDepth, while call suffixes and named type
arguments are recognized by scanning backward with saturating depth.
-/
namespace ParserProofs

def tlaBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def tlaLParen (w : Nat) : Bool := tlaBit w 0
def tlaRParen (w : Nat) : Bool := tlaBit w 1
def tlaLBracket (w : Nat) : Bool := tlaBit w 2
def tlaRBracket (w : Nat) : Bool := tlaBit w 3
def tlaLBrace (w : Nat) : Bool := tlaBit w 4
def tlaRBrace (w : Nat) : Bool := tlaBit w 5
def tlaLessThan (w : Nat) : Bool := tlaBit w 6
def tlaGreaterThan (w : Nat) : Bool := tlaBit w 7
def tlaIdentifierLike (w : Nat) : Bool := tlaBit w 8
def tlaVal (w : Nat) : Bool := tlaBit w 9
def tlaVar (w : Nat) : Bool := tlaBit w 10
def tlaObject (w : Nat) : Bool := tlaBit w 11
def tlaFun (w : Nat) : Bool := tlaBit w 12
def tlaClass (w : Nat) : Bool := tlaBit w 13
def tlaInterface (w : Nat) : Bool := tlaBit w 14
def tlaTry (w : Nat) : Bool := tlaBit w 15
def tlaDo (w : Nat) : Bool := tlaBit w 16
def tlaWhen (w : Nat) : Bool := tlaBit w 17
def tlaSuspend (w : Nat) : Bool := tlaBit w 18
def tlaInit (w : Nat) : Bool := tlaBit w 19

structure TLAForwardState where
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  sawLocalProperty : Bool := false
  awaitsObjectBody : Bool := false
  awaitsBracedBody : Bool := false
deriving Repr, DecidableEq

def TLAForwardState.atTopLevel (s : TLAForwardState) : Bool :=
  s.paren == 0 && s.bracket == 0 && s.brace == 0

def TLAForwardState.trackDepth (s : TLAForwardState) (w : Nat) : TLAForwardState :=
  let s := if tlaLParen w then { s with paren := s.paren + 1 } else s
  let s := if tlaRParen w then { s with paren := s.paren - 1 } else s
  let s := if tlaLBracket w then { s with bracket := s.bracket + 1 } else s
  let s := if tlaRBracket w then { s with bracket := s.bracket - 1 } else s
  let s := if tlaLBrace w then { s with brace := s.brace + 1 } else s
  if tlaRBrace w then { s with brace := s.brace - 1 } else s

def TLAForwardState.note (s : TLAForwardState) (w : Nat) : TLAForwardState :=
  let topLevel := s.atTopLevel
  let s := if topLevel && (tlaVal w || tlaVar w) then { s with sawLocalProperty := true } else s
  let s :=
    if topLevel && tlaObject w then { s with awaitsObjectBody := true }
    else if topLevel && tlaLBrace w then { s with awaitsObjectBody := false }
    else s
  let s :=
    if topLevel && (tlaFun w || tlaObject w || tlaClass w || tlaInterface w) then
      { s with awaitsBracedBody := true }
    else if topLevel && tlaLBrace w then
      { s with awaitsBracedBody := false }
    else s
  s.trackDepth w

def tlaForwardScan : List Nat → TLAForwardState → TLAForwardState
  | [], s => s
  | w :: rest, s => tlaForwardScan rest (s.note w)

def tlaForward (words : List Nat) : TLAForwardState :=
  tlaForwardScan words {}

def tlaLocalPropertyEndingWithName (words : List Nat) : Bool :=
  let state := tlaForward words
  match words.getLast? with
  | some last =>
    state.sawLocalProperty && !state.awaitsObjectBody && tlaIdentifierLike last
  | none => false

def tlaPendingBracedBodyHeader (words : List Nat) : Bool :=
  (tlaForward words).awaitsBracedBody

def tlaCallReceiverPrefix (w : Nat) : Bool :=
  tlaIdentifierLike w || tlaRParen w || tlaRBracket w || tlaRBrace w || tlaGreaterThan w

/-- Input is reversed, so the token preceding a candidate opening paren is the
    next list element. -/
def tlaCallSuffixRev : List Nat → Nat → Bool
  | [], _ => false
  | w :: rest, depth =>
    let nextDepth :=
      if tlaRParen w then depth + 1
      else if tlaLParen w then depth - 1
      else depth
    if tlaLParen w && nextDepth == 0 then
      match rest with
      | previous :: _ => tlaCallReceiverPrefix previous
      | [] => false
    else
      tlaCallSuffixRev rest nextDepth

def tlaEndsWithCallArgumentList (words : List Nat) : Bool :=
  tlaCallSuffixRev words.reverse 0

def tlaTypeArgumentReceiverPrefix (w : Nat) : Bool :=
  tlaIdentifierLike w || tlaGreaterThan w

/-- Input is reversed, matching the backward Swift scan. -/
def tlaTypeArgumentsRev : List Nat → Nat → Bool
  | [], _ => false
  | w :: rest, depth =>
    let nextDepth :=
      if tlaGreaterThan w then depth + 1
      else if tlaLessThan w then depth - 1
      else depth
    if tlaLessThan w && nextDepth == 0 then
      match rest with
      | previous :: _ => tlaTypeArgumentReceiverPrefix previous
      | [] => false
    else
      tlaTypeArgumentsRev rest nextDepth

def tlaEndsWithNameTypeArguments (words : List Nat) : Bool :=
  tlaTypeArgumentsRev words.reverse 0

def tlaDirectTrailingKeyword (w : Nat) : Bool :=
  tlaTry w || tlaDo w || tlaWhen w || tlaSuspend w || tlaInit w

def tlaAccept (words : List Nat) : Bool :=
  if tlaLocalPropertyEndingWithName words then false
  else match words.getLast? with
  | none => false
  | some last =>
    if tlaPendingBracedBodyHeader words then true
    else if tlaRParen last then tlaEndsWithCallArgumentList words
    else if tlaGreaterThan last then tlaEndsWithNameTypeArguments words
    else tlaDirectTrailingKeyword last

theorem tla_empty_rejected : tlaAccept [] = false := by
  simp [tlaAccept]

theorem tla_local_property_priority (words : List Nat)
    (h : tlaLocalPropertyEndingWithName words) :
    tlaAccept words = false := by
  simp [tlaAccept, h]

theorem tla_pending_header_accepts (words : List Nat) (last : Nat)
    (hlocal : ¬tlaLocalPropertyEndingWithName words)
    (hlast : words.getLast? = some last)
    (hpending : tlaPendingBracedBodyHeader words) :
    tlaAccept words = true := by
  simp [tlaAccept, hlocal, hlast, hpending]

theorem tla_direct_keyword_accepts (words : List Nat) (last : Nat)
    (hlocal : ¬tlaLocalPropertyEndingWithName words)
    (hlast : words.getLast? = some last)
    (hpending : ¬tlaPendingBracedBodyHeader words)
    (hrparen : ¬tlaRParen last)
    (hgreater : ¬tlaGreaterThan last)
    (hkeyword : tlaDirectTrailingKeyword last) :
    tlaAccept words = true := by
  simp [tlaAccept, hlocal, hlast, hpending, hrparen, hgreater, hkeyword]

end ParserProofs

-- Original module: ParserProofs.TryHandlerDecision
/-!
# Try handler acceptance decision (KUU-4792)

Models the handler acceptance conditions of `parseTryExpression` in
`BuildASTPhase+ExpressionParserControlFlow.swift`: a `catch` or `finally`
keyword starts a handler only when the following token is not `@`. The `@`
exception exists because a labeled/annotated use of `catch` or `finally` as an
identifier (e.g. an annotation use-site on a declaration named `catch`) must
not be absorbed into the try expression, so the following expression or
declaration remains untouched.

Token classes:
- 0: other
- 1: `catch` keyword
- 2: `finally` keyword
- 3: `@` (at)

The decision is pure and total; the scan outcome also reports whether the
current token is a handler keyword at all, which drives the missing-handler
diagnostic (`KSWIFTK-PARSE-0016`) in the host.
-/

namespace ParserProofs

structure THOutcome where
  /-- The current token is `catch` or `finally`. -/
  isHandlerKeyword : Bool
  /-- The handler is accepted (keyword present and not followed by `@`). -/
  accepts : Bool
  deriving Repr, DecidableEq

/-- Core acceptance decision for a (current, next) token class pair. -/
def thDecide (cur next : Nat) : THOutcome :=
  let isHandler := cur == 1 || cur == 2
  { isHandlerKeyword := isHandler
    accepts := isHandler && next != 3 }

end ParserProofs

-- Original module: ParserProofs.WhenBranchBodyEnd
/-
KUU-4780: Lean port of the `when` branch-body end scan.

Input is the token suffix beginning at the branch body start. Per-token bits:
  0 `(`, 1 `)`, 2 `[`, 3 `]`, 4 `{`, 5 `}`, 6 template start,
  7 template end, 8 `;`, 9 `->`, 10 `,`, 11 `<`, 12 `>`, 13 `.`,
  14 `?.`, 15 `::`, 16 `!`, 17 `!!`, 18 `?`, 19 `??`, 20 `?:`,
  21 assignment family, 22 `+`, 23 `-`, 24 `*`, 25 `/`, 26 `%`,
  27 infix symbol that may continue a header after a newline,
  28 symbol that cannot end a branch body expression,
  29 token that may be part of a type name,
  30 `else`, 31 `if`, 32 `is`, 33 `in`, 34 `as`,
  35 identifier, 36 identifier `downTo`/`step`, 37 unused,
  38 leading newline, 39 `++`, 40 `--`, 41 `@`, 42 `#`,
  43 token that cannot end a when-header condition,
  44 literal/identifier-like expression starter,
  45 keyword expression starter, 46 contextual declaration-modifier keyword.

Swift supplies lexical facts and interner resolution; bracket state,
newline continuation, expression-start recognition, branch-header recognition,
type-argument closing, and final stop positions are decided here.
-/
namespace ParserProofs

def wbBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def wbLParen (w : Nat) : Bool := wbBit w 0
def wbRParen (w : Nat) : Bool := wbBit w 1
def wbLBracket (w : Nat) : Bool := wbBit w 2
def wbRBracket (w : Nat) : Bool := wbBit w 3
def wbLBrace (w : Nat) : Bool := wbBit w 4
def wbRBrace (w : Nat) : Bool := wbBit w 5
def wbTemplateStart (w : Nat) : Bool := wbBit w 6
def wbTemplateEnd (w : Nat) : Bool := wbBit w 7
def wbSemicolon (w : Nat) : Bool := wbBit w 8
def wbArrow (w : Nat) : Bool := wbBit w 9
def wbComma (w : Nat) : Bool := wbBit w 10
def wbLessThan (w : Nat) : Bool := wbBit w 11
def wbGreaterThan (w : Nat) : Bool := wbBit w 12
def wbDot (w : Nat) : Bool := wbBit w 13
def wbQuestionDot (w : Nat) : Bool := wbBit w 14
def wbDoubleColon (w : Nat) : Bool := wbBit w 15
def wbBang (w : Nat) : Bool := wbBit w 16
def wbBangBang (w : Nat) : Bool := wbBit w 17
def wbQuestion (w : Nat) : Bool := wbBit w 18
def wbQuestionQuestion (w : Nat) : Bool := wbBit w 19
def wbQuestionColon (w : Nat) : Bool := wbBit w 20
def wbAssignFamily (w : Nat) : Bool := wbBit w 21
def wbPlus (w : Nat) : Bool := wbBit w 22
def wbMinus (w : Nat) : Bool := wbBit w 23
def wbStar (w : Nat) : Bool := wbBit w 24
def wbSlash (w : Nat) : Bool := wbBit w 25
def wbPercent (w : Nat) : Bool := wbBit w 26
def wbHeaderInfixSymbol (w : Nat) : Bool := wbBit w 27
def wbBodyNonEndSymbol (w : Nat) : Bool := wbBit w 28
def wbTypeNamePart (w : Nat) : Bool := wbBit w 29
def wbElse (w : Nat) : Bool := wbBit w 30
def wbIf (w : Nat) : Bool := wbBit w 31
def wbIs (w : Nat) : Bool := wbBit w 32
def wbIn (w : Nat) : Bool := wbBit w 33
def wbAs (w : Nat) : Bool := wbBit w 34
def wbIdentifier (w : Nat) : Bool := wbBit w 35
def wbDownToOrStep (w : Nat) : Bool := wbBit w 36
def wbLeadingNewline (w : Nat) : Bool := wbBit w 38
def wbPlusPlus (w : Nat) : Bool := wbBit w 39
def wbMinusMinus (w : Nat) : Bool := wbBit w 40
def wbAt (w : Nat) : Bool := wbBit w 41
def wbHash (w : Nat) : Bool := wbBit w 42
def wbHeaderNonEnd (w : Nat) : Bool := wbBit w 43

def wbIdentifierLikeExpressionStarter (w : Nat) : Bool := wbBit w 44
def wbKeywordExpressionStarter (w : Nat) : Bool := wbBit w 45
def wbModifierKeywordStarter (w : Nat) : Bool := wbBit w 46

def wbCanStartExpression (w : Nat) : Bool :=
  wbIdentifierLikeExpressionStarter w || wbKeywordExpressionStarter w ||
    wbLParen w || wbLBrace w || wbLBracket w || wbMinus w || wbPlus w ||
    wbBang w || wbDoubleColon w || wbModifierKeywordStarter w

def wbAt? (words : List Nat) (index : Nat) : Option Nat := words[index]?

structure WBBDepth where
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  template : Nat := 0
deriving Repr, DecidableEq

def WBBDepth.zero : WBBDepth := {}

def WBBDepth.atTopLevel (s : WBBDepth) : Bool :=
  s.paren == 0 && s.bracket == 0 && s.brace == 0

def WBBDepth.atScanTopLevel (s : WBBDepth) : Bool :=
  s.atTopLevel && s.template == 0

def WBBDepth.track (s : WBBDepth) (w : Nat) : WBBDepth :=
  let s := if wbLParen w then { s with paren := s.paren + 1 } else s
  let s := if wbRParen w then { s with paren := s.paren - 1 } else s
  let s := if wbLBracket w then { s with bracket := s.bracket + 1 } else s
  let s := if wbRBracket w then { s with bracket := s.bracket - 1 } else s
  let s := if wbLBrace w then { s with brace := s.brace + 1 } else s
  let s := if wbRBrace w then { s with brace := s.brace - 1 } else s
  let s := if wbTemplateStart w then { s with template := s.template + 1 } else s
  if wbTemplateEnd w then { s with template := s.template - 1 } else s

def wbScanConsumedCount (bodyEnd : Int64) (tokens : List (Int64 × Nat)) : Nat :=
  go tokens .zero 0
where
  go : List (Int64 × Nat) → WBBDepth → Nat → Nat
    | [], _, consumed => consumed
    | (start, word) :: rest, depth, consumed =>
      if start < bodyEnd ||
          (!depth.atTopLevel && (wbRParen word || wbRBracket word || wbRBrace word)) then
        go rest (depth.track word) (consumed + 1)
      else
        consumed

theorem wbScanConsumedCount_le_length (bodyEnd : Int64) (tokens : List (Int64 × Nat)) :
    wbScanConsumedCount bodyEnd tokens ≤ tokens.length := by
  have bounded (remaining : List (Int64 × Nat)) (depth : WBBDepth) (consumed : Nat) :
      wbScanConsumedCount.go bodyEnd remaining depth consumed ≤ consumed + remaining.length := by
    induction remaining generalizing depth consumed with
    | nil => simp [wbScanConsumedCount.go]
    | cons token rest ih =>
      obtain ⟨start, word⟩ := token
      simp only [wbScanConsumedCount.go, List.length_cons]
      split
      · have next := ih (depth.track word) (consumed + 1)
        omega
      · omega
  simpa [wbScanConsumedCount] using bounded tokens .zero 0

/-- Reversed scan for a type-argument opening. On success returns the reversed
    tokens before that opening; those are exactly the input of the cast/check
    scan in the same backward order. -/
def wbTypeAngleRev : List Nat → Nat → Nat → Nat → Nat → Option (List Nat)
  | [], _, _, _, _ => none
  | w :: rest, angle, paren, bracket, brace =>
    let paren := if wbRParen w then paren + 1 else if wbLParen w then paren - 1 else paren
    let bracket := if wbRBracket w then bracket + 1 else if wbLBracket w then bracket - 1 else bracket
    let brace := if wbRBrace w then brace + 1 else if wbLBrace w then brace - 1 else brace
    if paren == 0 && bracket == 0 && brace == 0 then
      if wbGreaterThan w then
        wbTypeAngleRev rest (angle + 1) paren bracket brace
      else if wbLessThan w then
        let angle := angle - 1
        if angle == 0 then some rest else wbTypeAngleRev rest angle paren bracket brace
      else
        wbTypeAngleRev rest angle paren bracket brace
    else
      wbTypeAngleRev rest angle paren bracket brace

/-- The input is reversed and starts with the token immediately before the
    opening `<`. Swift's question-mark branch is unreachable because `?` is
    already classified as a type-name part; this scan preserves that contract. -/
def wbTypeNameCastOrCheckRev : List Nat → Bool
  | [] => false
  | first :: rest =>
    if !wbIdentifier first then false
    else
      let rec scan : List Nat → Bool
        | [] => false
        | [_] => false
        | w :: tail =>
          if wbTypeNamePart w then scan tail
          else wbAs w || wbIs w
      scan rest

/-- `before` is the reverse-order token prefix before the `>` being tested. -/
def wbIsClosingTypeArgument (before : List Nat) : Bool :=
  match wbTypeAngleRev before 1 0 0 0 with
  | some beforeOpen => wbTypeNameCastOrCheckRev beforeOpen
  | none => false

def wbCanEndNonDownTo (before : List Nat) (w : Nat) : Bool :=
  if wbBangBang w || wbPlusPlus w || wbMinusMinus w then true
  else if wbGreaterThan w then wbIsClosingTypeArgument before
  else if wbBodyNonEndSymbol w then false
  else if wbIs w || wbAs w || wbIn w || wbElse w then false
  else true

/-- Reversed consecutive `downTo`/`step` run. `none` means the run reached the
    body start; `some (w, before)` is the first preceding non-operator token
    together with the reverse-order tokens before it. -/
def wbDownToRunRev : List Nat → Nat → Nat × Option (Nat × List Nat)
  | [], count => (count, none)
  | w :: rest, count =>
    if wbDownToOrStep w then wbDownToRunRev rest (count + 1)
    else (count, some (w, rest))

/-- Decide whether the token at the head of the reverse-order consumed prefix
    can end the branch-body expression. -/
def wbCanEnd (scannedReverse : List Nat) : Bool :=
  match scannedReverse with
  | [] => false
  | w :: before =>
    if wbIdentifier w && wbDownToOrStep w then
      let run := wbDownToRunRev scannedReverse 0
      let baseCanEnd :=
        match run.2 with
        | none => false
        | some (base, beforeBase) => wbCanEndNonDownTo beforeBase base
      if run.1 % 2 == 1 then !baseCanEnd else baseCanEnd
    else
      wbCanEndNonDownTo before w

def wbHeaderTokenCanEndCondition (w : Nat) : Bool :=
  !wbHeaderNonEnd w

def wbHeaderInfixOperator (w : Nat) : Bool :=
  wbHeaderInfixSymbol w || wbDownToOrStep w

def wbHeaderContinuesAcrossLineBreak (token previous : Nat) (next? : Option Nat) : Bool :=
  if !wbHeaderTokenCanEndCondition previous then true
  else if wbComma token || wbArrow token || wbDot token || wbQuestionDot token ||
      wbBangBang token || wbLParen token || wbLBracket token || wbLBrace token ||
      wbIs token || wbIn token || wbAs token then true
  else if wbBang token then
    match next? with
    | some next => wbIs next || wbIn next
    | none => false
  else
    wbHeaderInfixOperator token

/-- Scan a candidate branch header. `scannedReverse` is the reverse-order
    prefix already consumed inside this candidate header. -/
def wbHeaderScanLoop : List Nat → WBBDepth → Bool → Bool → List Nat → Bool
  | [], _, _, _, _ => false
  | w :: rest, depth, sawToken, sawIf, scannedReverse =>
    if depth.atScanTopLevel then
      let newlineDisqualifies :=
        match scannedReverse with
        | [] => false
        | previous :: _ =>
          wbLeadingNewline w && !sawIf && !wbIf w &&
            !wbHeaderContinuesAcrossLineBreak w previous rest.head?
      if newlineDisqualifies then
        false
      else if wbArrow w then
        sawToken
      else if wbSemicolon w || wbRBrace w then
        false
      else
        wbHeaderScanLoop rest (depth.track w) true (sawIf || wbIf w) (w :: scannedReverse)
    else
      wbHeaderScanLoop rest (depth.track w) true sawIf (w :: scannedReverse)

def wbGuardedElseScan : List Nat → WBBDepth → Bool
  | [], _ => false
  | w :: rest, depth =>
    if depth.atScanTopLevel then
      if wbArrow w then true
      else if wbElse w || wbSemicolon w || wbRBrace w then false
      else if wbRParen w && depth.paren == 0 then false
      else if wbRBracket w && depth.bracket == 0 then false
      else if wbRBrace w && depth.brace == 0 then false
      else wbGuardedElseScan rest (depth.track w)
    else if wbRParen w && depth.paren == 0 then false
    else if wbRBracket w && depth.bracket == 0 then false
    else if wbRBrace w && depth.brace == 0 then false
    else wbGuardedElseScan rest (depth.track w)

def wbStartsBranchHeader (suffix : List Nat) : Bool :=
  match suffix with
  | [] => false
  | first :: rest =>
    if wbElse first then
      match rest with
      | [] => false
      | next :: guardTail =>
        if wbArrow next then true
        else if wbIf next then wbGuardedElseScan guardTail WBBDepth.zero
        else false
    else if wbIs first || wbIn first || wbAt first || wbCanStartExpression first then
      wbHeaderScanLoop suffix WBBDepth.zero false false []
    else
      false

/-- Main forward scan. `scan` is the number of consumed tokens and
    `scannedReverse` is those consumed tokens in reverse order. -/
def wbScanLoop : List Nat → Nat → WBBDepth → List Nat → Nat
  | [], scan, _, _ => scan
  | w :: rest, scan, depth, scannedReverse =>
    if depth.atTopLevel then
      if wbSemicolon w || wbRBrace w then scan
      else if wbLeadingNewline w &&
          wbCanEnd scannedReverse && wbStartsBranchHeader (w :: rest) then scan
      else wbScanLoop rest (scan + 1) (depth.track w) (w :: scannedReverse)
    else
      wbScanLoop rest (scan + 1) (depth.track w) (w :: scannedReverse)

def wbScanBodyEnd (words : List Nat) : Nat :=
  wbScanLoop words 0 WBBDepth.zero []


/-- The scan never consumes more tokens than the supplied suffix. -/
theorem wbScanLoop_bounded (remaining : List Nat) (scan : Nat) (depth : WBBDepth) (scannedReverse : List Nat) :
    wbScanLoop remaining scan depth scannedReverse ≤ scan + remaining.length := by
  induction remaining generalizing scan depth scannedReverse with
  | nil => simp [wbScanLoop]
  | cons w rest ih =>
    unfold wbScanLoop
    have hlen : (w :: rest).length = rest.length + 1 := rfl
    split
    · split
      · omega
      · split
        · omega
        · have h := ih (scan + 1) (depth.track w) (w :: scannedReverse)
          omega
    · have h := ih (scan + 1) (depth.track w) (w :: scannedReverse)
      omega

theorem wbScanBodyEnd_bounded (words : List Nat) :
    wbScanBodyEnd words ≤ words.length := by
  have h := wbScanLoop_bounded words 0 WBBDepth.zero []
  simpa [wbScanBodyEnd] using h

/-- The scan is monotone in its absolute scan position: recursive calls only
    move forward, and every immediate stop returns the current position. -/
theorem wbScanLoop_at_least_scan (remaining : List Nat) (scan : Nat) (depth : WBBDepth) (scannedReverse : List Nat) :
    scan ≤ wbScanLoop remaining scan depth scannedReverse := by
  induction remaining generalizing scan depth scannedReverse with
  | nil => simp [wbScanLoop]
  | cons w rest ih =>
    unfold wbScanLoop
    split
    · split
      · omega
      · split
        · omega
        · have h := ih (scan + 1) (depth.track w) (w :: scannedReverse)
          omega
    · have h := ih (scan + 1) (depth.track w) (w :: scannedReverse)
      omega


/-- A nonempty body whose first token is not an immediate delimiter consumes
    at least that first token; the migrated scan cannot make zero progress. -/
theorem wbScanBodyEnd_progress (w : Nat) (rest : List Nat)
    (hsemi : wbSemicolon w = false) (hrbrace : wbRBrace w = false) :
    1 ≤ wbScanBodyEnd (w :: rest) := by
  unfold wbScanBodyEnd wbScanLoop
  simp [WBBDepth.zero, WBBDepth.atTopLevel, wbCanEnd, hsemi, hrbrace]
  exact wbScanLoop_at_least_scan rest 1 (WBBDepth.zero.track w) [w]

theorem wb_empty_body_end : wbScanBodyEnd [] = 0 := by
  simp [wbScanBodyEnd, wbScanLoop]

theorem wb_semicolon_stops_at_start (rest : List Nat) (w : Nat)
    (h : wbSemicolon w) :
    wbScanBodyEnd (w :: rest) = 0 := by
  simp [wbScanBodyEnd, wbScanLoop, WBBDepth.zero, WBBDepth.atTopLevel, h]

theorem wb_rbrace_stops_at_start (rest : List Nat) (w : Nat)
    (h : wbRBrace w) :
    wbScanBodyEnd (w :: rest) = 0 := by
  simp [wbScanBodyEnd, wbScanLoop, WBBDepth.zero, WBBDepth.atTopLevel, h]

def wbArrowOnly : Nat := 512

theorem wb_guarded_else_arrow :
    wbGuardedElseScan [wbArrowOnly] WBBDepth.zero = true := by
  decide

end ParserProofs

-- Original module: ParserProofs.WhenBranchHeader
/-!
KUU-4783: Lean port of the `when` branch-header lookahead.

Input token words are bitsets. Bits 0–35 are token classes:
0 `(`, 1 `)`, 2 `[`, 3 `]`, 4 `{`, 5 `}`, 6 template start, 7 template end,
8 `;`, 9 `->`, 10 `,`, 11 `.`, 12 `?.`, 13 `::`, 14 `!`, 15 `!!`,
16 `?`, 17 `??`, 18 `?:`, 19 assignment family, 20 arithmetic operator,
21 equality operator, 22 `<`, 23 `<=`, 24 `>`, 25 `>=`, 26 `&&`/`||`,
27 range operator, 28 `:`, 29 `@`, 30 `#`, 31 `is`, 32 `in`, 33 `as`,
34 `else`, 35 `if`.
Bits 36–39 are orthogonal facts: identifier, `downTo`/`step` identifier,
`canStartExpression`, leading newline.
-/
namespace ParserProofs

def whBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def whLParen (w : Nat) : Bool := whBit w 0
def whRParen (w : Nat) : Bool := whBit w 1
def whLBracket (w : Nat) : Bool := whBit w 2
def whRBracket (w : Nat) : Bool := whBit w 3
def whLBrace (w : Nat) : Bool := whBit w 4
def whRBrace (w : Nat) : Bool := whBit w 5
def whTemplateStart (w : Nat) : Bool := whBit w 6
def whTemplateEnd (w : Nat) : Bool := whBit w 7
def whSemicolon (w : Nat) : Bool := whBit w 8
def whArrow (w : Nat) : Bool := whBit w 9
def whComma (w : Nat) : Bool := whBit w 10
def whDot (w : Nat) : Bool := whBit w 11
def whQuestionDot (w : Nat) : Bool := whBit w 12
def whDoubleColon (w : Nat) : Bool := whBit w 13
def whBang (w : Nat) : Bool := whBit w 14
def whBangBang (w : Nat) : Bool := whBit w 15
def whQuestion (w : Nat) : Bool := whBit w 16
def whQuestionQuestion (w : Nat) : Bool := whBit w 17
def whQuestionColon (w : Nat) : Bool := whBit w 18
def whAssignFamily (w : Nat) : Bool := whBit w 19
def whArithmeticOperator (w : Nat) : Bool := whBit w 20
def whEqualityOperator (w : Nat) : Bool := whBit w 21
def whLessThan (w : Nat) : Bool := whBit w 22
def whLessOrEqual (w : Nat) : Bool := whBit w 23
def whGreaterThan (w : Nat) : Bool := whBit w 24
def whGreaterOrEqual (w : Nat) : Bool := whBit w 25
def whBooleanOperator (w : Nat) : Bool := whBit w 26
def whRangeOperator (w : Nat) : Bool := whBit w 27
def whColon (w : Nat) : Bool := whBit w 28
def whAt (w : Nat) : Bool := whBit w 29
def whHash (w : Nat) : Bool := whBit w 30
def whIs (w : Nat) : Bool := whBit w 31
def whIn (w : Nat) : Bool := whBit w 32
def whAs (w : Nat) : Bool := whBit w 33
def whElse (w : Nat) : Bool := whBit w 34
def whIf (w : Nat) : Bool := whBit w 35
def whIdentifier (w : Nat) : Bool := whBit w 36
def whDownToOrStep (w : Nat) : Bool := whBit w 37
def whCanStartExpression (w : Nat) : Bool := whBit w 38
def whLeadingNewline (w : Nat) : Bool := whBit w 39

structure WHDepth where
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  template : Nat := 0
deriving Repr, DecidableEq

def WHDepth.zero : WHDepth := {}

def WHDepth.atTopLevel (depth : WHDepth) : Bool :=
  depth.paren == 0 && depth.bracket == 0 && depth.brace == 0 && depth.template == 0

def WHDepth.track (depth : WHDepth) (w : Nat) : WHDepth :=
  let depth := if whLParen w then { depth with paren := depth.paren + 1 } else depth
  let depth := if whRParen w then { depth with paren := depth.paren - 1 } else depth
  let depth := if whLBracket w then { depth with bracket := depth.bracket + 1 } else depth
  let depth := if whRBracket w then { depth with bracket := depth.bracket - 1 } else depth
  let depth := if whLBrace w then { depth with brace := depth.brace + 1 } else depth
  let depth := if whRBrace w then { depth with brace := depth.brace - 1 } else depth
  let depth := if whTemplateStart w then { depth with template := depth.template + 1 } else depth
  if whTemplateEnd w then { depth with template := depth.template - 1 } else depth

def whHeaderCannotEndCondition (w : Nat) : Bool :=
  whComma w || whArrow w || whLParen w || whLBracket w || whLBrace w ||
    whDot w || whQuestionDot w || whDoubleColon w || whBang w || whBangBang w ||
    whQuestion w || whQuestionQuestion w || whQuestionColon w || whAssignFamily w ||
    whArithmeticOperator w || whEqualityOperator w || whLessThan w || whLessOrEqual w ||
    whGreaterThan w || whGreaterOrEqual w || whBooleanOperator w || whRangeOperator w ||
    whColon w || whAt w || whHash w || whIs w || whIn w || whAs w || whElse w

def whHeaderTokenCanEndCondition (w : Nat) : Bool :=
  !whHeaderCannotEndCondition w

def whHeaderInfixOperator (w : Nat) : Bool :=
  whArithmeticOperator w || whEqualityOperator w || whLessThan w || whLessOrEqual w ||
    whGreaterThan w || whGreaterOrEqual w || whBooleanOperator w || whQuestionColon w ||
    whRangeOperator w || (whIdentifier w && whDownToOrStep w)

def whHeaderContinuesAcrossLineBreak (token previous : Nat) (next? : Option Nat) : Bool :=
  if !whHeaderTokenCanEndCondition previous then true
  else if whComma token || whArrow token || whDot token || whQuestionDot token ||
      whBangBang token || whLParen token || whLBracket token || whLBrace token ||
      whIs token || whIn token || whAs token then true
  else if whBang token then
    match next? with
    | some next => whIs next || whIn next
    | none => false
  else
    whHeaderInfixOperator token

/-- Forward branch-header scan. `previous?` is the preceding candidate token. -/
def whScanBranchHeader : List Nat → Option Nat → WHDepth → Bool → Bool → Bool
  | [], _, _, _, _ => false
  | w :: rest, previous?, depth, sawToken, sawIf =>
    if depth.atTopLevel then
      let newlineDisqualifies :=
        match previous? with
        | none => false
        | some previous =>
          sawToken && whLeadingNewline w && !sawIf && !whIf w &&
            !whHeaderContinuesAcrossLineBreak w previous rest.head?
      if newlineDisqualifies then false
      else if whArrow w then sawToken
      else if whSemicolon w || whRBrace w then false
      else whScanBranchHeader rest (some w) (depth.track w) true (sawIf || whIf w)
    else
      whScanBranchHeader rest (some w) (depth.track w) true sawIf

def whGuardedTrack (depth : WHDepth) (w : Nat) : Option WHDepth :=
  if whRParen w && depth.paren == 0 then none
  else if whRBracket w && depth.bracket == 0 then none
  else if whRBrace w && depth.brace == 0 then none
  else some (depth.track w)

/-- Forward scan for the guard in `else if <guard> ->`. -/
def whGuardedElseReachesArrow : List Nat → WHDepth → Bool
  | [], _ => false
  | w :: rest, depth =>
    if depth.atTopLevel then
      if whArrow w then true
      else if whElse w || whSemicolon w || whRBrace w then false
      else
        match whGuardedTrack depth w with
        | some nextDepth => whGuardedElseReachesArrow rest nextDepth
        | none => false
    else
      match whGuardedTrack depth w with
      | some nextDepth => whGuardedElseReachesArrow rest nextDepth
      | none => false

/-- Full `startsWhenBranchHeader` decision for a token suffix. -/
def whStartsBranchHeader (suffix : List Nat) : Bool :=
  match suffix with
  | [] => false
  | first :: rest =>
    if whElse first then
      match rest with
      | [] => false
      | next :: guardRest =>
        if whArrow next then true
        else if whIf next then whGuardedElseReachesArrow guardRest WHDepth.zero
        else false
    else if whIs first || whIn first || whAt first || whCanStartExpression first then
      whScanBranchHeader suffix none WHDepth.zero false false
    else
      false

theorem wh_empty_suffix_is_not_header : whStartsBranchHeader [] = false := by
  simp [whStartsBranchHeader]

theorem wh_else_arrow_is_header :
    whStartsBranchHeader [2 ^ 34, 2 ^ 9] = true := by
  decide

theorem wh_nested_arrow_is_not_header_stop :
    whStartsBranchHeader [2 ^ 0 + 2 ^ 38, 2 ^ 9, 2 ^ 1] = false := by
  decide

end ParserProofs

-- Original module: ParserProofs.WhenCoverage
set_option warningAsError true

namespace WhenCoverage

theorem isSublistCoverageSpec (candidates covered : List Nat)
    (hc : List.Pairwise (· ≤ ·) candidates)
    (hn : candidates.Nodup)
    (hv : List.Pairwise (· ≤ ·) covered) :
    candidates.isSublist covered = true ↔ ∀ candidate ∈ candidates, candidate ∈ covered := by
  induction covered generalizing candidates with
  | nil =>
    cases candidates with
    | nil => simp [List.isSublist]
    | cons c _ => exact ⟨(fun h => nomatch h), (fun hall => nomatch hall c List.mem_cons_self)⟩
  | cons value coveredTail ih =>
    cases candidates with
    | nil => simp [List.isSublist]
    | cons candidate candidates =>
      have := List.pairwise_cons.mp hc
      have := List.nodup_cons.mp hn
      have := List.pairwise_cons.mp hv
      by_cases heq : candidate = value
      · have hrec := ih candidates (by grind) (by grind) (by grind)
        grind [List.isSublist]
      · have hrec := ih (candidate :: candidates) hc hn (by grind)
        grind [List.isSublist]

def isExhaustive (hasElse : Bool) (candidates covered : List Nat) : Bool :=
  hasElse || candidates.isSublist covered

def coverageSpec (hasElse : Bool) (candidates covered : List Nat) : Bool :=
  hasElse || decide (∀ candidate ∈ candidates, candidate ∈ covered)

theorem allReachableCandidatesCovered (candidates covered : List Nat)
    (hc : List.Pairwise (· ≤ ·) candidates) (hn : candidates.Nodup)
    (hv : List.Pairwise (· ≤ ·) covered) :
    isExhaustive false candidates covered = true ↔
      ∀ candidate ∈ candidates, candidate ∈ covered := by
  simpa [isExhaustive] using isSublistCoverageSpec candidates covered hc hn hv

theorem duplicateCandidatesDoNotChangeCoverage (candidates covered : List Nat) :
    coverageSpec false (candidates ++ candidates) covered =
      coverageSpec false candidates covered := by
  simp [coverageSpec, List.mem_append]

theorem duplicateBranchesDoNotChangeCoverage (hasElse : Bool) (candidates branches : List Nat) :
    coverageSpec hasElse candidates (branches ++ branches) =
      coverageSpec hasElse candidates branches := by
  cases hasElse <;> simp [coverageSpec, List.mem_append]

theorem elseIsExhaustive (candidates covered : List Nat) :
    isExhaustive true candidates covered = true := by
  simp [isExhaustive]

theorem exhaustiveIffElseOrCovered (hasElse : Bool) (candidates covered : List Nat)
    (hc : List.Pairwise (· ≤ ·) candidates) (hn : candidates.Nodup)
    (hv : List.Pairwise (· ≤ ·) covered) :
    isExhaustive hasElse candidates covered = true ↔
      hasElse = true ∨ ∀ candidate ∈ candidates, candidate ∈ covered := by
  cases hasElse with
  | false => simpa [isExhaustive] using isSublistCoverageSpec candidates covered hc hn hv
  | true => simp [isExhaustive]

end WhenCoverage

-- Original module: ParserProofs.WhenCoverageInputSelection
set_option warningAsError true

namespace WhenCoverageInputSelection

def selectInput
    (conditionKind conditionValue conditionTypeIsBoolean checksSubject hasTargetType isNegated isGuarded : Nat) : Nat :=
  if isGuarded != 0 then 0
  else if conditionKind == 1 then
    (if conditionValue == 1 then
      (if conditionTypeIsBoolean != 0 then 1 else 0)
    else
      (if conditionTypeIsBoolean != 0 then 2 else 0)) + 8
  else if conditionKind == 2 then 4
  else if conditionKind == 3 || conditionKind == 4 then 8
  else if conditionKind == 5 && checksSubject != 0 && hasTargetType != 0 then
    if isNegated != 0 then 32 else 16
  else 0

theorem selectInputFitsByte
    (conditionKind conditionValue conditionTypeIsBoolean checksSubject hasTargetType isNegated isGuarded : Nat) :
    selectInput conditionKind conditionValue conditionTypeIsBoolean checksSubject hasTargetType isNegated isGuarded < 256 := by
  unfold selectInput
  repeat' first | split | omega

theorem guardedCoverageIsIgnored
    (conditionKind conditionValue conditionTypeIsBoolean checksSubject hasTargetType isNegated isGuarded : Nat)
    (hGuarded : isGuarded != 0) :
    selectInput conditionKind conditionValue conditionTypeIsBoolean checksSubject hasTargetType isNegated isGuarded = 0 := by
  simp [selectInput, hGuarded]

theorem booleanTrueSelectsBooleanAndName
    (conditionTypeIsBoolean checksSubject hasTargetType isNegated : Nat)
    (hType : conditionTypeIsBoolean != 0) :
    selectInput 1 1 conditionTypeIsBoolean checksSubject hasTargetType isNegated 0 = 9 := by
  simp [selectInput, hType]

theorem unrelatedTypeCheckIsIgnored
    (conditionValue conditionTypeIsBoolean hasTargetType isNegated : Nat) :
    selectInput 5 conditionValue conditionTypeIsBoolean 0 hasTargetType isNegated 0 = 0 := by
  simp [selectInput]

end WhenCoverageInputSelection
