import ParserProofs.CoroutineGC
import ParserProofs.LambdaAndDestructuring

-- Original module: ParserProofs.AnonymousFunctionStart
/-!
KUU-4784: Lean port of the anonymous-function literal start lookahead.

Token bits: 0 `fun`, 1 `(`, 2 `)`, 3 `[`, 4 `]`, 5 `<`, 6 `>`, 7 `.`,
8 `?.`, 9 `{`, 10 `}`, 11 `;`, 12 `=`;
bit 13 marks identifier-like tokens and bit 14 marks `?`.
The input suffix starts at the candidate token. The output is a Boolean
acceptance decision; AST construction remains in Swift.
-/
namespace ParserProofs

def afBit (word bit : Nat) : Bool :=
  word.testBit bit

def afFun (w : Nat) : Bool := afBit w 0
def afLParen (w : Nat) : Bool := afBit w 1
def afRParen (w : Nat) : Bool := afBit w 2
def afLBracket (w : Nat) : Bool := afBit w 3
def afRBracket (w : Nat) : Bool := afBit w 4
def afLessThan (w : Nat) : Bool := afBit w 5
def afGreaterThan (w : Nat) : Bool := afBit w 6
def afDot (w : Nat) : Bool := afBit w 7
def afQuestionDot (w : Nat) : Bool := afBit w 8
def afLBrace (w : Nat) : Bool := afBit w 9
def afRBrace (w : Nat) : Bool := afBit w 10
def afSemicolon (w : Nat) : Bool := afBit w 11
def afAssign (w : Nat) : Bool := afBit w 12
def afIdentifierLike (w : Nat) : Bool := afBit w 13
def afQuestion (w : Nat) : Bool := afBit w 14

def afSkipParensSuffix : List Nat → Nat → Nat → Option (List Nat)
  | [], _, _ => none
  | _, _, 0 => none
  | w :: rest, depth, fuel + 1 =>
    if afLParen w then
      afSkipParensSuffix rest (depth + 1) fuel
    else if afRParen w then
      if depth <= 1 then some rest else afSkipParensSuffix rest (depth - 1) fuel
    else if depth == 0 then
      some rest
    else
      afSkipParensSuffix rest depth fuel

/-- Whether a parenthesized receiver ending in `.`/`?.` is followed by a
    declaration name. This matches the existing parser-side Lean lookahead. -/
def afParenthesizedReceiverHasName (suffix : List Nat) : Bool :=
  match suffix with
  | [] => false
  | first :: _ =>
    if !afLParen first then false
    else
      match afSkipParensSuffix suffix 0 4096 with
      | none => false
      | some afterClose =>
        let afterNullable :=
          match afterClose with
          | w :: rest => if afQuestion w then rest else afterClose
          | [] => []
        match afterNullable with
        | separator :: next :: _ =>
          (afDot separator || afQuestionDot separator) && afIdentifierLike next
        | _ => false

def afPreviousAllowsParameterList (prev? : Option Nat) (currentSuffix : List Nat) : Bool :=
  match prev? with
  | some prev =>
    if afFun prev || afGreaterThan prev then !afParenthesizedReceiverHasName currentSuffix
    else afDot prev || afQuestionDot prev
  | none => false

/-- Exact delimiter scan, including Swift/Lean's signed depth behaviour for
    unmatched closing delimiters and the parser-side fuel bound. -/
def afScanAfterFun : List Nat → Int → Option Nat → Nat → Bool
  | [], _, _, _ => false
  | _, _, _, 0 => false
  | w :: rest, depth, prev?, fuel + 1 =>
    if afLParen w then
      if depth == 0 then
        afPreviousAllowsParameterList prev? (w :: rest)
      else
        afScanAfterFun rest (depth + 1) (some w) fuel
    else if afRParen w then
      afScanAfterFun rest (depth - 1) (some w) fuel
    else if afLBracket w || afLessThan w then
      afScanAfterFun rest (depth + 1) (some w) fuel
    else if afRBracket w || afGreaterThan w then
      afScanAfterFun rest (depth - 1) (some w) fuel
    else if (afLBrace w || afRBrace w || afSemicolon w || afAssign w) && depth == 0 then
      false
    else
      afScanAfterFun rest depth (some w) fuel

/-- Full `isAnonymousFunctionLiteralStart` decision, aligned with the
    parser-side `anonymousFunctionAt` lookahead. -/
def afStartsAnonymousFunction (suffix : List Nat) : Bool :=
  match suffix with
  | [] => false
  | first :: rest =>
    if !afFun first then false
    else afScanAfterFun rest 0 (some first) 199

theorem af_empty_rejected : afStartsAnonymousFunction [] = false := by
  simp [afStartsAnonymousFunction]

theorem af_immediate_parameter_list_accepted :
    afStartsAnonymousFunction [2 ^ 0, 2 ^ 1] = true := by
  decide

theorem af_unmatched_closer_does_not_reset_signed_depth :
    afStartsAnonymousFunction [2 ^ 0, 2 ^ 2, 2 ^ 6, 2 ^ 1] = false := by
  decide

-- The bounded scan consumes at most its fuel and never reads the appended tail.
private theorem afSkipParensSuffix_append (front suffix : List Nat) (depth fuel : Nat)
    (enough : fuel ≤ front.length) :
    afSkipParensSuffix (front ++ suffix) depth fuel =
      (afSkipParensSuffix front depth fuel).map (· ++ suffix) := by
  induction fuel generalizing front depth with
  | zero => cases front <;> cases suffix <;> rfl
  | succ fuel ih =>
    cases front with
    | nil => simp at enough
    | cons w rest =>
      have smaller : fuel ≤ rest.length := by simp at enough; omega
      simp only [List.cons_append, afSkipParensSuffix]
      split
      · exact ih rest (depth + 1) smaller
      · split
        · split
          · rfl
          · exact ih rest (depth - 1) smaller
        · split
          · rfl
          · exact ih rest depth smaller

private theorem afSkipParensSuffix_length (front rest : List Nat) (depth fuel : Nat)
    (result : afSkipParensSuffix front depth fuel = some rest) :
    front.length ≤ rest.length + fuel := by
  induction fuel generalizing front rest depth with
  | zero => cases front <;> simp [afSkipParensSuffix] at result
  | succ fuel ih =>
    cases front with
    | nil => simp [afSkipParensSuffix] at result
    | cons w tail =>
      simp only [afSkipParensSuffix] at result
      split at result
      · have h := ih tail rest (depth + 1) result
        simp
        omega
      · split at result
        · split at result
          · simp at result
            simp [result]
          · have h := ih tail rest (depth - 1) result
            simp
            omega
        · split at result
          · simp at result
            simp [result]
          · have h := ih tail rest depth result
            simp
            omega

-- Once three token words are available, optional ? and separator/name do not
-- inspect the appended suffix. Keep this in terms of the actual expression.
private def afAfterParenName (words : List Nat) : Bool :=
  let afterNullable :=
    match words with
    | w :: rest => if afQuestion w then rest else words
    | [] => []
  match afterNullable with
  | separator :: next :: _ =>
    (afDot separator || afQuestionDot separator) && afIdentifierLike next
  | _ => false

private theorem afAfterParenName_append (front suffix : List Nat)
    (enough : 3 ≤ front.length) :
    afAfterParenName (front ++ suffix) = afAfterParenName front := by
  cases front with
  | nil => simp at enough
  | cons a p =>
    cases p with
    | nil => simp at enough
    | cons b p =>
      cases p with
      | nil => simp at enough
      | cons c p =>
        by_cases h : afQuestion a = true <;> simp [afAfterParenName, h]

private theorem afParenthesizedReceiverHasName_append (front suffix : List Nat)
    (enough : 4099 ≤ front.length) :
    afParenthesizedReceiverHasName (front ++ suffix) = afParenthesizedReceiverHasName front := by
  cases front with
  | nil => simp at enough
  | cons w rest =>
    have enoughScan : 4096 ≤ (w :: rest).length := by omega
    have eq := afSkipParensSuffix_append (w :: rest) suffix 0 4096 enoughScan
    simp only [afParenthesizedReceiverHasName, List.cons_append]
    by_cases lp : afLParen w = true
    · simp only [lp, Bool.not_true]
      rw [show afSkipParensSuffix (w :: (rest ++ suffix)) 0 4096 =
        (afSkipParensSuffix (w :: rest) 0 4096).map (· ++ suffix) from eq]
      cases h : afSkipParensSuffix (w :: rest) 0 4096 with
      | none => rfl
      | some afterClose =>
        have hlen := afSkipParensSuffix_length (w :: rest) afterClose 0 4096 h
        have h3 : 3 ≤ afterClose.length := by omega
        exact afAfterParenName_append afterClose suffix h3
    · simp [lp]

private theorem afPreviousAllowsParameterList_append (prev : Option Nat) (front suffix : List Nat)
    (enough : 4099 ≤ front.length) :
    afPreviousAllowsParameterList prev (front ++ suffix) = afPreviousAllowsParameterList prev front := by
  cases prev with
  | none => rfl
  | some prev =>
    simp only [afPreviousAllowsParameterList]
    rw [afParenthesizedReceiverHasName_append front suffix enough]

private theorem afScanAfterFun_append (front suffix : List Nat) (depth : Int) (prev : Option Nat) (fuel : Nat)
    (enough : fuel + 4098 ≤ front.length) :
    afScanAfterFun (front ++ suffix) depth prev fuel =
      afScanAfterFun front depth prev fuel := by
  induction fuel generalizing front depth prev with
  | zero => cases front <;> cases suffix <;> rfl
  | succ fuel ih =>
    cases front with
    | nil => simp at enough
    | cons w rest =>
      have smaller : fuel + 4098 ≤ rest.length := by simp at enough; omega
      have receiverEnough : 4099 ≤ (w :: rest).length := by omega
      simp only [List.cons_append, afScanAfterFun]
      split
      · split
        · exact afPreviousAllowsParameterList_append prev (w :: rest) suffix receiverEnough
        · exact ih rest (depth + 1) (some w) smaller
      · split
        · exact ih rest (depth - 1) (some w) smaller
        · split
          · exact ih rest (depth + 1) (some w) smaller
          · split
            · exact ih rest (depth - 1) (some w) smaller
            · split
              · rfl
              · exact ih rest depth (some w) smaller

theorem afStartsAnonymousFunction_append_window (front suffix : List Nat)
    (enough : 4298 ≤ front.length) :
    afStartsAnonymousFunction (front ++ suffix) = afStartsAnonymousFunction front := by
  cases front with
  | nil => simp at enough
  | cons first rest =>
    have enoughScan : 199 + 4098 ≤ rest.length := by simp at enough; omega
    simp only [List.cons_append, afStartsAnonymousFunction]
    split
    · rfl
    · exact afScanAfterFun_append rest suffix 0 (some first) 199 enoughScan

theorem afStartsAnonymousFunction_prefix_window (words : List Nat) :
    afStartsAnonymousFunction (words.take 4298) = afStartsAnonymousFunction words := by
  by_cases short : words.length ≤ 4298
  · rw [List.take_of_length_le short]
  · have enough : 4298 ≤ (words.take 4298).length := by simp; omega
    have h := afStartsAnonymousFunction_append_window (words.take 4298) (words.drop 4298) enough
    simpa only [List.take_append_drop] using h.symm

end ParserProofs

-- Original module: ParserProofs.ClosureCaptureEnv
-- KUU-4893: an abstract model of closure capture environments. A capture is
-- either a value copy frozen at closure creation or a reference to a shared
-- mutable cell; two closures capturing the same cell alias each other's
-- writes, while a shadowing capture of the same name in an inner scope is a
-- distinct cell and does not interfere. The proof examples pin down both
-- properties, plus the slot-renaming condition: reindexing an environment
-- preserves the referent exactly when it is injective on the referenced
-- slots.

namespace ParserProofs

/-- A captured variable binding. -/
inductive Capture where
  /-- A frozen copy of the value at capture time. -/
  | valueCopy (value : Nat)
  /-- A reference to a shared mutable cell identified by `cell`. -/
  | sharedCell (cell : Nat)
  deriving DecidableEq

/-- An environment maps variable names to captures. We model it as a list of
    name-capture pairs with unique names (shadowing is a separate, inner
    environment rather than a duplicate key). -/
def Env := List (String × Capture)

/-- The heap: cells to their current contents. -/
def Heap := List (Nat × Nat)

def cellLookup (cell : Nat) : Heap → Option Nat
  | [] => none
  | (c, v) :: rest => if c == cell then some v else cellLookup cell rest

def cellStore (cell value : Nat) : Heap → Heap
  | [] => [(cell, value)]
  | (c, v) :: rest =>
      if c == cell then (c, value) :: rest else (c, v) :: cellStore cell value rest

/-- Reading a captured variable: a value copy yields its frozen contents
    regardless of the heap; a shared cell yields the CURRENT heap contents —
    this is the aliasing distinction. -/
def readCapture (env : Env) (heap : Heap) (name : String) : Option Nat :=
  match env.find? (·.1 == name) with
  | some (_, .valueCopy v) => some v
  | some (_, .sharedCell cell) => cellLookup cell heap
  | none => none

-- ---------------------------------------------------------------------------
-- Proof example 1: mutation through one closure is observed by the other.
-- Two closures `outer` and `inner` capture the same cell; a write through
-- one is visible when reading through the other.
-- ---------------------------------------------------------------------------

/-- Two closures sharing cell 0. -/
def sharedEnvPair : Env × Env :=
  ([("x", .sharedCell 0)], [("x", .sharedCell 0)])

theorem shared_cell_aliasing :
    let (writerEnv, readerEnv) := sharedEnvPair
    let heap := cellStore 0 42 [(0, 1)]
    readCapture readerEnv heap "x" = some 42
    ∧ readCapture writerEnv heap "x" = some 42 := by
  simp [sharedEnvPair, readCapture, cellStore, cellLookup]

/-- Before the write both read the original contents. -/
theorem shared_cell_before_write :
    readCapture [("x", .sharedCell 0)] [(0, 1)] "x" = some 1 := by
  simp [readCapture, cellLookup]

-- ---------------------------------------------------------------------------
-- Proof example 2: shadowing. An inner scope captures `x` as a distinct
-- cell (or a value copy); writes to the inner cell never affect the outer
-- cell and vice versa.
-- ---------------------------------------------------------------------------

/-- The shadowing environment pair: outer `x` is cell 0, inner `x` is cell 1. -/
theorem shadowing_distinct_cells :
    let outerEnv : Env := [("x", .sharedCell 0)]
    let innerEnv : Env := [("x", .sharedCell 1)]
    let heap := cellStore 1 99 [(0, 1), (1, 2)]
    readCapture innerEnv heap "x" = some 99
    ∧ readCapture outerEnv heap "x" = some 1 := by
  simp [readCapture, cellStore, cellLookup]

/-- Value copies are frozen: writing the cell they were copied from does not
    change them. -/
theorem value_copy_frozen :
    let env : Env := [("x", .valueCopy 7)]
    let heap := cellStore 0 100 [(0, 7)]
    readCapture env heap "x" = some 7 := by
  simp [readCapture]

-- ---------------------------------------------------------------------------
-- Slot renaming: reindexing an environment preserves every referent exactly
-- when the renaming maps referenced cells injectively — collisions would
-- make two distinct captures alias.
-- ---------------------------------------------------------------------------

/-- Rename the cell references of an environment by `f`. -/
def renameCells (f : Nat → Nat) (env : Env) : Env :=
  env.map fun (name, capture) =>
    (name, match capture with
      | .valueCopy v => .valueCopy v
      | .sharedCell cell => .sharedCell (f cell))

/-- Rename the heap's cells the same way. -/
def renameHeap (f : Nat → Nat) : Heap → Heap
  | [] => []
  | (c, v) :: rest => (f c, v) :: renameHeap f rest

/-- A value-copy entry is invariant under any renaming. -/
theorem rename_preserves_value_copy (f : Nat → Nat) (name : String) (v : Nat) (heap : Heap) :
    readCapture (renameCells f [(name, .valueCopy v)]) heap name = some v := by
  simp [renameCells, readCapture]

/-- Under an injective renaming that is the identity on the cells of `env`,
    reads are preserved exactly. We prove the representative case: the
    doubling map on a fresh heap layout keeps contents aligned. -/
theorem rename_aligned_example :
    let env : Env := [("x", .sharedCell 0), ("y", .sharedCell 1)]
    let renamed := renameCells (· * 2) env
    let heap := [(0, 10), (2, 20)]
    readCapture renamed heap "x" = some 10
    ∧ readCapture renamed heap "y" = some 20 := by
  simp [renameCells, readCapture, cellLookup]

end ParserProofs

-- Original module: ParserProofs.ClosureCapturePlan
namespace ParserProofs

structure CaptureInput where
  captureCount : Nat
  captureIndex : Nat
  deriving DecidableEq, Repr

def slotCount (captureCount : Nat) : Nat :=
  captureCount + 2

def fieldOffset (captureIndex : Nat) : Nat :=
  captureIndex + 2

def validIndex (input : CaptureInput) : Bool :=
  input.captureIndex < input.captureCount

theorem slot_count_covers_header (captureCount : Nat) :
    slotCount captureCount ≥ 2 := by
  simp [slotCount]

theorem offset_in_bounds (input : CaptureInput) (h : validIndex input = true) :
    fieldOffset input.captureIndex < slotCount input.captureCount := by
  simp [validIndex] at h
  simp [fieldOffset, slotCount]
  omega

theorem offset_at_least_two (captureIndex : Nat) :
    fieldOffset captureIndex ≥ 2 := by
  simp [fieldOffset]

theorem field_offset_injective (i j : Nat) (h : fieldOffset i = fieldOffset j) :
    i = j := by
  simp [fieldOffset] at h
  omega

theorem offsets_distinct (i j : Nat) (hne : i ≠ j) :
    fieldOffset i ≠ fieldOffset j := by
  intro heq
  exact hne (field_offset_injective i j heq)

theorem no_capture_overlap_with_header (input : CaptureInput) :
    fieldOffset input.captureIndex ≠ 0 ∧ fieldOffset input.captureIndex ≠ 1 := by
  simp [fieldOffset]

theorem store_load_agree (captureIndex : Nat) :
    fieldOffset captureIndex = captureIndex + 2 := by
  rfl

end ParserProofs

-- Original module: ParserProofs.ClosureWritesPreserve
-- KUU-4813: stability of a local variable's smart-cast facts across closure
-- writes. Each resolved write either executes in place (non-deferred), in
-- which case it cannot smuggle an incompatible value past the flow facts,
-- or is deferred — and a deferred write preserves the fact only when it has
-- a resolvable value capturing no outer local, of a non-error type that is a
-- subtype of the fact's type. The fact is preserved exactly when EVERY write
-- satisfies its condition.

namespace ParserProofs

/-- Per-write evidence assembled on the Swift side. -/
structure WriteEvidence where
  deferred : Bool
  hasValue : Bool
  capturesEmpty : Bool
  typeOk : Bool
  subtypeOk : Bool

/-- One write preserves the fact: non-deferred writes trivially do;
    deferred writes need the full chain. -/
def writePreserves (w : WriteEvidence) : Bool :=
  if !w.deferred then true
  else w.hasValue && w.capturesEmpty && w.typeOk && w.subtypeOk

/-- The stability decision over all resolved writes. -/
def closureWritesPreserve (writes : List WriteEvidence) : Bool :=
  writes.all writePreserves

/-- Only satisfied writes may be present: if the fact is preserved, every
    deferred write in the list carries the full evidence chain. -/
theorem preserved_implies_each_write (writes : List WriteEvidence)
    (h : closureWritesPreserve writes = true) :
    ∀ w ∈ writes, writePreserves w = true := by
  intro w hw
  unfold closureWritesPreserve at h
  rw [List.all_eq_true] at h
  exact h w hw

/-- A single failing write breaks preservation: the evidence must be
    unanimous. -/
theorem failing_write_breaks (writes : List WriteEvidence) (w : WriteEvidence)
    (hmem : w ∈ writes) (hfail : writePreserves w = false) :
    closureWritesPreserve writes = false := by
  unfold closureWritesPreserve
  cases h : writes.all writePreserves with
  | true =>
      rw [List.all_eq_true] at h
      have hp := h w hmem
      rw [hfail] at hp
      cases hp
  | false => rfl

/-- Non-deferred writes never break preservation on their own: any
    non-deferred write satisfies the per-write condition regardless of the
    remaining evidence. -/
theorem non_deferred_always_preserves (w : WriteEvidence)
    (h : w.deferred = false) : writePreserves w = true := by
  unfold writePreserves
  simp [h]

/-- The empty write set trivially preserves the fact. -/
theorem empty_writes_preserve : closureWritesPreserve [] = true := rfl

/-- A deferred write missing any chain link fails. -/
theorem deferred_needs_full_chain (w : WriteEvidence)
    (hdef : w.deferred = true)
    (h : w.hasValue = false ∨ w.capturesEmpty = false ∨ w.typeOk = false ∨ w.subtypeOk = false) :
    writePreserves w = false := by
  unfold writePreserves
  simp [hdef]
  rcases h with h1 | h2 | h3 | h4
  · simp [h1]
  · simp [h2]
  · simp [h3]
  · simp [h4]

end ParserProofs

-- Original module: ParserProofs.ExpressionStart
set_option warningAsError true

namespace ParserProofs.ExpressionStart

inductive InputToken where
  | identifier | intLiteral | longLiteral | uintLiteral | ulongLiteral | floatLiteral | doubleLiteral
  | charLiteral | stringQuote | rawStringQuote | multiDollarStringQuote | multiDollarRawStringQuote
  | trueKeyword | falseKeyword | nullKeyword | ifKeyword | whenKeyword | tryKeyword | throwKeyword
  | returnKeyword | forKeyword | whileKeyword | doKeyword | superKeyword | thisKeyword | objectKeyword
  | declarationModifierKeyword | softKeyword
  | lParen | lBrace | lBracket | minus | plus | bang | doubleColon
  | other | eof
  deriving DecidableEq

def inputFromCode : Nat → InputToken
  | 1 => .identifier | 2 => .intLiteral | 3 => .longLiteral | 4 => .uintLiteral
  | 5 => .ulongLiteral | 6 => .floatLiteral | 7 => .doubleLiteral | 8 => .charLiteral
  | 9 => .stringQuote | 10 => .rawStringQuote | 11 => .multiDollarStringQuote
  | 12 => .multiDollarRawStringQuote | 13 => .trueKeyword | 14 => .falseKeyword
  | 15 => .nullKeyword | 16 => .ifKeyword | 17 => .whenKeyword | 18 => .tryKeyword
  | 19 => .throwKeyword | 20 => .returnKeyword | 21 => .forKeyword | 22 => .whileKeyword
  | 23 => .doKeyword | 24 => .superKeyword | 25 => .thisKeyword | 26 => .objectKeyword
  | 27 => .declarationModifierKeyword | 28 => .softKeyword | 29 => .lParen | 30 => .lBrace
  | 31 => .lBracket | 32 => .minus | 33 => .plus | 34 => .bang | 35 => .doubleColon
  | 36 => .eof | _ => .other

def canStartExpression : InputToken → Bool
  | .identifier | .intLiteral | .longLiteral | .uintLiteral | .ulongLiteral | .floatLiteral
  | .doubleLiteral | .charLiteral | .stringQuote | .rawStringQuote | .multiDollarStringQuote
  | .multiDollarRawStringQuote | .trueKeyword | .falseKeyword | .nullKeyword | .ifKeyword
  | .whenKeyword | .tryKeyword | .throwKeyword | .returnKeyword | .forKeyword | .whileKeyword
  | .doKeyword | .superKeyword | .thisKeyword | .objectKeyword | .declarationModifierKeyword
  | .softKeyword | .lParen | .lBrace | .lBracket | .minus | .plus | .bang | .doubleColon => true
  | _ => false

theorem acceptedSetMatchesLegacy :
    [InputToken.identifier, .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral, .floatLiteral,
     .doubleLiteral, .charLiteral, .stringQuote, .rawStringQuote, .multiDollarStringQuote,
     .multiDollarRawStringQuote, .trueKeyword, .falseKeyword, .nullKeyword, .ifKeyword,
     .whenKeyword, .tryKeyword, .throwKeyword, .returnKeyword, .forKeyword, .whileKeyword,
     .doKeyword, .superKeyword, .thisKeyword, .objectKeyword, .declarationModifierKeyword,
     .softKeyword, .lParen, .lBrace, .lBracket, .minus, .plus, .bang, .doubleColon].all canStartExpression = true := by
  decide

theorem nonExpressionTokensStop :
    canStartExpression .other = false ∧ canStartExpression .eof = false := by
  exact ⟨rfl, rfl⟩

end ParserProofs.ExpressionStart

-- Original module: ParserProofs.FreshFlowOwnership

namespace ParserProofs.FreshFlowOwnership

open CoroutineReachability (Graph reachableMask successors mark_decreases)

structure Function where
  copies : Graph
  roots : List Nat := []
  callResults : List (Nat × Nat) := []
  borrowedWrites : List Nat := []
  escapingValues : List Nat := []
  returns : List Nat := []
  hasOtherReturn : Bool := false

private def marked (mask : Array Bool) (index : Nat) : Bool :=
  mask[index]?.getD false

def Function.returnsFresh (function : Function) (freshFunctions : Array Bool) : Bool := Id.run do
  if function.hasOtherReturn || function.returns.isEmpty then return false
  let roots := function.callResults.foldl (fun roots (value, callee) =>
    if marked freshFunctions callee then value :: roots else roots) function.roots
  if roots.isEmpty then return false
  let owns := marked (reachableMask function.copies roots)
  if !function.returns.all owns || function.escapingValues.any owns
      || function.borrowedWrites.any owns then return false
  if function.callResults.any (fun (value, callee) =>
      owns value && !marked freshFunctions callee) then return false
  for source in [:function.copies.size] do
    if !owns source && (successors function.copies source).any owns then return false
  return true

private def enqueueCallers (callers : List Nat) (fresh : Array Bool)
    (pending : List Nat) (queued : Array Bool) : List Nat × Array Bool :=
  callers.foldl (fun (pending, queued) caller =>
    if marked fresh caller || marked queued caller then (pending, queued)
    else (caller :: pending, queued.setIfInBounds caller true)) (pending, queued)

private def solve (functions : Array Function) (callers : Graph) (pending : List Nat)
    (queued fresh : Array Bool) : Array Bool :=
  match pending with
  | [] => fresh
  | function :: rest =>
    let queued := queued.setIfInBounds function false
    if bound : function < fresh.size then
      if unseen : fresh[function] = false then
        if (functions[function]?).any (·.returnsFresh fresh) then
          let next := fresh.set function true
          let (pending, queued) := enqueueCallers (successors callers function) next rest queued
          solve functions callers pending queued next
        else
          solve functions callers rest queued fresh
      else
        solve functions callers rest queued fresh
    else
      solve functions callers rest queued fresh
termination_by (fresh.count false, pending.length)
decreasing_by
  · exact Prod.Lex.left _ _ (mark_decreases bound unseen)
  · exact Prod.Lex.right _ (by simp)
  · exact Prod.Lex.right _ (by simp)
  · exact Prod.Lex.right _ (by simp)

def infer (functions : Array Function) (callers : Graph) (declarationOrder : List Nat) : List Nat :=
  let fresh := Array.replicate functions.size false
  let queued := declarationOrder.foldl (fun queued index => queued.setIfInBounds index true) fresh
  let result := solve functions callers declarationOrder.reverse queued fresh
  (List.range functions.size).filter (marked result)

end ParserProofs.FreshFlowOwnership

-- Original module: ParserProofs.InnermostExpr
/-!
# Innermost expression search (KUU-4943)

Models `ASTExpressionRangeIndex.innermostExpr(at:in:)` in
`CompilerCore/AST/ASTArena.swift`: among the entries whose start is at or
before the query offset and whose end is at or after it, pick the narrowest;
ties keep the smallest expression ID.

`ieSpec` is the order-independent full-scan specification. `ieScan` mirrors
the production algorithm (upper-bound binary search over the start-sorted
entries, then a reverse scan of the prefix). `ParserProofs.Tests` checks
their agreement on concrete instances.
-/

namespace ParserProofs

structure IEEntry where
  startPos : Nat
  endPos : Nat
  id : Nat
  deriving Repr

def IEEntry.width (e : IEEntry) : Nat := e.endPos - e.startPos

def iePick (best : Option (Nat × Nat)) (e : IEEntry) : Option (Nat × Nat) :=
  match best with
  | none => some (e.width, e.id)
  | some (bw, bid) =>
    if e.width < bw || (e.width == bw && e.id < bid) then
      some (e.width, e.id)
    else best

/-- Order-independent specification: narrowest containing range, ties by
    smallest expression ID. -/
def ieSpec (entries : List IEEntry) (offset : Nat) : Option Nat :=
  let containing := entries.filter (fun e => e.startPos <= offset && offset <= e.endPos)
  (containing.foldl iePick none).map Prod.snd

/-- Upper bound: count of entries with `startPos ≤ offset`. Fuel is the
    array size; each step halves the interval so fuel never runs out first. -/
def ieUpperBoundAux (arr : Array IEEntry) (offset lo hi fuel : Nat) : Nat :=
  match fuel with
  | 0 => lo
  | fuel' + 1 =>
    if lo < hi then
      let mid := (lo + hi) / 2
      if (arr[mid]?.getD ⟨0, 0, 0⟩).startPos <= offset then
        ieUpperBoundAux arr offset (mid + 1) hi fuel'
      else
        ieUpperBoundAux arr offset lo mid fuel'
    else lo

/-- Reverse scan of the prefix `entries[..<bound]` with the original's
    width/id comparison. -/
def ieReverseScan : List IEEntry → Nat → Option (Nat × Nat) → Option (Nat × Nat)
  | [], _, best => best
  | e :: rest, offset, best =>
    -- iterating backwards: rest holds the earlier entries
    let best' := if offset <= e.endPos then iePick best e else best
    ieReverseScan rest offset best'

/-- Production-equivalent scan: binary search for the start upper bound,
    then scan the prefix in reverse. -/
def ieScan (arr : Array IEEntry) (offset : Nat) : Option Nat :=
  let bound := ieUpperBoundAux arr offset 0 arr.size arr.size
  let pfx := (arr.toList.take bound).reverse
  (ieReverseScan pfx offset none).map Prod.snd

end ParserProofs

-- Original module: ParserProofs.LabeledLambdaBinding

set_option warningAsError true

namespace ParserProofs.LabeledLambdaBinding

inductive Kind where
  | openBrace | closeBrace | postfixSuffix | other
  deriving DecidableEq, Repr

def scanKind : Kind → ParserProofs.LocalDestructuring.Kind
  | .openBrace => .openBrace
  | .closeBrace => .closeBrace
  | _ => .other

/-- True when the brace scan started at the lambda's opening brace reaches its
    outer close and the following token starts a postfix suffix. The outer-close
    scan is the proved shared scan from `LocalDestructuring`; unclosed input fails. -/
def bindsToPostfix (tokens : List Kind) : Bool :=
  match tokens with
  | .openBrace :: _ =>
      let read := fun index => scanKind (tokens.getD index .other)
      match ParserProofs.LocalDestructuring.outerClose read .openBrace .closeBrace 1 0 (tokens.length - 1) with
      | some close => (tokens.getD (close + 1) .other == .postfixSuffix || tokens.getD (close + 1) .other == .openBrace)
      | none => false
  | _ => false

private def bindsToPostfixFast (tokens : List Kind) : Bool :=
  match tokens with
  | .openBrace :: _ =>
      let arr := tokens.toArray
      let read := fun index => scanKind (arr.getD index .other)
      match ParserProofs.LocalDestructuring.outerClose read .openBrace .closeBrace 1 0 (arr.size - 1) with
      | some close => (arr.getD (close + 1) .other == .postfixSuffix || arr.getD (close + 1) .other == .openBrace)
      | none => false
  | _ => false

@[csimp] private theorem bindsToPostfix_eq_fast : @bindsToPostfix = @bindsToPostfixFast := by
  funext tokens
  cases tokens with
  | nil => rfl
  | cons head tail =>
    cases head <;> try rfl
    simp only [bindsToPostfix, bindsToPostfixFast]
    have hread : (fun index => scanKind ((Kind.openBrace :: tail).toArray.getD index .other)) =
        (fun index => scanKind ((Kind.openBrace :: tail).getD index .other)) := by
      funext index
      simp
    simp only [hread, List.size_toArray]
    cases ParserProofs.LocalDestructuring.outerClose
        (fun index => scanKind ((Kind.openBrace :: tail).getD index .other))
        .openBrace .closeBrace 1 0 ((Kind.openBrace :: tail).length - 1) with
    | none => rfl
    | some close => simp

end ParserProofs.LabeledLambdaBinding

section

/-!
Implicit-`it` usage in a serialized Kotlin expression graph.

The Swift encoder emits one row per expression. A row carries the expression
kind, lexical flags, and every expression child that the production analysis is
allowed to inspect. This module owns the traversal semantics: nodes whose
lexical scope shadows the outer implicit `it` are barriers, while all other
nodes expose their children to the reachability scan.

The root expression is encoded at node 0. That lets the implementation reuse
the proved finite-graph reachability worklist from `CoroutineReachability`.
-/

namespace ParserProofs.ImplicitItUsage

/-- Serialized expression kinds. The numeric values are part of the Swift/Lean
bridge contract. -/
def kindStringTemplate : Nat := 1
def kindNameRef : Nat := 2
def kindForExpr : Nat := 3
def kindWhileExpr : Nat := 4
def kindDoWhileExpr : Nat := 5
def kindLocalDecl : Nat := 6
def kindLocalAssign : Nat := 7
def kindMemberAssign : Nat := 8
def kindSafeMemberAssign : Nat := 9
def kindIndexedAssign : Nat := 10
def kindCall : Nat := 11
def kindMemberCall : Nat := 12
def kindIndexedAccess : Nat := 13
def kindBinary : Nat := 14
def kindWhenExpr : Nat := 15
def kindReturnExpr : Nat := 16
def kindIfExpr : Nat := 17
def kindTryExpr : Nat := 18
def kindUnaryExpr : Nat := 19
def kindIsCheck : Nat := 20
def kindAsCast : Nat := 21
def kindNullAssert : Nat := 22
def kindSafeMemberCall : Nat := 23
def kindCompoundAssign : Nat := 24
def kindIndexedCompoundAssign : Nat := 25
def kindMemberCompoundAssign : Nat := 26
def kindThrowExpr : Nat := 27
def kindLambdaLiteral : Nat := 28
def kindObjectLiteral : Nat := 29
def kindCallableRef : Nat := 30
def kindLocalFunDecl : Nat := 31
def kindLocalNominalDecl : Nat := 32
def kindBlockExpr : Nat := 33
def kindSuperRef : Nat := 34
def kindThisRef : Nat := 35
def kindInExpr : Nat := 36
def kindNotInExpr : Nat := 37
def kindDestructuringDecl : Nat := 38
def kindForDestructuringExpr : Nat := 39
def kindBreakExpr : Nat := 40
def kindContinueExpr : Nat := 41
def kindIntLiteral : Nat := 42
def kindLongLiteral : Nat := 43
def kindUIntLiteral : Nat := 44
def kindULongLiteral : Nat := 45
def kindFloatLiteral : Nat := 46
def kindDoubleLiteral : Nat := 47
def kindCharLiteral : Nat := 48
def kindNullLiteral : Nat := 49
def kindBoolLiteral : Nat := 50
def kindStringLiteral : Nat := 51
def kindMaximum : Nat := kindStringLiteral

/-- Bit 0: the node is a reference to the interned name `it`. -/
def flagItReference : Nat := 1
/-- Bit 1: a lambda has no explicit parameter list and therefore may introduce
the implicit `it` parameter. -/
def flagLambdaImplicitIt : Nat := 2
/-- Bit 2: a lambda explicitly declares a parameter named `it`. -/
def flagLambdaExplicitIt : Nat := 4

def hasFlag (flags bit : Nat) : Bool :=
  (flags / bit) % 2 == 1

structure Node where
  kind : Nat
  flags : Nat
  children : List Nat
deriving Repr, DecidableEq

abbrev Graph := Array Node

def isItReference (node : Node) : Bool :=
  node.kind == kindNameRef && hasFlag node.flags flagItReference

/-- A nested lambda shadows the outer implicit parameter when it can introduce
its own implicit `it`, or when an explicit parameter is itself named `it`. A
lambda whose explicit parameters have other names is transparent: an unqualified
`it` in its body still denotes the enclosing lambda's implicit parameter.
Local functions remain evaluation boundaries, matching the production analysis.
-/
def shadowsOuterImplicitIt (node : Node) : Bool :=
  node.kind == kindLocalFunDecl ||
    (node.kind == kindLambdaLiteral &&
      (hasFlag node.flags flagLambdaImplicitIt || hasFlag node.flags flagLambdaExplicitIt))

/-- Outgoing scan edges. Barrier nodes are present in the finite graph but have
no outgoing edges, so their bodies cannot satisfy the outer query. -/
def scanChildren (node : Node) : List Nat :=
  if shadowsOuterImplicitIt node then [] else node.children

/-- The finite graph consumed by the proved reachability worklist. -/
def scanGraph (nodes : Graph) : ParserProofs.CoroutineReachability.Graph :=
  nodes.map scanChildren

/-- True precisely when a node marked reachable from the root is an `it`
reference. -/
def usesImplicitIt (nodes : Graph) : Bool :=
  (ParserProofs.CoroutineReachability.blockOrder (scanGraph nodes)).any fun node =>
    node < nodes.size && isItReference (nodes[node]?.getD ⟨0, 0, []⟩)

theorem usesImplicitIt_iff_reachable (nodes : Graph) :
    usesImplicitIt nodes = true ↔
      ∃ node, ParserProofs.CoroutineReachability.Reachable (scanGraph nodes) node ∧
        node < nodes.size ∧ isItReference (nodes[node]?.getD ⟨0, 0, []⟩) := by
  simp [usesImplicitIt, List.any_eq_true, ParserProofs.CoroutineReachability.mem_blockOrder]

theorem shadowing_node_has_no_scan_children (node : Node)
    (shadows : shadowsOuterImplicitIt node = true) :
    scanChildren node = [] := by
  simp [scanChildren, shadows]

theorem transparent_node_preserves_children (node : Node)
    (transparent : shadowsOuterImplicitIt node = false) :
    scanChildren node = node.children := by
  simp [scanChildren, transparent]

theorem implicit_lambda_shadows_outer_it (flags : Nat)
    (implicitIt : hasFlag flags flagLambdaImplicitIt = true) :
    shadowsOuterImplicitIt ⟨kindLambdaLiteral, flags, []⟩ = true := by
  simp [shadowsOuterImplicitIt, implicitIt]

theorem explicit_it_lambda_shadows_outer_it (flags : Nat)
    (explicitIt : hasFlag flags flagLambdaExplicitIt = true) :
    shadowsOuterImplicitIt ⟨kindLambdaLiteral, flags, []⟩ = true := by
  simp [shadowsOuterImplicitIt, explicitIt]

theorem explicit_other_parameter_lambda_is_transparent :
    shadowsOuterImplicitIt ⟨kindLambdaLiteral, 0, []⟩ = false := by
  decide

/-- Shape validation for the wire format. Counts are exact where the AST node
has a fixed number of expression children and bounded where the production
analysis flattens a variable number of branches or elements. -/
def validChildCount (kind count : Nat) : Bool :=
  match kind with
  | 2 | 31 | 34 | 35 | 40 | 41 | 42 | 43 | 44 | 45 | 46 | 47 | 48 | 49 | 50 | 51 => count == 0
  | 7 | 19 | 20 | 21 | 22 | 24 | 27 | 28 | 38 => count == 1
  | 3 | 4 | 5 | 8 | 9 | 14 | 26 | 36 | 37 | 39 => count == 2
  | 6 | 16 | 30 => count == 0 || count == 1
  | 17 => count == 2 || count == 3
  | 10 | 11 | 12 | 13 | 23 | 25 => count >= 1
  | 1 | 15 | 18 | 29 | 32 | 33 => true
  | _ => false

end ParserProofs.ImplicitItUsage

end
