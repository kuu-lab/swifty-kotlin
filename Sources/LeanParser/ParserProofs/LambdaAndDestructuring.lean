section

set_option warningAsError true

namespace ParserProofs.LocalDestructuring

inductive Kind where
  | other | missing | name | discard | valKeyword | varKeyword | comma | assign
  | openParen | closeParen | openBracket | closeBracket | openBrace | closeBrace
  | openAngle | closeAngle
  deriving DecidableEq, Repr

structure Input where
  count : Nat
  read : Nat → Kind

def firstWhere (read : Nat → Kind) (predicate : Kind → Bool) (index : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
      if predicate (read index) then some index else firstWhere read predicate (index + 1) fuel

-- The outer scan counts only the opening delimiter's own kind. Other delimiters
-- can occur in incomplete input without preventing that outer close.
def outerClose (read : Nat → Kind) (opening closing : Kind) (index nested : Nat) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
      if read index == closing then
        if nested == 0 then some index else outerClose read opening closing (index + 1) (nested - 1) fuel
      else
        let nested := if read index == opening then nested + 1 else nested
        outerClose read opening closing (index + 1) nested fuel

inductive BeforeOuterClose (read : Nat → Kind) (opening closing : Kind) :
    Nat → Nat → Nat → Nat → Prop where
  | empty : BeforeOuterClose read opening closing index nested nested 0
  | next (continues : read index ≠ closing ∨ nested ≠ 0)
      (rest : BeforeOuterClose read opening closing (index + 1)
        (if read index == closing then nested - 1
          else if read index == opening then nested + 1 else nested) final steps) :
      BeforeOuterClose read opening closing index nested final (steps + 1)

theorem outerClosePassesPrefix {read : Nat → Kind}
    (path : BeforeOuterClose read opening closing index nested final steps) :
    outerClose read opening closing index nested (steps + fuel) =
      outerClose read opening closing (index + steps) final fuel := by
  induction path with
  | empty => simp
  | @next index nested final steps continues rest ih =>
    have stepCount : steps + 1 + fuel = (steps + fuel) + 1 := by omega
    have cursor : index + (steps + 1) = (index + 1) + steps := by omega
    rw [stepCount, cursor]
    by_cases matching : read index = closing
    · have nonzero : nested ≠ 0 := continues.resolve_left (fun h => h matching)
      simpa [outerClose, matching, nonzero] using ih
    · simpa [outerClose, matching] using ih

theorem outerCloseStopsAtMatch {read : Nat → Kind}
    (path : BeforeOuterClose read opening closing index nested 0 steps)
    (matching : read (index + steps) = closing) :
    outerClose read opening closing index nested (steps + (fuel + 1)) = some (index + steps) := by
  rw [outerClosePassesPrefix path]
  simp [outerClose, matching]

theorem outerCloseRejectsUnclosed {read : Nat → Kind}
    (path : BeforeOuterClose read opening closing index nested final available) :
    outerClose read opening closing index nested available = none := by
  simpa [outerClose] using (outerClosePassesPrefix (fuel := 0) path)

structure Depth where
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  angle : Nat := 0
  deriving DecidableEq

def Depth.track (depth : Depth) : Kind → Depth
  | .openParen => { depth with paren := depth.paren + 1 }
  | .closeParen => { depth with paren := depth.paren - 1 }
  | .openBracket => { depth with bracket := depth.bracket + 1 }
  | .closeBracket => { depth with bracket := depth.bracket - 1 }
  | .openBrace => { depth with brace := depth.brace + 1 }
  | .closeBrace => { depth with brace := depth.brace - 1 }
  | .openAngle => { depth with angle := depth.angle + 1 }
  | .closeAngle => { depth with angle := depth.angle - 1 }
  | _ => depth

def atSeparator (depth : Depth) (kind separator : Kind) : Bool :=
  depth == {} && kind == separator

theorem separatorRequiresTopLevel : atSeparator depth kind separator = true ↔
    depth = {} ∧ kind = separator := by
  simp [atSeparator]

def firstTopLevel (read : Nat → Kind) (separator : Kind) (index : Nat) (depth : Depth) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
      let kind := read index
      if atSeparator depth kind separator then some index
      else firstTopLevel read separator (index + 1) (depth.track kind) fuel

theorem firstTopLevelPassesNestedAssignment {read : Nat → Kind} {depth : Depth}
    (nested : depth ≠ {}) (assignment : read index = .assign) :
    firstTopLevel read .assign index depth (fuel + 1) =
      firstTopLevel read .assign (index + 1) depth fuel := by
  simp [firstTopLevel, atSeparator, assignment, nested, Depth.track]

structure Segment where
  start : Nat
  stop : Nat
  deriving DecidableEq, Repr

def pushSegment (start stop : Nat) (segments : List Segment) : List Segment :=
  if start < stop then ⟨start, stop⟩ :: segments else segments

def splitEntries (read : Nat → Kind) (start index : Nat) (depth : Depth) (segments : List Segment) :
    Nat → List Segment
  | 0 => (pushSegment start index segments).reverse
  | fuel + 1 =>
      let kind := read index
      if atSeparator depth kind .comma then
        splitEntries read (index + 1) (index + 1) {} (pushSegment start index segments) fuel
      else splitEntries read start (index + 1) (depth.track kind) segments fuel

theorem pushSegmentAppend (start stop : Nat) (segments earlier : List Segment) :
    pushSegment start stop (segments ++ earlier) = pushSegment start stop segments ++ earlier := by
  by_cases nonempty : start < stop <;> simp [pushSegment, nonempty]

theorem splitPreservesCompletedSegments (read : Nat → Kind) (start index : Nat) (depth : Depth)
    (segments earlier : List Segment) (fuel : Nat) :
    splitEntries read start index depth (segments ++ earlier) fuel =
      earlier.reverse ++ splitEntries read start index depth segments fuel := by
  induction fuel generalizing start index depth segments with
  | zero => simp [splitEntries, pushSegmentAppend]
  | succ fuel ih =>
    by_cases separator : atSeparator depth (read index) .comma
    · simp [splitEntries, separator, pushSegmentAppend, ih]
    · simp [splitEntries, separator, ih]

theorem splitKeepsEntriesOnEitherSideOfComma {read : Nat → Kind} (comma : read index = .comma) :
    splitEntries read start index {} [] (fuel + 1) =
      pushSegment start index [] ++ splitEntries read (index + 1) (index + 1) {} [] fuel := by
  have order := splitPreservesCompletedSegments read (index + 1) (index + 1) {}
    [] (pushSegment start index []) fuel
  have reverseSingle : (pushSegment start index []).reverse = pushSegment start index [] := by
    by_cases nonempty : start < index <;> simp [pushSegment, nonempty]
  simpa [splitEntries, atSeparator, comma, reverseSingle] using order

theorem splitSkipsRepeatedCommas {read : Nat → Kind}
    (commas : ∀ offset < count, read (index + offset) = .comma) :
    splitEntries read index index {} segments (count + fuel) =
      splitEntries read (index + count) (index + count) {} segments fuel := by
  induction count generalizing index with
  | zero => simp
  | succ count ih =>
    have first : read index = .comma := by simpa using commas 0 (by omega)
    have tail : ∀ offset < count, read (index + 1 + offset) = .comma := by
      intro offset h
      rw [Nat.add_assoc, Nat.add_comm 1 offset]
      exact commas (offset + 1) (by omega)
    have splitFuel : count + 1 + fuel = (count + fuel) + 1 := by omega
    rw [splitFuel]
    simpa [splitEntries, atSeparator, pushSegment, first, Nat.add_assoc, Nat.add_comm 1 count] using ih tail

inductive Binding where
  | existing | immutable | mutable
  deriving DecidableEq, Repr

structure Entry where
  name : Option Nat
  property : Option Nat
  binding : Binding
  deriving DecidableEq, Repr

-- An accepted discard occupies an entry but carries no name index. A token
-- outside the name policy rejects that entry. `val` and `var` are also names
-- when they are not being used as a binding prefix.
def nameAt (read : Nat → Kind) (index : Nat) : Option (Option Nat) :=
  match read index with
  | .discard => some none
  | .name | .valKeyword | .varKeyword => some (some index)
  | _ => none

theorem discardOccupiesSlot {read : Nat → Kind} (discard : read index = .discard) :
    nameAt read index = some none := by
  simp [nameAt, discard]

def readEntry (read : Nat → Kind) (allowsFullForm : Bool) (segment : Segment) : Option Entry := do
  let start := segment.start
  let stop := segment.stop
  let (nameIndex, binding) :=
    if allowsFullForm && start + 1 < stop then
      match read start with
      | .valKeyword => (start + 1, .immutable)
      | .varKeyword => (start + 1, .mutable)
      | _ => (start, .existing)
    else (start, .existing)
  guard (nameIndex < stop)
  let name ← nameAt read nameIndex
  let property := (firstTopLevel read .assign (nameIndex + 1) {} (stop - (nameIndex + 1))).bind fun assign =>
    if assign + 1 < stop then (nameAt read (assign + 1)).join else none
  return ⟨name, property, binding⟩

theorem positionalEntryUsesImmediateAlias {read : Nat → Kind}
    (nameWithin : start < stop) (nameFound : nameAt read start = some name)
    (assignment : firstTopLevel read .assign (start + 1) {} (stop - (start + 1)) = some assign) :
    readEntry read false ⟨start, stop⟩ = some ⟨name,
      if assign + 1 < stop then (nameAt read (assign + 1)).join else none, .existing⟩ := by
  simp [readEntry, nameWithin, nameFound, assignment, guard]

def entriesFrom (read : Nat → Kind) (allowsFullForm : Bool) (segments : List Segment) : List Entry :=
  segments.filterMap (readEntry read allowsFullForm)

theorem entriesPreserveSourceOrder {read : Nat → Kind} :
    entriesFrom read fullForm (earlier ++ later) = entriesFrom read fullForm earlier ++ entriesFrom read fullForm later := by
  simp [entriesFrom]

def compatibleEntries : List Entry → Bool
  | [] => false
  | first :: rest => rest.all fun entry => (entry.binding == .existing) == (first.binding == .existing)

theorem entriesRejectMixedForms {entry first : Entry}
    (different : (entry.binding == .existing) ≠ (first.binding == .existing)) :
    compatibleEntries (first :: (before ++ entry :: after)) = false := by
  simp [compatibleEntries, different]

structure Plan where
  opening : Nat
  closing : Nat
  initializerStart : Nat
  entries : List Entry
  deriving DecidableEq, Repr

def scan (input : Input) (afterKeyword : Nat) (bareFullForm : Bool) : Option Plan := do
  let read := input.read
  let opening ← firstWhere read (· != .missing) afterKeyword (input.count - afterKeyword)
  let openingKind := read opening
  let closingKind ← match openingKind with
    | .openParen => some Kind.closeParen
    | .openBracket => some Kind.closeBracket
    | _ => none
  let inner := opening + 1
  let closing ← outerClose read openingKind closingKind inner 0 (input.count - inner)
  let segments := splitEntries read inner inner {} [] (closing - inner)
  let entries := entriesFrom read (openingKind == .openBracket || bareFullForm) segments
  guard (compatibleEntries entries)
  let afterClose := closing + 1
  let assignment ← firstWhere read (· == .assign) afterClose (input.count - afterClose)
  return ⟨opening, closing, assignment + 1, entries⟩

end ParserProofs.LocalDestructuring

end

section

set_option warningAsError true

namespace ParserProofs.LambdaBodyPlan

inductive Probe where
  | localFun | localDecl | valVarRecovery | localAssign | nominalDecl | expression
  deriving DecidableEq, Repr

structure ProbeStep where
  probe : Probe
  rollbackBeforeProbe : Bool
  requiresDiagnosticsChanged : Bool
  rejectOnFailure : Bool
  isPlainExpressionParse : Bool
  deriving DecidableEq, Repr

/-- The speculative statement probes in their legacy order. Rolling back before
    `localDecl` discards a failed `localFun`; deliberately not rolling back before
    `valVarRecovery` lets Swift inspect whether the failed declaration probe emitted
    diagnostics. Every later probe first restores that checkpoint. -/
def statementProbePlan (startsValVar : Bool) : List ProbeStep :=
  [⟨.localFun, false, false, false, false⟩,
   ⟨.localDecl, true, false, false, false⟩]
   ++ (if startsValVar then [⟨.valVarRecovery, false, true, true, false⟩] else [])
   ++ [⟨.localAssign, true, false, false, false⟩,
       ⟨.nominalDecl, true, false, false, false⟩,
       ⟨.expression, true, false, false, true⟩]

theorem statementProbePlan_valVar :
    statementProbePlan true =
      [⟨.localFun, false, false, false, false⟩, ⟨.localDecl, true, false, false, false⟩,
       ⟨.valVarRecovery, false, true, true, false⟩, ⟨.localAssign, true, false, false, false⟩,
       ⟨.nominalDecl, true, false, false, false⟩, ⟨.expression, true, false, false, true⟩] := rfl

theorem statementProbePlan_other :
    statementProbePlan false =
      [⟨.localFun, false, false, false, false⟩, ⟨.localDecl, true, false, false, false⟩,
       ⟨.localAssign, true, false, false, false⟩, ⟨.nominalDecl, true, false, false, false⟩,
       ⟨.expression, true, false, false, true⟩] := rfl

theorem statementProbePlan_final_is_plain_expression (startsValVar : Bool) :
    (statementProbePlan startsValVar).getLast? =
      some ⟨.expression, true, false, false, true⟩ := by
  cases startsValVar <;> rfl

inductive BlockAction where
  | rejectWithoutRollback | rollbackAndReject | adoptExpression | adoptBlock
  deriving DecidableEq, Repr

/-- Block-body adoption after Swift has run the statement probes. The single
    range fast path may reuse a plain expression parse; a non-plain or missing
    parse restores diagnostics and lets the expression fallback run. -/
def blockAction (rangeCount statementCount : Nat) (hasStatementOnlyBody firstRangeAtZero firstPlainExpression : Bool) :
    BlockAction :=
  if rangeCount == 0 then
    .rejectWithoutRollback
  else if statementCount == 0 then
    .rollbackAndReject
  else if rangeCount == 1 && !hasStatementOnlyBody && firstRangeAtZero then
    if firstPlainExpression then .adoptExpression else .rollbackAndReject
  else
    .adoptBlock

theorem empty_ranges_reject_without_rollback :
    blockAction 0 statements only firstZero plain = .rejectWithoutRollback := by
  simp [blockAction]

theorem empty_statements_rollback (firstZero plain : Bool) :
    blockAction (ranges + 1) 0 only firstZero plain = .rollbackAndReject := by
  simp [blockAction]

theorem plain_single_expression_is_adopted :
    blockAction 1 1 false true true = .adoptExpression := by
  simp [blockAction]

theorem non_plain_single_expression_rolls_back :
    blockAction 1 1 false true false = .rollbackAndReject := by
  simp [blockAction]

theorem multiple_ranges_adopt_block :
    blockAction 2 1 false true true = .adoptBlock := by
  simp [blockAction]

end ParserProofs.LambdaBodyPlan

/-!
# Lambda body statement range scan (KUU-4761)

Models `splitBlockTokensIntoStatementRanges` in
`BuildASTPhase+ExpressionParserBlocks.swift`: split a lambda/block token
stream into statement ranges at top-level semicolons and newlines, unless the
newline is a continuation boundary. Unpaired top-level `if`/`else` tracking
keeps `; else` and newline-before-`else` from splitting.

Token word encoding: `class + 256 * hasLeadingNewline + 512 * continuation`.
- class 0: other    1: `;`    2: `else`    3: `if`
- 4: `(`   5: `)`   6: `[`    7: `]`       8: `{`    9: `}`
- 10: templateExprStart   11: templateExprEnd

`continuation` is the host-oracle bit for `isContinuationBoundary` at this
token (itself Lean-backed); it is only consulted when the other split
preconditions hold.
-/

namespace ParserProofs

structure LBState where
  groupStart : Nat
  /-- lastTokenIndex + 1; 0 means no token seen yet. -/
  lastPlus : Nat
  paren : Nat
  bracket : Nat
  brace : Nat
  template : Nat
  ifCount : Nat
  /-- accumulated ranges, reversed, as (start, end) pairs -/
  acc : List (Nat × Nat)
  deriving Repr

def LBState.isTop (st : LBState) : Bool :=
  st.paren == 0 && st.bracket == 0 && st.brace == 0 && st.template == 0

def lbTrack (st : LBState) (cls : Nat) : LBState :=
  match cls with
  | 4 => { st with paren := st.paren + 1 }
  | 5 => { st with paren := st.paren - 1 }
  | 6 => { st with bracket := st.bracket + 1 }
  | 7 => { st with bracket := st.bracket - 1 }
  | 8 => { st with brace := st.brace + 1 }
  | 9 => { st with brace := st.brace - 1 }
  | 10 => { st with template := st.template + 1 }
  | 11 => { st with template := st.template - 1 }
  | _ => st

/-- One scan step. `idx` is the 0-based index of the current token, `word` its
    encoding, `nextCls` the class of the following token (0 at the end). -/
def lbStep (st : LBState) (idx word nextCls : Nat) : LBState :=
  let cls := word % 256
  let hasNewline := (word / 256) % 2 == 1
  let continuation := (word / 512) % 2 == 1
  if st.isTop && cls == 1 then
    -- Semicolon: split unless an unpaired-if `else` follows.
    if st.ifCount > 0 && nextCls == 2 then
      { lbTrack st cls with lastPlus := idx + 1 }
    else
      let flushed :=
        if st.lastPlus > st.groupStart then
          (st.groupStart, st.lastPlus) :: st.acc
        else st.acc
      { lbTrack st cls with
        groupStart := idx + 1
        ifCount := 0
        acc := flushed }
  else
    let st1 :=
      if st.isTop && hasNewline && st.lastPlus > st.groupStart
          && !(cls == 2 && st.ifCount > 0) && !continuation then
        { st with
          groupStart := idx
          ifCount := 0
          acc := (st.groupStart, st.lastPlus) :: st.acc }
      else st
    let st2 :=
      if st.isTop then
        if cls == 3 then { st1 with ifCount := st1.ifCount + 1 }
        else if cls == 2 then { st1 with ifCount := st1.ifCount - 1 }
        else st1
      else st1
    { lbTrack st2 cls with lastPlus := idx + 1 }

/-- Fold over the token list with index and lookahead. -/
def lbScanAux : List Nat → Nat → LBState → LBState
  | [], _, st => st
  | [w], idx, st => lbStep st idx w 0
  | w :: nxt :: rest, idx, st =>
    lbScanAux (nxt :: rest) (idx + 1) (lbStep st idx w (nxt % 256))

/-- Entry point: scan encoded tokens, returning statement ranges in order as
    (start, endExclusive) pairs, both 0-based. -/
def lbScan (tokens : List Nat) : List (Nat × Nat) :=
  let st := lbScanAux tokens 0
    { groupStart := 0, lastPlus := 0, paren := 0, bracket := 0, brace := 0,
      template := 0, ifCount := 0, acc := [] }
  let final :=
    if st.lastPlus > st.groupStart then
      (st.groupStart, st.lastPlus) :: st.acc
    else st.acc
  final.reverse

end ParserProofs

namespace ParserProofs.LambdaDestructuring

/-- Token classes relevant to destructuring-entry structure. -/
inductive LDCls where
  | comma
  | assign
  | valKw
  | varKw
  | lparen
  | rparen
  | lbracket
  | rbracket
  | lbrace
  | rbrace
  | lessThan
  | greaterThan
  | at
  | colon
  | templateExprStart
  | templateExprEnd
  | other
  deriving DecidableEq, Repr

structure LDToken where
  cls : LDCls
  hasText : Bool
  deriving DecidableEq, Repr

/-- Bracket depth tracker mirroring BuildASTPhase.BracketDepth. -/
structure LDDepth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  deriving DecidableEq, Repr

def LDDepth.zero : LDDepth := ⟨0, 0, 0, 0⟩

def LDDepth.atTop (d : LDDepth) : Bool :=
  d.angle == 0 && d.paren == 0 && d.bracket == 0 && d.brace == 0

def LDDepth.track (d : LDDepth) (cls : LDCls) : LDDepth :=
  match cls with
  | .lessThan => { d with angle := d.angle + 1 }
  | .greaterThan => { d with angle := d.angle.pred }
  | .lparen => { d with paren := d.paren + 1 }
  | .rparen => { d with paren := d.paren.pred }
  | .lbracket => { d with bracket := d.bracket + 1 }
  | .rbracket => { d with bracket := d.bracket.pred }
  | .lbrace => { d with brace := d.brace + 1 }
  | .rbrace => { d with brace := d.brace.pred }
  | _ => d

/-- Oracles for the parts that stay in Swift. Callers must evaluate them
    lazily, mirroring the original short-circuiting. -/
structure LDOracles where
  annotationEnd : List LDToken → Nat → Option Nat
  typeWellFormed : List LDToken → Nat → Nat → Bool

def ldTok (tokens : List LDToken) (idx : Nat) : LDToken :=
  tokens.getD idx ⟨.other, false⟩

/-- Entry range splitting: positions of top-level commas delimit entries; a
    trailing comma yields no final empty entry, matching the Swift loop. -/
def ldEntryRangesGo (tokens : List LDToken) (entryStart idx : Nat) (depth : LDDepth)
    (acc : List (Nat × Nat)) : Nat → List (Nat × Nat)
  | 0 =>
    if entryStart < tokens.length then acc ++ [(entryStart, tokens.length)] else acc
  | fuel + 1 =>
    if idx < tokens.length then
      let tok := ldTok tokens idx
      let isSplit := tok.cls == .comma && depth.atTop
      let depth' := depth.track tok.cls
      if isSplit then
        ldEntryRangesGo tokens (idx + 1) (idx + 1) depth' (acc ++ [(entryStart, idx)]) fuel
      else
        ldEntryRangesGo tokens entryStart (idx + 1) depth' acc fuel
    else
      if entryStart < tokens.length then acc ++ [(entryStart, tokens.length)] else acc

def ldEntryRanges (tokens : List LDToken) : List (Nat × Nat) :=
  ldEntryRangesGo tokens 0 0 LDDepth.zero [] (tokens.length + 1)

private def ldEntryRangesFastGo :
    List LDToken → Nat → Nat → LDDepth → List (Nat × Nat) → List (Nat × Nat)
  | [], entryStart, idx, _, revAcc =>
    (if entryStart < idx then (entryStart, idx) :: revAcc else revAcc).reverse
  | tok :: rest, entryStart, idx, depth, revAcc =>
    let isSplit := tok.cls == .comma && depth.atTop
    let depth' := depth.track tok.cls
    if isSplit then
      ldEntryRangesFastGo rest (idx + 1) (idx + 1) depth' ((entryStart, idx) :: revAcc)
    else
      ldEntryRangesFastGo rest entryStart (idx + 1) depth' revAcc

private def ldEntryRangesFast (tokens : List LDToken) : List (Nat × Nat) :=
  ldEntryRangesFastGo tokens 0 0 LDDepth.zero []

private theorem ldEntryRangesFastGo_eq (tokens : List LDToken) (entryStart idx : Nat)
    (depth : LDDepth) (revAcc : List (Nat × Nat)) (fuel : Nat)
    (hidx : idx ≤ tokens.length) (hfuel : tokens.length - idx < fuel) :
    ldEntryRangesFastGo (tokens.drop idx) entryStart idx depth revAcc =
      ldEntryRangesGo tokens entryStart idx depth revAcc.reverse fuel := by
  induction fuel generalizing entryStart idx depth revAcc with
  | zero => omega
  | succ fuel ih =>
    rw [ldEntryRangesGo]
    by_cases hlt : idx < tokens.length
    · have hdrop : tokens.drop idx = tokens[idx] :: tokens.drop (idx + 1) :=
        List.drop_eq_getElem_cons hlt
      have htok : ldTok tokens idx = tokens[idx] := by
        simp [ldTok, List.getD_eq_getElem?_getD, hlt]
      rw [hdrop, ldEntryRangesFastGo, htok]
      simp only [hlt, ↓reduceIte]
      by_cases hsplit : (tokens[idx].cls == .comma && depth.atTop) = true
      · simp only [hsplit, ↓reduceIte]
        have h := ih (idx + 1) (idx + 1) (depth.track tokens[idx].cls)
          ((entryStart, idx) :: revAcc) (by omega) (by omega)
        simpa [List.reverse_cons] using h
      · simp only [hsplit, Bool.false_eq_true, ↓reduceIte]
        exact ih entryStart (idx + 1) (depth.track tokens[idx].cls) revAcc (by omega) (by omega)
    · have heq : idx = tokens.length := by omega
      subst heq
      simp [ldEntryRangesFastGo]
      by_cases hstart : entryStart < tokens.length <;> simp [hstart]

@[csimp] private theorem ldEntryRanges_eq_fast : @ldEntryRanges = @ldEntryRangesFast := by
  funext tokens
  symm
  simpa [ldEntryRangesFast, ldEntryRanges] using
    ldEntryRangesFastGo_eq tokens 0 0 LDDepth.zero [] (tokens.length + 1) (Nat.zero_le _) (by omega)

def ldIsValVar (cls : LDCls) : Bool := cls == .valKw || cls == .varKw

def ldFullFormCount (tokens : List LDToken) (ranges : List (Nat × Nat)) : Nat :=
  ranges.foldl (fun acc range =>
    if ldIsValVar (ldTok tokens range.1).cls then acc + 1 else acc) 0

/-- Find the first top-level `=` scanning indices (nameIdx, endIdx), i.e. the
    Swift `declaration.indices.dropFirst()` loop starting after the name. -/
def ldFindAssign (tokens : List LDToken) (idx endIdx : Nat) (depth : LDDepth) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let tok := ldTok tokens idx
      if tok.cls == .assign && depth.atTop then some idx
      else ldFindAssign tokens (idx + 1) endIdx (depth.track tok.cls) fuel

private def ldFindAssignFastGo (rem : List LDToken) (idx endIdx : Nat) (depth : LDDepth) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let (tok, nextRem) : LDToken × List LDToken := match rem with
        | [] => (⟨.other, false⟩, [])
        | t :: rest => (t, rest)
      if tok.cls == .assign && depth.atTop then some idx
      else ldFindAssignFastGo nextRem (idx + 1) endIdx (depth.track tok.cls) fuel

private theorem ldFindAssignFastGo_eq (tokens : List LDToken) (idx endIdx : Nat) (depth : LDDepth)
    (fuel : Nat) :
    ldFindAssignFastGo (tokens.drop idx) idx endIdx depth fuel =
      ldFindAssign tokens idx endIdx depth fuel := by
  induction fuel generalizing idx depth with
  | zero => rfl
  | succ fuel ih =>
    simp only [ldFindAssignFastGo, ldFindAssign]
    split
    · rfl
    · by_cases hlt : idx < tokens.length
      · have hdrop : tokens.drop idx = tokens[idx] :: tokens.drop (idx + 1) :=
          List.drop_eq_getElem_cons hlt
        have htok : ldTok tokens idx = tokens[idx] := by
          simp [ldTok, List.getD_eq_getElem?_getD, hlt]
        rw [hdrop, htok]
        simp only [ih]
      · have hdrop : tokens.drop idx = [] := List.drop_eq_nil_of_le (by omega)
        have hdrop_next : tokens.drop (idx + 1) = [] := List.drop_eq_nil_of_le (by omega)
        have htok : ldTok tokens idx = ⟨.other, false⟩ := by
          simp [ldTok, List.getD_eq_getElem?_getD, List.getElem?_eq_none (by omega : tokens.length ≤ idx)]
        rw [hdrop, htok]
        have h := ih (idx + 1) (depth.track .other)
        rw [hdrop_next] at h
        simp only [h]

private def ldFindAssignFast (tokens : List LDToken) (idx endIdx : Nat) (depth : LDDepth)
    (fuel : Nat) : Option Nat :=
  ldFindAssignFastGo (tokens.drop idx) idx endIdx depth fuel

@[csimp] private theorem ldFindAssign_eq_fast : @ldFindAssign = @ldFindAssignFast := by
  funext tokens idx endIdx depth fuel
  symm
  exact ldFindAssignFastGo_eq tokens idx endIdx depth fuel

/-- Skip leading annotations: each `@` must parse via the oracle. -/
def ldSkipAnnotationsGo (tokens : List LDToken) (oracles : LDOracles) (endIdx idx : Nat) :
    Nat → Nat
  | 0 => idx
  | fuel + 1 =>
    if idx < endIdx && (ldTok tokens idx).cls == .at then
      match oracles.annotationEnd tokens idx with
      | some next => ldSkipAnnotationsGo tokens oracles endIdx next fuel
      | none => idx
    else idx

def ldSkipAnnotations (tokens : List LDToken) (oracles : LDOracles) (start endIdx : Nat) : Nat :=
  ldSkipAnnotationsGo tokens oracles endIdx start (endIdx - start + 1)

/-- Find the index of the closer matching the opener at `openIdx`. -/
def ldCloseIndexGo (tokens : List LDToken) (opener closer : LDCls) (endIdx idx depth : Nat) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let tok := ldTok tokens idx
      if tok.cls == opener then ldCloseIndexGo tokens opener closer endIdx (idx + 1) (depth + 1) fuel
      else if tok.cls == closer then
        if depth == 1 then some idx else ldCloseIndexGo tokens opener closer endIdx (idx + 1) (depth - 1) fuel
      else ldCloseIndexGo tokens opener closer endIdx (idx + 1) depth fuel

def ldCloseIndex (tokens : List LDToken) (openIdx endIdx : Nat) : Option Nat :=
  let opener := ldTok tokens openIdx
  let closer :=
    if opener.cls == .lparen then LDCls.rparen
    else if opener.cls == .lbracket then LDCls.rbracket
    else LDCls.other
  if closer == .other then none
  else ldCloseIndexGo tokens opener.cls closer endIdx openIdx 0 (endIdx - openIdx + 1)

mutual
/-- isDestructuringEntries over a token list: every split entry must be valid,
    and either no entry or every entry uses the val/var full form. -/
def ldIsEntries (tokens : List LDToken) (oracles : LDOracles) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    if tokens.isEmpty then false
    else
      let ranges := ldEntryRanges tokens
      if ranges.isEmpty then false
      else if !(ranges.all fun range => ldIsEntry tokens oracles fuel range.1 range.2) then false
      else
        let fullForms := ldFullFormCount tokens ranges
        fullForms == 0 || fullForms == ranges.length

/-- isDestructuringEntry over tokens[start, end). -/
def ldIsEntry (tokens : List LDToken) (oracles : LDOracles) (fuel : Nat)
    (start endIdx : Nat) : Bool :=
  match fuel with
  | 0 => false
  | step + 1 =>
    let first := ldTok tokens start
    if start >= endIdx then false
    else
      let isFullForm := ldIsValVar first.cls
      let declStart := if isFullForm then start + 1 else start
      let declName := ldTok tokens declStart
      if declStart >= endIdx || !declName.hasText then false
      else
        match ldFindAssign tokens (declStart + 1) endIdx LDDepth.zero (endIdx - declStart + 1) with
        | some eqIdx =>
          isFullForm &&
            ldWellFormed tokens oracles step declStart eqIdx &&
            (eqIdx + 1 < endIdx) &&
            (eqIdx + 2 == endIdx) &&
            (ldTok tokens (eqIdx + 1)).hasText
        | none =>
          ldWellFormed tokens oracles step declStart endIdx

/-- isWellFormedLambdaParamSegment over tokens[start, end). -/
def ldWellFormed (tokens : List LDToken) (oracles : LDOracles) (fuel : Nat)
    (start endIdx : Nat) : Bool :=
  match fuel with
  | 0 => false
  | step + 1 =>
    let idx := ldSkipAnnotations tokens oracles start endIdx
    if idx >= endIdx then false
    else
      let tok := ldTok tokens idx
      let afterName :=
        if tok.cls == .lparen || tok.cls == .lbracket then do
          let closeIdx ← ldCloseIndex tokens idx endIdx
          let inner := (tokens.drop (idx + 1)).take (closeIdx - (idx + 1))
          if ldIsEntries inner oracles step then some (closeIdx + 1) else none
        else if tok.hasText then some (idx + 1)
        else none
      match afterName with
      | none => false
      | some next =>
        if next == endIdx then true
        else
          if (ldTok tokens next).cls != .colon then false
          else if next + 1 >= endIdx then false
          else oracles.typeWellFormed tokens (next + 1) endIdx
end

/-- Per-entry structural parse result; positions refer to the token list. -/
structure LDEntry where
  nameIndex : Nat
  hasValVar : Bool
  mutable : Bool
  propertyIndex : Option Nat
  deriving DecidableEq, Repr

def ldParseEntry (tokens : List LDToken) (start endIdx : Nat) : Option LDEntry :=
  if start >= endIdx then none
  else
    let first := ldTok tokens start
    let hasValVar := ldIsValVar first.cls
    let nameIdx := if hasValVar then start + 1 else start
    if nameIdx >= endIdx then none
    else
      let name := ldTok tokens nameIdx
      if !name.hasText then none
      else
        match ldFindAssign tokens (nameIdx + 1) endIdx LDDepth.zero (endIdx - nameIdx + 1) with
        | some eqIdx =>
          if eqIdx + 1 < endIdx && (ldTok tokens (eqIdx + 1)).hasText then
            some ⟨nameIdx, hasValVar, first.cls == .varKw, some (eqIdx + 1)⟩
          else some ⟨nameIdx, hasValVar, first.cls == .varKw, none⟩
        | none => some ⟨nameIdx, hasValVar, first.cls == .varKw, none⟩

/-- parseDestructuringEntries over the same ranges the validator iterates. -/
def ldParseEntries (tokens : List LDToken) : List LDEntry :=
  ldEntryRanges tokens |>.filterMap fun range => ldParseEntry tokens range.1 range.2

/-- The mutable flag list is empty unless at least one entry used val/var. -/
def ldMutableFlags (entries : List LDEntry) : List Bool :=
  if entries.any (·.hasValVar) then entries.map (·.mutable) else []

end ParserProofs.LambdaDestructuring

namespace ParserProofs.LambdaDestructuringClose

open ParserProofs.LocalDestructuring

/-- Finds the close of a `()` or `[]` lambda destructuring parameter. The scan
    starts after the opening delimiter and reuses the proved outer-close scan:
    nested occurrences of the same delimiter are passed, other delimiters do not
    participate, and exhausting the input without the outer close fails. -/
def closeIndex (input : Input) : Option Nat :=
  if input.count == 0 then
    none
  else
    let opening := input.read 0
    match opening with
    | .openParen => outerClose input.read opening .closeParen 1 0 (input.count - 1)
    | .openBracket => outerClose input.read opening .closeBracket 1 0 (input.count - 1)
    | _ => none

private def inputFromKinds (kinds : List Kind) : Input :=
  ⟨kinds.length, fun index => (kinds[index]?).getD .other⟩

end ParserProofs.LambdaDestructuringClose

end
